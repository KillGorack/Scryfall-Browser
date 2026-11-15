extends Node
## Settings that save themselves: Settings.put("theme", "light") writes user://settings.json.
## user:// is ~/.local/share/ScryfallBrowserGodot (project setting custom_user_dir_name).
##
## The Python version keeps its data in ~/.local/share/ScryfallBrowser. We never write there:
## on the very first run its decks are copied in, and its image cache is read as a fallback.

const APP_NAME := "ScryfallBrowser"
const APP_TITLE := "Scryfall Browser"
const PATH := "user://settings.json"

var data: Dictionary = {}


const FROM_PYTHON := ["theme", "font_size", "sort", "print", "sidebar_w", "deck_hidden", "details_hidden"]


func _init() -> void:
	if FileAccess.file_exists(PATH):
		data = read_json(PATH, {})
	else:
		# first run: take over the Python app's preferences (read only there)
		var old: Dictionary = read_json(python_dir().path_join("settings.json"), {})
		for k in FROM_PYTHON:
			if old.has(k):
				data[k] = old[k]
		write_json(PATH, data)


func get_value(key: String, default: Variant = null) -> Variant:
	return data.get(key, default)


func put(key: String, value: Variant) -> void:
	data[key] = value
	write_json(PATH, data)


func version() -> String:
	return str(ProjectSettings.get_setting("application/config/version", "0.0.0"))


## ~/.local/share/ScryfallBrowser (or %APPDATA%\ScryfallBrowser): the Python app's folder, read only.
func python_dir() -> String:
	var base := OS.get_environment("APPDATA") if OS.get_name() == "Windows" else OS.get_environment("XDG_DATA_HOME")
	if base.is_empty():
		base = OS.get_environment("HOME").path_join(".local/share")
	return base.path_join(APP_NAME)


func read_json(path: String, default: Variant) -> Variant:
	if not FileAccess.file_exists(path):
		return default
	var text := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(text)
	return parsed if typeof(parsed) == typeof(default) else default


## Write via a temp file and rename, so a crash mid-write never leaves half a file.
func write_json(path: String, value: Variant, indent := "  ") -> bool:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var tmp := path + ".part"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(value, indent, false))
	f.close()
	return DirAccess.rename_absolute(tmp, path) == OK
