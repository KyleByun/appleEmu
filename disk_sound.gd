extends Node
# Apple Disk II mechanics.
#
# Seek, spindle, track-0 grind and insert/eject use recordings of an IBM PC
# 5.25" drive (Panasonic JU-475-5) by Andres del Campo / RetroDriveSounds,
# CC BY 4.0. See assets/drive_sounds/CREDITS.txt. The recordings are trimmed,
# resampled to 44.1 kHz and level-normalised; the remaining single-step tick is
# synthesised to match the same drive's spectrum (164/491/818 Hz).

const SAMPLE_RATE := 44100
const POOL_SIZE := 20
const SOUND_DIR := "res://assets/drive_sounds/"

var core = null
var enabled := true
var debug := false
var rng := RandomNumberGenerator.new()

var players: Array[AudioStreamPlayer] = []
var next_player := 0
var spin_player: AudioStreamPlayer
var grind_player: AudioStreamPlayer
var seek_player: AudioStreamPlayer

var step_streams: Array[AudioStreamWAV] = []
var insert_stream: AudioStreamWAV
var eject_stream: AudioStreamWAV
var spin_stream: AudioStreamWAV
var grind_stream: AudioStreamWAV
var seek_in_stream: AudioStreamWAV
var seek_out_stream: AudioStreamWAV
var seek_alt_stream: AudioStreamWAV

var spin_level := 0.0
var paused := false
var last_pulses := [-1, -1]
var last_phase := [-1.0, -1.0]
var last_name := ["", ""]
var counts := {"step": 0, "grind": 0, "insert": 0, "eject": 0, "seek": 0}
var seek_dir := 0
var debug_timer := 0.0

func setup(core_node) -> void:
	core = core_node
	rng.randomize()

	step_streams = [
		_make_step(491.0, 818.0),
		_make_step(490.0, 820.0),
	]

	insert_stream = _load_wav("insert.wav")
	if insert_stream == null:
		insert_stream = _make_insert()
	eject_stream = _load_wav("eject.wav")
	if eject_stream == null:
		eject_stream = _make_eject()

	var real_seek = _load_wav("seek.wav")
	if real_seek != null:
		seek_in_stream = real_seek
		seek_out_stream = real_seek
		seek_alt_stream = real_seek
	else:
		seek_in_stream = _make_seek_burst(true, 8, 0.005)
		seek_out_stream = _make_seek_burst(false, 8, 0.005)
		seek_alt_stream = _make_seek_alt(8, 0.006)

	spin_stream = _load_wav("spin.wav")
	if spin_stream == null:
		spin_stream = _make_spin(1.0)
	else:
		spin_stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		spin_stream.loop_begin = 0
		spin_stream.loop_end = int(spin_stream.get_length() * float(spin_stream.mix_rate))

	grind_stream = _load_wav("grind.wav")
	if grind_stream == null:
		grind_stream = _make_grind()

	_build_players()
	_refresh_state()

func _load_wav(name: String) -> AudioStreamWAV:
	var path := SOUND_DIR + name
	# Imported resource when running from the project or an exported .pck.
	if ResourceLoader.exists(path):
		var res = load(path)
		if res is AudioStreamWAV:
			print("drive sound loaded: ", name)
			return res
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.is_empty():
		return null
	var wav := AudioStreamWAV.load_from_buffer(bytes)
	if wav != null:
		print("drive sound loaded: ", name)
	return wav

func set_enabled(value: bool) -> void:
	enabled = value
	set_process(value)
	if value:
		_refresh_state()
	else:
		_stop_all()

func set_debug(value: bool) -> void:
	debug = value

