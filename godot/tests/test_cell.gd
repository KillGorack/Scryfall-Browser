extends Control
## Run: godot --headless --path . res://tests/test_cell.tscn  (a card cell must keep its size in every state;
## the last line shows the old bold caption for comparison)
func _ready():
	var grid := CardGrid.new()
	add_child(grid)
	grid.set_cards([{"id": "a", "name": "Some Card"}], func(c): return c["name"])
	await get_tree().process_frame
	var cell: PanelContainer = grid._cells["a"]
	var sizes := []
	for v in [["CellIdle", "Small"], ["CellHover", "SmallLit"], ["CellSelected", "SmallLit"], ["CellSelected", "Strong"]]:
		cell.theme_type_variation = v[0]
		(cell.get_meta("name") as Label).theme_type_variation = v[1]
		await get_tree().process_frame
		sizes.append("%s/%s %s" % [v[0], v[1], cell.get_combined_minimum_size()])
	print(" | ".join(sizes))
	get_tree().quit()
