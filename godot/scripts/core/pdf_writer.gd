class_name PdfWriter
extends RefCounted
## A tiny PDF 1.4 writer for print sheets: card images at true size, crop marks, one note line per page.
## No dependencies. JPEG files are embedded untouched (DCTDecode); PNG files are re-encoded as a JPEG plus a
## Flate-compressed alpha soft mask, so the rounded card corners stay transparent.
## Safe to run on a worker thread (it only touches its own data and files).

const MM := 72.0 / 25.4
const JPEG_QUALITY := 0.92

var _objects: Array[PackedByteArray] = []


## Returns "" on success, or an error message. `images` = file paths, already repeated for copies.
static func write(path: String, layout: SheetLayout, images: Array, title := "Card sheets", note := "") -> String:
	if not layout.fits():
		return "The cards do not fit on this paper."
	return PdfWriter.new()._write(path, layout, images, title, note)


func _add(body: PackedByteArray) -> int:
	_objects.append(body)
	return _objects.size()        # object numbers start at 1


func _reserve() -> int:
	return _add(PackedByteArray())


static func _bytes(s: String) -> PackedByteArray:
	return s.to_ascii_buffer()


static func _stream(dict: String, data: PackedByteArray) -> PackedByteArray:
	var out := _bytes("<< %s /Length %d >>\nstream\n" % [dict, data.size()])
	out.append_array(data)
	out.append_array(_bytes("\nendstream"))
	return out


## Latin-1 text for a PDF string literal (WinAnsi matches Latin-1 for · and ©), with ( ) \ escaped.
static func _pdf_text(s: String) -> PackedByteArray:
	var out := PackedByteArray()
	for ch in s:
		var code := ch.unicode_at(0)
		if ch in ["(", ")", "\\"]:
			out.append(92)
		out.append(code if code < 256 else 63)
	return out


func _write(path: String, layout: SheetLayout, images: Array, title: String, note: String) -> String:
	var catalog := _reserve()
	var pages_obj := _reserve()
	var font := _add(_bytes("<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>"))
	var info := PackedByteArray(_bytes("<< /Title ("))
	info.append_array(_pdf_text(title))
	info.append_array(_bytes(") /Creator (Scryfall Browser) >>"))
	var info_obj := _add(info)

	# each distinct image once
	var xobj := {}          # path -> object number
	for p in images:
		if xobj.has(p):
			continue
		var n := _image(p)
		if n < 0:
			return "Could not read %s" % p.get_file()
		xobj[p] = n

	var pw := layout.page_w * MM
	var ph := layout.page_h * MM
	var per := layout.per_sheet()
	var sheets := layout.sheets_for(images.size())
	var kids := []
	for page in sheets:
		var used := {}
		var cs := PackedByteArray()
		for i in range(page * per, mini(images.size(), (page + 1) * per)):
			var at := layout.slot(i - page * per)
			var name := "Im%d" % xobj[images[i]]
			used[name] = xobj[images[i]]
			cs.append_array(_bytes("q %.3f 0 0 %.3f %.3f %.3f cm /%s Do Q\n" % [layout.card_w * MM, layout.card_h * MM,
				at.x * MM, (layout.page_h - at.y - layout.card_h) * MM, name]))
		cs.append_array(_bytes("0.3 w 0 0 0 RG\n"))
		for seg in layout.marks():
			cs.append_array(_bytes("%.3f %.3f m %.3f %.3f l S\n" % [seg[0].x * MM, (layout.page_h - seg[0].y) * MM,
				seg[1].x * MM, (layout.page_h - seg[1].y) * MM]))
		if note and layout.margin >= 3:
			var line := "%s  ·  sheet %d of %d" % [note, page + 1, sheets]
			var width := line.length() * 5.5 * 0.5          # Helvetica averages about half an em
			cs.append_array(_bytes("BT /F1 5.5 Tf 0.45 g %.3f %.3f Td (" % [(pw - width) / 2, 1.6 * MM]))
			cs.append_array(_pdf_text(line))
			cs.append_array(_bytes(") Tj ET\n"))
		var content := _add(_stream("", cs))
		var res := "/Font << /F1 %d 0 R >> /XObject << " % font
		for nm in used:
			res += "/%s %d 0 R " % [nm, used[nm]]
		res += ">>"
		kids.append(_add(_bytes("<< /Type /Page /Parent %d 0 R /MediaBox [0 0 %.3f %.3f] /Resources << %s >> /Contents %d 0 R >>"
			% [pages_obj, pw, ph, res, content])))
	_objects[catalog - 1] = _bytes("<< /Type /Catalog /Pages %d 0 R >>" % pages_obj)
	_objects[pages_obj - 1] = _bytes("<< /Type /Pages /Kids [%s] /Count %d >>"
		% [" ".join(kids.map(func(k): return "%d 0 R" % k)), kids.size()])

	# assemble
	var out := PackedByteArray(_bytes("%PDF-1.4\n%"))
	out.append_array(PackedByteArray([0xE2, 0xE3, 0xCF, 0xD3, 0x0A]))
	var offsets := []
	for i in _objects.size():
		offsets.append(out.size())
		out.append_array(_bytes("%d 0 obj\n" % (i + 1)))
		out.append_array(_objects[i])
		out.append_array(_bytes("\nendobj\n"))
	var xref := out.size()
	var table := "xref\n0 %d\n0000000000 65535 f \n" % (_objects.size() + 1)
	for o in offsets:
		table += "%010d 00000 n \n" % o
	table += "trailer\n<< /Size %d /Root %d 0 R /Info %d 0 R >>\nstartxref\n%d\n%%EOF\n" % [_objects.size() + 1, catalog, info_obj, xref]
	out.append_array(_bytes(table))

	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return "Can't write %s (%s)" % [path.get_file(), error_string(FileAccess.get_open_error())]
	f.store_buffer(out)
	f.close()
	return ""