func export_streams(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	if step_streams.size() >= 2:
		step_streams[0].save_to_wav(dir.path_join("step1.wav"))
		step_streams[1].save_to_wav(dir.path_join("step2.wav"))
	spin_stream.save_to_wav(dir.path_join("spin.wav"))
	grind_stream.save_to_wav(dir.path_join("grind.wav"))
	seek_in_stream.save_to_wav(dir.path_join("seek_in.wav"))
	seek_out_stream.save_to_wav(dir.path_join("seek_out.wav"))
	seek_alt_stream.save_to_wav(dir.path_join("seek_alt.wav"))
	insert_stream.save_to_wav(dir.path_join("insert.wav"))
	eject_stream.save_to_wav(dir.path_join("eject.wav"))

func _refresh_state() -> void:
	if core == null:
		return
	for i in range(2):
		last_pulses[i] = int(core.get_stepper_pulses(i))
		last_phase[i] = core.get_phase(i)
		last_name[i] = core.get_disk_name(i)
	spin_level = 0.0
	paused = false

func _stop_all() -> void:
	if spin_player != null:
		spin_player.stop()
	if grind_player != null:
		grind_player.stop()
	if seek_player != null:
		seek_player.stop()
	for p in players:
		p.stop()
	spin_level = 0.0

func _process(delta: float) -> void:
	if core == null or not enabled:
		return

	if core.is_paused():
		if not paused:
			paused = true
			_stop_all()
			_refresh_state()
		return
	paused = false

	var any_motor := false
	for i in range(2):
		var status: int = core.get_disk_status(i)
		var phase: float = core.get_phase(i)
		var disk_name: String = core.get_disk_name(i)

		if disk_name != last_name[i]:
			if disk_name == "":
				_play(eject_stream, -10.0, rng.randf_range(0.95, 1.05))
				counts["eject"] += 1
			else:
				_play(insert_stream, -9.0, rng.randf_range(0.95, 1.05))
				counts["insert"] += 1
			last_name[i] = disk_name
			last_pulses[i] = int(core.get_stepper_pulses(i))
			last_phase[i] = phase

		var pulses: int = int(core.get_stepper_pulses(i))
		if last_pulses[i] < 0 or pulses < last_pulses[i]:
			last_pulses[i] = pulses
		var delta_steps: int = pulses - last_pulses[i]
		var dir := 0
		if phase > last_phase[i] + 0.01:
			dir = 1
		elif phase < last_phase[i] - 0.01:
			dir = -1
		elif phase <= 0.01:
			dir = -1
		if delta_steps > 0:
			var at_stop: bool = phase <= 0.01 and last_phase[i] <= 0.01
			if delta_steps == 1:
				var stream: AudioStreamWAV = step_streams[counts["step"] % step_streams.size()]
				var pitch := rng.randf_range(0.94, 1.06)
				if dir > 0:
					pitch *= 1.06
				elif dir < 0:
					pitch *= 0.94
				_play(stream, -5.0 + rng.randf_range(-2.0, 1.0), pitch)
				counts["step"] += 1
			else:
				# A real seek is a rapid ratchet of discrete head steps.
				if not at_stop:
					_play_seek(dir)
					counts["seek"] += 1
				var accents := mini(delta_steps, 3)
				for s in range(accents):
					var stream: AudioStreamWAV = step_streams[(counts["step"] + s) % step_streams.size()]
					var pitch := rng.randf_range(0.94, 1.06)
					if dir > 0:
						pitch *= 1.06
					elif dir < 0:
						pitch *= 0.94
					_play(stream, -8.0, pitch)
				counts["step"] += accents

			if at_stop and not grind_player.playing:
				_play_grind()
				counts["grind"] += 1

			last_pulses[i] = pulses
		last_phase[i] = phase

		if status == 1 or status == 2 or status == 5:  # READ / WRITE / SPIN
			any_motor = true

	_update_spin(any_motor, delta)

	if debug:
		debug_timer += delta
		if debug_timer >= 1.0:
			debug_timer = 0.0
			print("drive sound: steps=%d seek=%d grind=%d insert=%d eject=%d" % [counts["step"], counts["seek"], counts["grind"], counts["insert"], counts["eject"]])

func _update_spin(motor: bool, delta: float) -> void:
	if spin_player == null:
		return
	var target := 1.0 if motor else 0.0
	spin_level = move_toward(spin_level, target, delta * 20.0)
	if motor and not spin_player.playing:
		spin_level = 0.0
		spin_player.volume_db = -60.0
		spin_player.play()
	if spin_player.playing:
		spin_player.volume_db = lerpf(-60.0, 2.0, clampf(spin_level, 0.0, 1.0))
		if not motor and spin_level <= 0.001:
			spin_player.stop()

func _play(stream: AudioStreamWAV, volume_db: float, pitch: float) -> void:
	if stream == null or players.is_empty():
		return
	var p: AudioStreamPlayer = players[next_player]
	next_player = (next_player + 1) % players.size()
	p.stop()
	p.stream = stream
	p.volume_db = volume_db
	p.pitch_scale = maxf(0.5, minf(2.0, pitch))
	p.play()

func _play_grind() -> void:
	if grind_stream == null or grind_player == null:
		return
	grind_player.stop()
	grind_player.stream = grind_stream
	grind_player.pitch_scale = rng.randf_range(0.96, 1.04)
	grind_player.play()

func _play_seek(direction: int) -> void:
	if seek_in_stream == null or seek_player == null:
		return
	if seek_player.playing and direction == seek_dir:
		return
	var reversal := seek_dir != 0 and direction != seek_dir
	var stream: AudioStreamWAV
	if reversal:
		stream = seek_alt_stream
	elif direction > 0:
		stream = seek_in_stream
	elif direction < 0:
		stream = seek_out_stream
	else:
		stream = seek_alt_stream
	seek_dir = direction
	seek_player.stop()
	seek_player.stream = stream
	if reversal:
		seek_player.pitch_scale = 1.0
	elif direction > 0:
		seek_player.pitch_scale = 1.05
	elif direction < 0:
		seek_player.pitch_scale = 0.95
	else:
		seek_player.pitch_scale = 1.0
	seek_player.volume_db = -9.0
	seek_player.play()

func _build_players() -> void:
	for i in range(POOL_SIZE):
		var p := AudioStreamPlayer.new()
		p.bus = "Master"
		add_child(p)
		players.append(p)

	spin_player = AudioStreamPlayer.new()
	spin_player.bus = "Master"
	spin_player.stream = spin_stream
	spin_player.volume_db = -60.0
	add_child(spin_player)

	grind_player = AudioStreamPlayer.new()
	grind_player.bus = "Master"
	grind_player.volume_db = -6.0
	add_child(grind_player)

	seek_player = AudioStreamPlayer.new()
	seek_player.bus = "Master"
	seek_player.volume_db = -10.0
	add_child(seek_player)

func _encode(samples: PackedFloat32Array, peak: float, loop: bool) -> AudioStreamWAV:
	var maxv := 0.0
	for v in samples:
		maxv = maxf(maxv, absf(v))
	var scale := peak / maxv if maxv > 0.0 else 0.0
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in range(samples.size()):
		data.encode_s16(i * 2, clampi(int(samples[i] * scale * 32767.0), -32768, 32767))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = data
	if loop:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = samples.size()
	return wav

# Short stepper/head tick: ~700 Hz body plus ~1.5 kHz head resonance.
func _make_step(f1: float, f2: float) -> AudioStreamWAV:
	var duration := 0.050
	var n := int(SAMPLE_RATE * duration)
	var s := PackedFloat32Array()
	s.resize(n)
	var noise_lp := 0.0
	for i in range(n):
		var t := float(i) / float(SAMPLE_RATE)
		var attack := clampf(t / 0.006, 0.0, 1.0)
		var tick_env := attack * exp(-t * 35.0)
		var body_env := attack * exp(-t * 18.0)
		var nz := rng.randf_range(-1.0, 1.0)
		noise_lp += 0.35 * (nz - noise_lp)
		var noise_hp := nz - noise_lp
		var tick := sin(TAU * 164.0 * t) * 0.15
		tick += sin(TAU * f1 * t) * 0.55
		tick += sin(TAU * f2 * t) * 0.60
		tick += sin(TAU * 1200.0 * t) * 0.12
		tick += sin(TAU * 2500.0 * t) * 0.15
		tick += noise_hp * 0.12 * exp(-t * 120.0)
		var body := sin(TAU * 95.0 * t) * 0.05
		body += sin(TAU * 164.0 * t) * 0.12
		body += sin(TAU * 240.0 * t) * 0.08
		s[i] = tick * tick_env + body * body_env * 0.6
	return _encode(s, 0.10, false)

# Spindle whir: band-limited noise (roughly 0.7-6 kHz), light 5 Hz modulation,
# crossfaded into a seamless loop.
func _make_spin(duration: float) -> AudioStreamWAV:
	var n := int(SAMPLE_RATE * duration)
	var fade := int(SAMPLE_RATE * 0.05)
	var total := n + fade
	var s := PackedFloat32Array()
	s.resize(total)
	var hp_prev := 0.0
	var hp := 0.0
	var lp := 0.0
	for i in range(total):
		var t := float(i) / float(SAMPLE_RATE)
		var x := rng.randf_range(-1.0, 1.0)
		hp = 0.85 * (hp + x - hp_prev)
		hp_prev = x
		lp += 0.5 * (hp - lp)
		var mod := 0.85 + 0.15 * sin(TAU * 5.0 * t)
		s[i] = lp * mod
		s[i] += sin(TAU * 95.0 * t) * 0.12 + sin(TAU * 190.0 * t) * 0.06
	for i in range(fade):
		var t := float(i) / float(fade)
		s[i] = s[i] * t + s[n + i] * (1.0 - t)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in range(n):
		out[i] = s[i]
	return _encode(out, 0.025, true)

# A seek is a rapid sequence of discrete head steps, not a continuous tone.
# 8 step impulses at 5 ms intervals give the "brrr" of a moving shaft; rising
# and falling variants give the direction, the alternating one a reversal.
func _make_seek_burst(rising: bool, count: int, interval: float) -> AudioStreamWAV:
	var impulse := 0.055
	var duration := count * interval + impulse + 0.015
	var n := int(SAMPLE_RATE * duration)
	var s := PackedFloat32Array()
	s.resize(n)
	var ni := int(SAMPLE_RATE * impulse)
	for k in range(count):
		var start := int(float(k) * interval * float(SAMPLE_RATE))
		var frac := float(k) / float(max(1, count - 1))
		var mult := 1.0 + (0.10 * frac if rising else -0.08 * frac)
		for j in range(ni):
			var idx := start + j
			if idx >= n:
				break
			var t := float(j) / float(SAMPLE_RATE)
			var env := clampf(t / 0.006, 0.0, 1.0) * exp(-t * 45.0)
			var v := sin(TAU * 700.0 * mult * t) * 0.20
			v += sin(TAU * 1550.0 * mult * t) * 0.45
			v += sin(TAU * 3410.0 * mult * t) * 0.15
			v += sin(TAU * 220.0 * t) * 0.16
			s[idx] += v * env
	return _encode(s, 0.30, false)

func _make_seek_alt(count: int, interval: float) -> AudioStreamWAV:
	var impulse := 0.055
	var duration := count * interval + impulse + 0.015
	var n := int(SAMPLE_RATE * duration)
	var s := PackedFloat32Array()
	s.resize(n)
	var ni := int(SAMPLE_RATE * impulse)
	for k in range(count):
		var start := int(float(k) * interval * float(SAMPLE_RATE))
		var mult := 1.08 if (k % 2) == 0 else 0.92
		for j in range(ni):
			var idx := start + j
			if idx >= n:
				break
			var t := float(j) / float(SAMPLE_RATE)
			var env := clampf(t / 0.006, 0.0, 1.0) * exp(-t * 45.0)
			var v := sin(TAU * 700.0 * mult * t) * 0.20
			v += sin(TAU * 1550.0 * mult * t) * 0.45
			v += sin(TAU * 3410.0 * mult * t) * 0.15
			v += sin(TAU * 220.0 * t) * 0.16
			s[idx] += v * env
	return _encode(s, 0.30, false)

# Track-0 stop: low grind plus high-frequency rattle, like the classic boot buzz.
func _make_grind() -> AudioStreamWAV:
	var duration := 0.80
	var n := int(SAMPLE_RATE * duration)
	var s := PackedFloat32Array()
	s.resize(n)
	var w := TAU * 3600.0 / float(SAMPLE_RATE)
	var c := 2.0 * 0.98 * cos(w)
	var r2 := 0.98 * 0.98
	var y1 := 0.0
	var y2 := 0.0
	for i in range(n):
		var t := float(i) / float(SAMPLE_RATE)
		var attack := clampf(t / 0.008, 0.0, 1.0)
		var release := clampf((duration - t) / 0.12, 0.0, 1.0)
		var nz := rng.randf_range(-1.0, 1.0)
		var y := c * y1 - r2 * y2 + nz
		y2 = y1
		y1 = y
		var rattle := 0.55 + 0.45 * sin(TAU * 22.0 * t + 0.5 * sin(TAU * 6.0 * t))
		var v := sin(TAU * 650.0 * t) * 0.45
		v += y * 0.15
		v += sin(TAU * 1200.0 * t) * 0.08
		v += sin(TAU * 230.0 * t) * 0.15
		v += sin(TAU * 110.0 * t) * 0.30
		s[i] = v * rattle * attack * release
	return _encode(s, 0.55, false)

func _make_insert() -> AudioStreamWAV:
	var duration := 0.12
	var n := int(SAMPLE_RATE * duration)
	var s := PackedFloat32Array()
	s.resize(n)
	for i in range(n):
		var t := float(i) / float(SAMPLE_RATE)
		var env := clampf(t / 0.004, 0.0, 1.0) * exp(-t * 35.0)
		var v := sin(TAU * 900.0 * t) * 0.40
		v += sin(TAU * 1700.0 * t) * 0.30
		v += sin(TAU * 180.0 * t) * 0.25 * exp(-t * 18.0)
		v += rng.randf_range(-1.0, 1.0) * 0.10 * exp(-t * 100.0)
		s[i] = v * env
	return _encode(s, 0.15, false)

func _make_eject() -> AudioStreamWAV:
	var duration := 0.30
	var n := int(SAMPLE_RATE * duration)
	var s := PackedFloat32Array()
	s.resize(n)
	var lp := 0.0
	for i in range(n):
		var t := float(i) / float(SAMPLE_RATE)
		var env := clampf(t / 0.01, 0.0, 1.0) * clampf((duration - t) / 0.10, 0.0, 1.0)
		var noise := rng.randf_range(-1.0, 1.0)
		lp += 0.6 * (noise - lp)
		var v := lp * (0.55 + 0.45 * sin(TAU * 12.0 * t))
		v += sin(TAU * 6000.0 * t) * 0.15 * exp(-t * 18.0)
		v += sin(TAU * 150.0 * t) * 0.20 * exp(-t * 14.0)
		s[i] = v * env
	return _encode(s, 0.12, false)
