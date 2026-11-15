extends Node
## Run: godot --headless --path . res://tests/test_core.tscn  (SCRATCH=dir for the PDF)
func _ready():
	var text := "Commander\n1 Y'shtola, Night's Blessed (FIC) 7\n\nDeck\n1 Sol Ring (SOC) 128\n4 Plains (HOB) 194\n1 Cut a Deal (PLST) ONC-63\n2x Lightning Bolt\nSideboard\n1 Nope\n"
	for w in DeckList.parse(text):
		print("want ", w.qty, " | ", w.name, " | ", w.set_code, " | ", w.number, " | cmd=", w.commander)
	var s := SheetLayout.settings_from({"paper": "Letter", "landscape": true, "margin_mm": 6.35})
	var lay := SheetLayout.new(s)
	print("layout ", lay.cols, "x", lay.rows, " marks ", lay.marks().size(), " allfit ", lay.all_marks_fit())
	var cache := OS.get_environment("HOME") + "/.local/share/ScryfallBrowser/cache/"
	var imgs := []
	for f in DirAccess.get_files_at(cache):
		if f.begins_with("large_") and imgs.size() < 5:
			imgs.append(cache + f)
	# one PNG (alpha corners) through the app's own downloader
	var deck: Dictionary = DeckStore.new().deck[0]["card"]
	var png := await Scryfall.fetch(Scryfall.image_url(Scryfall.faces(deck)[0], "png"), true)
	print("png fetched: ", png)
	imgs.append(ProjectSettings.globalize_path(png))
	imgs.append(ProjectSettings.globalize_path(png))
	print("images ", imgs.map(func(p): return p.get_file().left(12)))
	var out := OS.get_environment("SCRATCH") + "/test.pdf"
	print("pdf: '", PdfWriter.write(out, lay, imgs, "Card sheets", "note · test ©"), "' -> ", out)
	get_tree().quit()
