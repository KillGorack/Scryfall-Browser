class_name DeckStore
extends RefCounted
## Every saved deck: {name: [entry]}, where entry = {"card": {...trimmed card...}, "qty": int, "commander"?: true}.
## Saved as user://decks.json in the same format as the Python app, so files move between them freely.

signal changed            # cards or quantities in the current deck
signal switched           # another deck became current, or the list of decks changed

const PATH := "user://decks.json"
const KEEP := ["id", "name", "set", "set_name", "collector_number", "rarity", "image_uris", "card_faces",
	"scryfall_uri", "prices", "legalities", "type_line", "mana_cost", "oracle_text", "flavor_text", "power",
	"toughness", "loyalty", "artist", "layout", "cmc", "colors", "released_at"]
const MAX_QTY := 99

var decks := {}
var current := ""
var deck: Array = []


func _init() -> void:
	load_decks()


func load_decks() -> void:
	var data: Variant = Settings.read_json(PATH, {})
	if not FileAccess.file_exists(PATH):
		# first run: bring the Python app's decks over (read only there)
		data = Settings.read_json(Settings.python_dir().path_join("decks.json"), {})
	decks = {}
	var stored: Variant = data.get("decks", {})
	if stored is Dictionary:
		for k in stored:
			decks[str(k)] = _clean(stored[k])
	if decks.is_empty():
		decks["My deck"] = []
	current = str(data.get("current", ""))
	if not decks.has(current):
		current = decks.keys()[0]
	deck = decks[current]


static func _clean(entries: Variant) -> Array:
	var out := []
	if entries is Array:
		for e in entries:
			if e is Dictionary and e.get("card") is Dictionary and int(e.get("qty", 0)) > 0:
				e["qty"] = int(e["qty"])
				out.append(e)
	return out


func save() -> void:
	Settings.write_json(PATH, {"current": current, "decks": decks}, " ")


func names() -> Array:
	return decks.keys()


func unique_name(wanted: String, ignore := "") -> String:
	var base := wanted.strip_edges() if wanted.strip_edges() else "Deck"
	var name := base
	var n := 2
	while decks.has(name) and name != ignore:
		name = "%s %d" % [base, n]
		n += 1
	return name


func switch_to(name: String) -> void:
	if not decks.has(name):
		return
	current = name
	deck = decks[name]
	save()
	switched.emit()


func new_deck(name: String) -> String:
	name = unique_name(name)
	decks[name] = []
	switch_to(name)
	return name


func rename(new_name: String) -> void:
	new_name = unique_name(new_name, current)
	if new_name == current:
		return
	var renamed := {}
	for k in decks:      # keep the order
		renamed[new_name if k == current else k] = decks[k]
	decks = renamed
	switch_to(new_name)


func delete_current() -> void:
	decks.erase(current)
	if decks.is_empty():
		decks["My deck"] = []
	switch_to(decks.keys()[0])


func clear() -> void:
	deck.clear()
	_changed()


## Entries saved before a field was kept (e.g. released_at) are missing it: fetch the current cards from
## Scryfall by id and update them (prices refresh too). Returns how many were updated, or -1 on error.
func refresh_missing(field: String) -> int:
	var stale := deck.filter(func(e): return not e["card"].has(field))
	var updated := 0
	for start in range(0, stale.size(), 75):
		var chunk := stale.slice(start, start + 75)
		var body := {"identifiers": chunk.map(func(e): return {"id": e["card"]["id"]})}
		var data: Dictionary = await Scryfall.post_json(Scryfall.API + "/cards/collection", body)
		if data.get("object") == "error":
			return -1
		var by_id := {}
		for c in data.get("data", []):
			by_id[c.get("id")] = c
		for e in chunk:
			if by_id.has(e["card"]["id"]) and deck.has(e):
				e["card"] = trim(by_id[e["card"]["id"]])
				updated += 1
	if updated:
		_changed()
	return updated


# ------------------------------------------------------------------ cards
func entry_for(card: Dictionary) -> Variant:
	for e in deck:
		if e["card"]["id"] == card.get("id"):
			return e
	return null


func copies(card: Dictionary) -> int:
	var e: Variant = entry_for(card)
	return e["qty"] if e else 0


func count() -> int:
	var n := 0
	for e in deck:
		n += e["qty"]
	return n


static func trim(card: Dictionary) -> Dictionary:
	var out := {}
	for k in KEEP:
		if card.has(k):
			out[k] = card[k]
	return out


func add(card: Dictionary, n := 1, commander := false) -> void:
	_add_quiet(card, n, commander)
	_sort()
	_changed()


func _add_quiet(card: Dictionary, n: int, commander: bool) -> void:
	var e: Variant = entry_for(card)
	if e:
		e["qty"] = mini(MAX_QTY, e["qty"] + n)
		if commander:
			e["commander"] = true
	else:
		e = {"card": trim(card), "qty": mini(MAX_QTY, n)}
		if commander:
			e["commander"] = true
		deck.append(e)


## Many cards at once (a pasted deck list): found = [[Want, card], ...].
func add_many(found: Array) -> void:
	for pair in found:
		_add_quiet(pair[1], pair[0].qty, pair[0].commander)
	_sort()
	_changed()


func set_qty(entry: Dictionary, qty: int) -> void:
	if qty <= 0:
		remove(entry)
		return
	entry["qty"] = mini(MAX_QTY, qty)
	_changed()


func remove(entry: Dictionary) -> void:
	deck.erase(entry)
	_changed()


func _sort() -> void:
	deck.sort_custom(func(a, b):
		var ca: bool = not a.get("commander", false)
		var cb: bool = not b.get("commander", false)
		if ca != cb:
			return cb      # commanders first
		return str(a["card"]["name"]).to_lower() < str(b["card"]["name"]).to_lower())


func _changed() -> void:
	save()
	changed.emit()


## [total_usd, cards_without_a_price]: Scryfall's daily estimates, non-foil where there is one.
func price_total() -> Array:
	var total := 0.0
	var unpriced := 0
	for e in deck:
		var prices: Dictionary = e["card"].get("prices", {}) if e["card"].get("prices") is Dictionary else {}
		var price: Variant = null
		for k in ["usd", "usd_foil", "usd_etched"]:
			if prices.get(k):
				price = prices[k]
				break
		if price == null:
			unpriced += e["qty"]
		else:
			total += float(price) * e["qty"]
	return [total, unpriced]