## Adds an image XObject; returns its object number, or -1.
func _image(path: String) -> int:
	var data := FileAccess.get_file_as_bytes(path)
	if data.is_empty():
		return -1
	var is_jpeg := data.size() > 3 and data[0] == 0xFF and data[1] == 0xD8
	if is_jpeg:
		var sof := _jpeg_info(data)
		if sof.size() == 3:
			var cs := "/DeviceGray" if sof[2] == 1 else "/DeviceCMYK" if sof[2] == 4 else "/DeviceRGB"
			return _add(_stream("/Type /XObject /Subtype /Image /Width %d /Height %d /ColorSpace %s /BitsPerComponent 8 /Filter /DCTDecode"
				% [sof[0], sof[1], cs], data))
	var img := Image.new()
	if img.load_png_from_buffer(data) != OK and img.load_jpg_from_buffer(data) != OK:
		return -1
	img.convert(Image.FORMAT_RGBA8)
	var w := img.get_width()
	var h := img.get_height()
	var smask := ""
	if img.detect_alpha() != Image.ALPHA_NONE:
		var rgba := img.get_data()
		var alpha := PackedByteArray()
		alpha.resize(w * h)
		for i in w * h:
			alpha[i] = rgba[i * 4 + 3]
		var mask := _add(_stream("/Type /XObject /Subtype /Image /Width %d /Height %d /ColorSpace /DeviceGray /BitsPerComponent 8 /Filter /FlateDecode"
			% [w, h], alpha.compress(FileAccess.COMPRESSION_DEFLATE)))
		smask = " /SMask %d 0 R" % mask
	img.convert(Image.FORMAT_RGB8)
	var jpg := img.save_jpg_to_buffer(JPEG_QUALITY)
	return _add(_stream("/Type /XObject /Subtype /Image /Width %d /Height %d /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode%s"
		% [w, h, smask], jpg))


## [width, height, components] from a JPEG's SOF marker, or [] if not found.
static func _jpeg_info(d: PackedByteArray) -> Array:
	var i := 2
	while i + 9 < d.size():
		if d[i] != 0xFF:
			return []
		var marker := d[i + 1]
		var length := (d[i + 2] << 8) | d[i + 3]
		if marker >= 0xC0 and marker <= 0xCF and marker not in [0xC4, 0xC8, 0xCC]:
			return [(d[i + 7] << 8) | d[i + 8], (d[i + 5] << 8) | d[i + 6], d[i + 9]]
		i += 2 + length
	return []
