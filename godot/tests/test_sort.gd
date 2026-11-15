extends Node
## Run: godot --headless --path . res://tests/test_sort.tscn  (prints the current deck under each sort)
func _ready():
	var store := DeckStore.new()
	print("deck: ", store.current, " (", store.deck.size(), " entries)")
	if OS.get_cmdline_user_args().has("--refresh"):
		print("refreshed: ", await store.refresh_missing("released_at"))
	for key in ["Name", "Price", "Released", "Color", "Rarity", "Mana value"]:
		var top := DeckSort.sort_entries(store.deck, key).slice(0, 5)
		print("%-10s " % key, " | ".join(top.map(func(e): return "%s [%s]" % [e["card"]["name"], str(DeckSort.value(e["card"], key))])))
	get_tree().quit()
