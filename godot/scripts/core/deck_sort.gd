class_name DeckSort
extends RefCounted
## Sorting a deck locally, with the same choices as the search sort chips (Scryfall sorts searches itself).
## Commanders always stay first; ties fall back to the name.
##   Name A–Z · Price high to low · Released newest first · Color W U B R G, then multicolour, then colourless
##   Rarity mythic first · Mana value low to high
## Older deck entries were saved without cmc / colors / released_at, so cmc and colours are worked out from the
## mana cost; a missing release date sorts last.

const COLOR_ORDER := {"W": 0, "U": 1, "B": 2, "R": 3, "G": 4}
const RARITY_ORDER := {"mythic": 0, "special": 1, "bonus": 1, "rare": 2, "uncommon": 3, "common": 4}


static func sort_entries(entries: Array, key: String) -> Array:
	var out := entries.duplicate()
	out.sort_custom(func(a, b): return _before(a, b, key))
	return out


static func _before(a: Dictionary, b: Dictionary, key: String) -> bool:
	var ca: bool = a.get("commander", false)
	var cb: bool = b.get("commander", false)
	if ca != cb:
		return ca
	var ka: Variant = value(a["card"], key)
	var kb: Variant = value(b["card"], key)
	if ka != kb:
		return ka < kb
	return str(a["card"]["name"]).to_lower() < str(b["card"]["name"]).to_lower()


## A key where smaller sorts first.
static func value(card: Dictionary, key: String) -> Variant:
	match key:
		"Price":
			return -price(card)              # highest first; no price (-1) ends up last
		"Released":
			var d := str(card.get("released_at", ""))
			return "~" if d.is_empty() else _invert_date(d)
		"Color":
			return color_rank(card)
		"Rarity":
			return RARITY_ORDER.get(str(card.get("rarity", "")), 9)
		"Mana value":
			return cmc(card)
	return str(card.get("name", "")).to_lower()


static func price(card: Dictionary) -> float:
	var prices: Variant = card.get("prices")
	if prices is Dictionary:
		for k in ["usd", "usd_foil", "usd_etched"]:
			if prices.get(k):
				return float(prices[k])
	return -1.0


## "2023-04-21" -> a string that sorts newest first.
static func _invert_date(d: String) -> String:
	var out := ""
	for ch in d:
		out += str(9 - int(ch)) if ch.is_valid_int() else ch
	return out


static func mana_cost(card: Dictionary) -> String:
	if card.get("mana_cost"):
		return str(card["mana_cost"])
	var faces: Variant = card.get("card_faces")
	if faces is Array and faces.size() > 0 and faces[0] is Dictionary:
		return str(faces[0].get("mana_cost", ""))
	return ""


static func cmc(card: Dictionary) -> float:
	if card.has("cmc"):
		return float(card["cmc"])
	var total := 0.0
	for sym in Mana.symbols_in(mana_cost(card)):
		var inner := sym.substr(1, sym.length() - 2)
		if inner.is_valid_int():
			total += int(inner)
		elif inner not in ["X", "Y", "Z"]:
			total += 1          # a coloured, hybrid or phyrexian pip
	return total


## 0-4 for one colour (W U B R G), 5 for multicolour, 6 for colourless.
static func color_rank(card: Dictionary) -> int:
	var colors: Array = card.get("colors", []) if card.get("colors") is Array else []
	if colors.is_empty():
		var seen := {}
		for sym in Mana.symbols_in(mana_cost(card)):
			for part in sym.substr(1, sym.length() - 2).split("/"):
				if COLOR_ORDER.has(part):
					seen[part] = true
		colors = seen.keys()
	if colors.is_empty():
		return 6
	if colors.size() > 1:
		return 5
	return COLOR_ORDER.get(str(colors[0]), 6)
