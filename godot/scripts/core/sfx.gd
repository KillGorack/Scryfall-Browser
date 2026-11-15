extends Node
## UI sounds, synthesised at start-up (no audio files): blips, an arpeggio when a card joins the deck,
## a falling one when it leaves, and a dubstep "wub" when search results land.
##   Sfx.play("add")

const RATE := 22050
const VOICES := 6

var enabled := true
var _streams := {}
var _players: Array[AudioStreamPlayer] = []
var _last_hover := 0


func _ready() -> void:
	enabled = bool(Settings.get_value("sound", true))
	for i in VOICES:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_players.append(p)
	_streams["hover"] = _wav(_blip(2200.0, 2600.0, 0.035, 0.05, "sine"))
	_streams["click"] = _wav(_blip(660.0, 990.0, 0.06, 0.12, "square"))
	_streams["add"] = _wav(_arp([523.25, 659.25, 783.99, 1046.5], 0.055, 0.13))
	_streams["remove"] = _wav(_arp([783.99, 587.33, 392.0], 0.06, 0.12))
	_streams["error"] = _wav(_blip(140.0, 90.0, 0.22, 0.16, "square"))
	_streams["wub"] = _wav(_wub(0.62))
	_streams["swoosh"] = _wav(_sweep(0.32))


func toggle() -> bool:
	enabled = not enabled
	Settings.put("sound", enabled)
	return enabled


func play(sound: String, pitch := 1.0) -> void:
	if not enabled or not _streams.has(sound):
		return
	if sound == "hover":                     # hovering across a grid would machine-gun otherwise
		var now := Time.get_ticks_msec()
		if now - _last_hover < 60:
			return
		_last_hover = now
	for p in _players:
		if not p.playing:
			p.stream = _streams[sound]
			p.pitch_scale = pitch
			p.play()
			return


# ------------------------------------------------------------------ synthesis
func _wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		data.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = data
	return w


static func _osc(kind: String, phase: float) -> float:
	match kind:
		"square": return 1.0 if fmod(phase, 1.0) < 0.5 else -1.0
		"saw": return fmod(phase, 1.0) * 2.0 - 1.0
		"tri": return 1.0 - 4.0 * absf(fmod(phase, 1.0) - 0.5)
	return sin(phase * TAU)


## One note sliding from f0 to f1, with a fast attack and exponential decay.
static func _blip(f0: float, f1: float, dur: float, vol: float, kind: String) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var phase := 0.0
	for i in n:
		var x := float(i) / n
		phase += lerpf(f0, f1, x) / RATE
		var env := minf(1.0, i / (RATE * 0.003)) * exp(-x * 5.0)
		out[i] = _osc(kind, phase) * env * vol
	return out


static func _arp(freqs: Array, step: float, vol: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for k in freqs.size():
		var note := _blip(freqs[k], freqs[k] * 1.003, step * (2.2 if k == freqs.size() - 1 else 1.0), vol, "tri")
		var bright := _blip(freqs[k] * 2.0, freqs[k] * 2.0, step, vol * 0.25, "square")
		for i in bright.size():
			note[i] += bright[i]
		out.append_array(note)
	return out


## The wub: a saw bass whose harmonics open and close with a wobble LFO (a poor man's filter sweep).
static func _wub(dur: float) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var f := 55.0
	for i in n:
		var t := float(i) / RATE
		var lfo := 0.5 - 0.5 * cos(TAU * (5.0 + t * 6.0) * t)        # the wobble speeds up
		var s := 0.0
		for k in range(1, 18):
			s += sin(TAU * f * k * t) / k * pow(lfo, (k - 1) * 0.22)
		s += sin(TAU * f * 0.5 * t) * 0.6                               # sub
		var env := minf(1.0, t / 0.01) * clampf((dur - t) / 0.12, 0.0, 1.0)
		out[i] = tanh(s * 1.4) * env * 0.28
	return out


static func _sweep(dur: float) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var phase := 0.0
	for i in n:
		var x := float(i) / n
		phase += lerpf(250.0, 1400.0, x * x) / RATE
		var env := sin(PI * x) * (0.7 + 0.3 * sin(x * 60.0))
		out[i] = (_osc("tri", phase) * 0.7 + (randf() * 2.0 - 1.0) * 0.15 * x) * env * 0.1
	return out
