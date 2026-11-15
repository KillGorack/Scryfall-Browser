class_name DeckList
extends RefCounted
## Deck lists from the clipboard: parse the text, then look the cards up on Scryfall.
##
## Understands the common export format (Moxfield / MOXGATE / Archidekt):
##     Commander
##     1 Y'shtola, Night's Blessed (FIC) 7
##     Deck
##     1 Sol Ring (SOC) 128
##     1 Cut a Deal (PLST) ONC-63
## and plain "4 Lightning Bolt" lines. Sideboard / Maybeboard sections are skipped.

const SKIP := ["sideboard", "maybeboard", "considering", "tokens"]
const KEEP_SECTIONS := ["commander", "deck", "companion", "mainboard", "main"]
const BATCH := 75


class Want:
	var qty := 0
	var name := ""
	var set_code := ""
	var number := ""
	var commander := false


## The cards wanted, merged by (name, set, number). Empty if the text is not a deck list.
static func parse(text: String) -> Array[Want]:
	var line_re := RegEx.create_from_string("^(\\d+)\\s*x?\\s+(.+?)\\s+\\(([A-Za-z0-9]{2,6})\\)\\s+(\\S+?)(?:\\s+\\*\\w+\\*)?\\s*$")
	var plain_re := RegEx.create_from_string("^(\\d+)\\s*x?\\s+(.+?)\\s*$")
	var wants := {}
	var order: Array[Want] = []
	var section := "deck"
	for raw in text.split("\n"):
		var line := raw.strip_edges()
		if line.is_empty() or line.begins_with("//") or line.begins_with("#"):
			continue
		var word := line.trim_suffix(":").to_lower()
		if word in SKIP or word in KEEP_SECTIONS:
			section = word
			continue
		if section in SKIP:
			continue
		var qty: int
		var name: String
		var st := ""
		var num := ""
		var m := line_re.search(line)
		if m:
			qty = int(m.get_string(1))
			name = m.get_string(2)
			st = m.get_string(3).to_lower()
			num = m.get_string(4)
		else:
			m = plain_re.search(line)
			if m == null:
				continue
			qty = int(m.get_string(1))
			name = m.get_string(2)
		var key := "%s|%s|%s" % [name.to_lower(), st, num]
		var w: Want = wants.get(key)
		if w == null:
			w = Want.new()
			w.name = name
			w.set_code = st
			w.number = num
			wants[key] = w
			order.append(w)
		w.qty += qty
		w.commander = w.commander or section == "commander"
	return order


## Look the cards up: the exact printing first (set + collector number), then by name for whatever missed.
## Returns {"found": [[Want, card], ...], "missing": [Want, ...], "error": ""}.
static func resolve(wants: Array[Want]) -> Dictionary:
	var found := {}
	var exact := []
	for i in wants.size():
		if wants[i].set_code and wants[i].number:
			exact.append([i, {"set": wants[i].set_code, "collector_number": wants[i].number}])
	var err: String = await _batch(wants, exact, found)
	var rest := []
	for i in wants.size():
		if not found.has(i):
			rest.append([i, {"name": wants[i].name}])
	if err.is_empty():
		err = await _batch(wants, rest, found)
	var out_found := []
	var missing := []
	for i in wants.size():
		if found.has(i):
			out_found.append([wants[i], found[i]])
		else:
			missing.append(wants[i])
	return {"found": out_found, "missing": missing, "error": err if out_found.is_empty() else ""}


static func _batch(wants: Array[Want], items: Array, found: Dictionary) -> String:
	for start in range(0, items.size(), BATCH):
		var chunk := items.slice(start, start + BATCH)
		var idents := chunk.map(func(p): return p[1])
		var data: Dictionary = await Scryfall.post_json(Scryfall.API + "/cards/collection", {"identifiers": idents})
		if data.get("object") == "error":
			return str(data.get("details", "Lookup failed"))
		var cards: Array = data.get("data", [])
		for pair in chunk:
			var w: Want = wants[pair[0]]
			var ident: Dictionary = pair[1]
			for c in cards:
				var ok := false
				if ident.has("set"):
					ok = c.get("set") == ident["set"] and str(c.get("collector_number", "")).to_lower() == str(ident["collector_number"]).to_lower()
				else:
					var cn := str(c.get("name", "")).to_lower()
					ok = cn == w.name.to_lower() or cn.begins_with(w.name.to_lower() + " //")
				if ok:
					found[pair[0]] = c
					break
	return ""
