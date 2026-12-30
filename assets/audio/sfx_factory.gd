extends Node
## Instantiate once per world/main as AudioManager.
## Uses real CC-licensed bus/diesel OGG recordings for engine idle, revving, and ignition start
## when available, with procedural signed-16 PCM fallback for utility SFX and offline synthesis.
const RATE: int = 22050
const REAL_IDLE_PATH: String = "res://assets/audio/bus_engine_idle.ogg"
const REAL_REV_PATH: String = "res://assets/audio/bus_engine_rev.ogg"
const REAL_START_PATH: String = "res://assets/audio/bus_engine_start.ogg"
const LENGTHS := {&"engine_idle": 1.0, &"ignition": 0.85, &"refuel": 0.68,
	&"wrench": 0.32, &"tape": 0.45, &"stamp": 0.24, &"klaxon": 0.87,
	&"chime": 0.39, &"engine_stop": 0.55, &"scrape": 0.2,
	&"gear_shift": 0.24, &"engine_rev_limiter": 0.16,
	&"footstep": 0.14, &"footstep_metal": 0.14, &"door_slide": 0.62,
	&"bus_horn": 0.55, &"reverse_beep": 0.28, &"impact": 0.34,
	&"radio_blip": 0.22, &"rkn_stomp": 0.48, &"rain_ambience": 1.8,
	&"radio_lofi": 3.2, &"radio_shanson": 3.2, &"radio_static": 1.4}
const ALIASES := {&"engine_start": &"ignition", &"ignition_crank": &"ignition",
	&"refuel_glug": &"refuel", &"wrench_clank": &"wrench", &"duct_tape": &"tape",
	&"duct_tape_rip": &"tape", &"rkn_warning": &"klaxon", &"notification": &"chime",
	&"horn": &"bus_horn"}
static var _cache: Dictionary[StringName, AudioStreamWAV] = {}
static var _loops: Dictionary[String, AudioStreamWAV] = {}
## Optional one-shot, left empty until a startup clip is selected.
@export var startup_easter_egg: AudioStream
var _idle: AudioStreamPlayer
var _rev: AudioStreamPlayer
var _starter: AudioStreamPlayer
var _rain: AudioStreamPlayer
var _radio_player: AudioStreamPlayer
var radio_channel: int = 0
const RADIO_LABELS := ["Выкл", "88.4 Лоуфай", "101.2 Трасса", "104.0 Помехи"]
var _voices: Array[AudioStreamPlayer] = []
var _cooldown: Dictionary[StringName, int] = {}
var _scanning: bool = false
var _engine_active: bool = false
var _received_telemetry: bool = false
var _target_rpm: float = 820.0
var _smooth_rpm: float = 820.0
var _max_rpm: float = 4800.0
var _load: float = 0.0
var _gear: int = 1
var _shifting: bool = false
var _envelope: float = 0.0
var _phase: float = 0.0
var _limiter_time: float = 0.0
var _crank_time: float = 0.0
var _idle_db: float = -3.0
var _rev_db: float = -16.0
var _rain_level: float = 0.0
var _rng := RandomNumberGenerator.new()


static func synthesize(id: StringName) -> AudioStreamWAV:
	id = ALIASES.get(id, id)
	if _cache.has(id):
		return _cache[id]
	var length: float = LENGTHS.get(id, 0.35)
	var samples: int = roundi(length * RATE)
	var pcm := PackedByteArray()
	pcm.resize(samples * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 2034
	var phase: float = 0.0
	var lp: float = 0.0
	for i: int in samples:
		var t: float = float(i) / RATE
		var noise: float = rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, noise, 0.14)
		var v: float = 0.0
		match id:
			&"engine_idle":
				phase = TAU * t * 43.0 + 0.12 * sin(TAU * t * 4.0)
				v = 0.55 * sin(phase) + 0.24 * sin(2 * phase) + 0.13 * sin(5 * phase)
			&"ignition", &"engine_stop":
				var speed: float = t / length if id == &"ignition" else 1.0 - t / length
				phase += TAU * (29.0 + speed * 69.0) / RATE
				v = (sin(phase) * 0.6 + sin(phase * 3) * 0.2 + noise * 0.18) * (0.6 + 0.4 * sin(t * 41))
			&"refuel":
				var drop: float = fmod(t, 0.16)
				v = 0.8 * sin(TAU * drop * (130 + drop * 1250)) * exp(-drop * 22) + noise * 0.05
			&"wrench":
				v = (0.5 * sin(TAU * 1479 * t) + 0.3 * sin(TAU * 2173 * t)) * exp(-15 * t) + 0.18 * noise * exp(-70 * t)
			&"tape", &"scrape":
				v = noise * (0.28 + 0.23 * sin(641 * t + sin(t * 48) * 7))
			&"stamp":
				v = 0.72 * sin(TAU * 117 * t) * exp(-t * 27) + noise * 0.28 * exp(-t * 52)
			&"gear_shift":
				# Release click, falling synchro whine, then the linkage seats.
				v = (0.44 * noise + 0.40 * sin(TAU * 1860 * t)) * exp(-110 * t)
				v += 0.10 * sin(TAU * (960 - 1600 * t) * t) * exp(-13 * t)
				var hit: float = t - 0.072
				if hit >= 0.0:
					v += (0.60 * sin(TAU * 145 * hit) + 0.26 * sin(TAU * 473 * hit)) * exp(-31 * hit)
					v += 0.42 * noise * exp(-95 * hit)
			&"engine_rev_limiter":
				phase += TAU * (48.0 + 92.0 * exp(-42 * t)) / RATE
				v = (0.65 * sin(phase) + 0.17 * sin(phase * 3) + 0.27 * noise) * exp(-23 * t)
			&"klaxon":
				v = (0.44 * sin(TAU * 362 * t) + 0.27 * sin(TAU * 391 * t)) * clampf((0.31 - fmod(t, 0.44)) * 30, 0, 1)
			&"footstep":
				v = (0.65 * lp + 0.35 * noise) * exp(-44.0 * t) + 0.30 * sin(TAU * 92.0 * t) * exp(-55.0 * t)
			&"footstep_metal":
				v = (0.38 * sin(TAU * 185.0 * t) + 0.22 * sin(TAU * 312.0 * t)) * exp(-34.0 * t) + 0.32 * noise * exp(-70.0 * t)
			&"door_slide":
				var rattle: float = (0.28 + 0.18 * sin(t * 78.0)) * noise * clampf(1.0 - absf(t - 0.26) / 0.28, 0.0, 1.0)
				var clunk: float = 0.0
				var dt: float = t - 0.46
				if dt >= 0.0:
					clunk = (0.68 * sin(TAU * 108.0 * dt) + 0.32 * noise) * exp(-26.0 * dt)
				v = rattle + clunk
			&"bus_horn":
				# Warm dual-tone Russian marshrutka horn (F4 + A4 slight detune)
				var env: float = clampf(t * 55.0, 0.0, 1.0) * clampf((length - t) * 28.0, 0.0, 1.0)
				var h1: float = 0.42 * sin(TAU * 342.0 * t) + 0.18 * sin(TAU * 684.0 * t)
				var h2: float = 0.34 * sin(TAU * 428.0 * t) + 0.14 * sin(TAU * 856.0 * t)
				v = (h1 + h2 + 0.08 * sin(TAU * 1026.0 * t)) * env * 0.78
			&"reverse_beep":
				var env_b: float = clampf(t * 140.0, 0.0, 1.0) * clampf((0.18 - t) * 90.0, 0.0, 1.0) if t < 0.18 else 0.0
				v = (0.58 * sin(TAU * 1340.0 * t) + 0.14 * sin(TAU * 2680.0 * t)) * env_b
			&"impact":
				v = (0.76 * sin(TAU * (82.0 - 48.0 * t) * t) + 0.35 * sin(TAU * 210.0 * t)) * exp(-14.0 * t) + 0.55 * lp * exp(-22.0 * t)
			&"radio_blip":
				var tone: float = 780.0 if t < 0.09 else 1040.0
				var env_r: float = exp(-18.0 * fmod(t, 0.11))
				v = (0.45 * sin(TAU * tone * t) + 0.12 * noise) * env_r
			&"rkn_stomp":
				v = (0.85 * sin(TAU * (52.0 - 24.0 * t) * t) + 0.30 * sin(TAU * 138.0 * t)) * exp(-7.5 * t) + 0.48 * lp * exp(-11.0 * t)
			&"rain_ambience":
				# Soft filtered rain patter with gentle hiss
				var drop_r: float = 0.38 if (rng.randf() < 0.008) else 0.0
				v = lp * 0.42 + noise * 0.14 + drop_r * rng.randf_range(0.4, 0.9)
			&"radio_lofi":
				# Warm nostalgic road-trip lo-fi chords (Am7 -> Dm7 -> G7 -> Cmaj7) + soft vinyl crackle
				var bar: int = int(t / 0.8) % 4
				var chords := [[220.0, 261.6, 329.6], [146.8, 220.0, 261.6], [196.0, 246.9, 293.7], [130.8, 196.0, 246.9]]
				var c_freqs: Array = chords[bar]
				var beat_env: float = 0.55 + 0.45 * exp(-3.2 * fmod(t, 0.8))
				var pad: float = 0.0
				for cf: float in c_freqs:
					pad += sin(TAU * cf * t) * 0.18 + sin(TAU * cf * 0.5 * t) * 0.07
				var crackle: float = rng.randf_range(-0.18, 0.18) if rng.randf() < 0.004 else 0.0
				var edge_l: float = clampf(minf(t, length - t) * 20.0, 0.0, 1.0)
				v = (pad * beat_env + lp * 0.05 + crackle) * edge_l
			&"radio_shanson":
				# Upbeat Russian highway bass + accordion-style melody in Em
				var step_idx: int = int(t / 0.4) % 8
				var bass_seq := [82.4, 123.5, 82.4, 123.5, 98.0, 146.8, 110.0, 123.5]
				var lead_seq := [329.6, 392.0, 493.9, 392.0, 329.6, 293.7, 329.6, 246.9]
				var b_env: float = exp(-5.0 * fmod(t, 0.4))
				var l_env: float = clampf(fmod(t, 0.4) * 35.0, 0.0, 1.0) * exp(-2.4 * fmod(t, 0.4))
				var bass: float = sin(TAU * bass_seq[step_idx] * t) * 0.38 * b_env
				var lead: float = (sin(TAU * lead_seq[step_idx] * t) + 0.35 * sin(TAU * lead_seq[step_idx] * 2.0 * t)) * 0.22 * l_env
				var hat: float = noise * 0.08 * exp(-42.0 * fmod(t + 0.2, 0.4))
				var edge_s: float = clampf(minf(t, length - t) * 20.0, 0.0, 1.0)
				v = (bass + lead + hat) * edge_s
			&"radio_static":
				var rkn_beep: float = 0.14 * sin(TAU * 980.0 * t) if fmod(t, 0.7) < 0.08 else 0.0
				v = lp * 0.32 + noise * 0.18 + rkn_beep
			_:
				v = (0.6 * sin(TAU * 880 * t) + 0.22 * sin(TAU * 1320 * t)) * exp(-t * 10)
		if id != &"engine_idle" and id != &"rain_ambience" and not String(id).begins_with("radio_"):
			v *= clampf(minf(t, length - t) * 240, 0, 1)
		pcm.encode_s16(i * 2, int(clampf(v, -1, 1) * 30000))
	var wave := AudioStreamWAV.new()
	wave.format = AudioStreamWAV.FORMAT_16_BITS
	wave.mix_rate = RATE
	wave.data = pcm
	if id in [&"engine_idle", &"rain_ambience", &"radio_lofi", &"radio_shanson", &"radio_static"]:
		wave.loop_end = samples
		wave.loop_mode = AudioStreamWAV.LOOP_FORWARD
	_cache[id] = wave
	return wave


static func telemetry_rpm(data: Dictionary, maximum: float) -> float:
	if not data.get("engine_running", false):
		return 0.0
	var speed: float = absf(data.get("speed_kmh", 0.0))
	return clampf(data.get("engine_rpm", lerpf(820.0, maximum, speed / 95.0)), 0.0, maximum)


# Both source recordings contain throttle sweeps and silence. Decode steady
# sections once, folding the last 75 ms into the head to avoid loop clicks.
static func _engine_loop(path: String, start: float, duration: float) -> AudioStreamWAV:
	if _loops.has(path):
		return _loops[path]
	if not ResourceLoader.exists(path):
		return null
	var source := load(path) as AudioStreamOggVorbis
	if not source or source.get_length() < start + duration + 0.075:
		return null
	var playback := source.instantiate_playback()
	var rate: int = roundi(AudioServer.get_mix_rate())
	var frames: int = roundi(duration * rate)
	var overlap: int = roundi(0.075 * rate)
	playback.start(start)
	var audio: PackedVector2Array = playback.mix_audio(1.0, frames + overlap)
	playback.stop()
	if audio.size() < frames + overlap:
		return null
	var pcm := PackedByteArray()
	pcm.resize(frames * 2)
	for i: int in frames:
		var frame: Vector2 = audio[i]
		if i < overlap:
			frame = audio[frames + i].lerp(frame, smoothstep(0.0, overlap, i))
		pcm.encode_s16(i * 2, roundi(clampf((frame.x + frame.y) * 0.5, -1.0, 1.0) * 32767.0))
	var wave := AudioStreamWAV.new()
	wave.mix_rate = rate
	wave.format = AudioStreamWAV.FORMAT_16_BITS
	wave.data = pcm
	wave.loop_end = frames
	wave.loop_mode = AudioStreamWAV.LOOP_FORWARD
	_loops[path] = wave
	return wave


func _ready() -> void:
	add_to_group("audio_manager")
	_rng.randomize()
	var events: Node = get_node("/root/EventBus")
	events.sfx_requested.connect(_play)
	events.vehicle_telemetry_updated.connect(_engine)
	events.rkn_state_changed.connect(_scan)

	_idle = AudioStreamPlayer.new()
	_idle.stream = _engine_loop(REAL_IDLE_PATH, 12.5, 3.89808)
	if not _idle.stream:
		_idle.stream = synthesize(&"engine_idle")
		_idle_db = -20.0
	_idle.volume_db = -80.0
	add_child(_idle)

	_rev = AudioStreamPlayer.new()
	_rev.stream = _engine_loop(REAL_REV_PATH, 1.99, 0.46908)
	if not _rev.stream:
		_rev.stream = synthesize(&"engine_idle")
		_rev_db = -23.0
	_rev.volume_db = -80.0
	add_child(_rev)

	_starter = AudioStreamPlayer.new()
	if ResourceLoader.exists(REAL_START_PATH):
		_starter.stream = load(REAL_START_PATH) as AudioStream
	if not _starter.stream:
		_starter.stream = synthesize(&"ignition")
	add_child(_starter)

	_rain = AudioStreamPlayer.new()
	_rain.stream = synthesize(&"rain_ambience")
	_rain.volume_db = -80.0
	add_child(_rain)

	_radio_player = AudioStreamPlayer.new()
	_radio_player.volume_db = -17.0
	add_child(_radio_player)

	for index: int in 8:
		var voice := AudioStreamPlayer.new()
		add_child(voice)
		_voices.append(voice)


func _process(delta: float) -> void:
	_update_rain(delta)
	_update_radio()
	if _starter.playing:
		# Fade out the recorded idle after the crank, before it competes with live RPM.
		_crank_time += delta
		_starter.volume_db = -9.5 + linear_to_db(maxf(0.0001, 1.0 - smoothstep(0.52, 1.15, _crank_time)))
		if _crank_time >= 1.15:
			_starter.stop()
	if not _engine_active and not _idle.playing:
		return
	if _engine_active:
		_envelope = minf(1.0, _envelope + delta / 0.45)
	else:
		_envelope = maxf(0.0, _envelope - delta / 0.35)
		if _envelope <= 0.0:
			_idle.stop()
			_rev.stop()
			return

	var response: float = 14.0 if _target_rpm > _smooth_rpm and not _shifting else 6.5
	_smooth_rpm = lerpf(_smooth_rpm, _target_rpm, 1.0 - exp(-response * delta))
	var rpm_norm: float = clampf((_smooth_rpm - 750.0) / (_max_rpm - 750.0), 0.0, 1.0)
	var crossfade: float = smoothstep(1050.0, 2950.0, _smooth_rpm)
	var flutter: float = _governor(delta)
	var pitch: float = (1.0 if _engine_active else lerpf(0.50, 1.0, _envelope)) * (1.0 - 0.045 * flutter)
	var gain: float = linear_to_db(maxf(0.0001, smoothstep(0.0, 1.0, _envelope))) - 7.0 * flutter
	_phase = fmod(_phase + delta * TAU, TAU * 10.0)
	var wobble: float = (0.010 * sin(_phase * 2.3) + 0.005 * sin(_phase * 5.7)) * (1.0 - crossfade)
	_idle.pitch_scale = lerpf(0.86, 1.42, clampf((_smooth_rpm - 750.0) / 2050.0, 0.0, 1.0)) * (1.0 + wobble) * pitch
	_idle.volume_db = _idle_db + gain + linear_to_db(maxf(0.01, cos(crossfade * PI * 0.5)))
	_rev.pitch_scale = lerpf(0.60, 1.82, clampf((_smooth_rpm - 900.0) / 3900.0, 0.0, 1.0)) * pitch
	var load_db: float = -5.0 if _shifting else 4.5 * _load
	if _gear == 0:
		load_db -= 2.0
	_rev.volume_db = _rev_db + gain + load_db + 3.0 * rpm_norm + linear_to_db(maxf(0.01, sin(crossfade * PI * 0.5)))


func _governor(delta: float) -> float:
	if not _engine_active or _shifting or _smooth_rpm < _max_rpm * 0.96 or _load <= 0.5:
		_limiter_time = 0.0
		return 0.0
	_limiter_time -= delta
	if _limiter_time <= 0.0:
		_limiter_time = 0.16
		_play(&"engine_rev_limiter", Vector3.ZERO)
	return smoothstep(0.08, 0.16, _limiter_time)


func _scan(state: int, _progress: float, _warning: String) -> void:
	if state == Contracts.RknState.SCAN and not _scanning:
		_play(&"klaxon", Vector3.ZERO)
	_scanning = state == Contracts.RknState.SCAN


func _engine(data: Dictionary) -> void:
	var running: bool = data.get("engine_running", false)
	_max_rpm = maxf(820.0, data.get("max_rpm", 4800.0))
	_load = clampf(data.get("throttle_load", 0.0), 0.0, 1.0)
	_gear = data.get("gear", 1)
	_shifting = data.get("shifting", false)
	# Clients also hear ignition transitions when only snapshots arrive.
	if running != _engine_active:
		if _received_telemetry:
			_play(&"ignition" if running else &"engine_stop", Vector3.ZERO)
		else:
			_set_running(running)
	if running:
		_target_rpm = telemetry_rpm(data, _max_rpm)
	_received_telemetry = true


func _set_running(running: bool) -> void:
	_engine_active = running
	if not running:
		_target_rpm = _smooth_rpm
		_starter.stop()
		_limiter_time = 0.0
		return
	_target_rpm = 820.0
	if not _idle.playing:
		_smooth_rpm = 820.0
		_idle.volume_db = -80.0
		_rev.volume_db = -80.0
		_idle.play()
		_rev.play()


func play_startup_easter_egg() -> void:
	if startup_easter_egg:
		_one_shot(startup_easter_egg, Vector3.ZERO)


func cycle_radio() -> int:
	radio_channel = (radio_channel + 1) % RADIO_LABELS.size()
	_play(&"radio_blip", Vector3.ZERO)
	_update_radio()
	return radio_channel


func get_radio_label() -> String:
	if radio_channel > 0 and _is_radio_jammed():
		return "ПОМЕХИ РКН"
	return RADIO_LABELS[clampi(radio_channel, 0, RADIO_LABELS.size() - 1)]


func _is_radio_jammed() -> bool:
	return _scanning or GameManager.has_effect(Contracts.EFFECT_ELECTRONICS_BLOCK)


func _update_radio() -> void:
	if _radio_player == null:
		return
	if radio_channel == 0:
		if _radio_player.playing:
			_radio_player.stop()
		return
	var target_id: StringName = &"radio_static"
	if not _is_radio_jammed():
		if radio_channel == 1:
			target_id = &"radio_lofi"
		elif radio_channel == 2:
			target_id = &"radio_shanson"
	var desired: AudioStreamWAV = synthesize(target_id)
	if _radio_player.stream != desired:
		_radio_player.stream = desired
		_radio_player.volume_db = -19.0 if target_id == &"radio_static" else -16.5
		_radio_player.play()
	elif not _radio_player.playing:
		_radio_player.play()


func _update_rain(delta: float) -> void:
	if _rain == null:
		return
	var target: float = 0.0
	var weather: Node = get_tree().get_first_node_in_group("weather_system")
	if is_instance_valid(weather):
		var level_var: Variant = weather.get("rain_audio_level")
		if level_var is float or level_var is int:
			target = clampf(float(level_var), 0.0, 1.0)
	_rain_level = lerpf(_rain_level, target, 1.0 - exp(-2.5 * delta))
	if _rain_level > 0.02:
		if not _rain.playing:
			_rain.play()
		_rain.volume_db = linear_to_db(maxf(0.0001, _rain_level * 0.24))
	elif _rain.playing:
		_rain.stop()


func _play(id: StringName, pos: Vector3) -> void:
	id = ALIASES.get(id, id)
	if id == &"engine_idle":
		_set_running(true)
		return
	if id == &"engine_stop":
		_set_running(false)
	elif id == &"ignition":
		_set_running(true)
	var now: int = Time.get_ticks_msec()
	if now < _cooldown.get(id, 0):
		return
	var cd: int = 100
	match id:
		&"scrape": cd = 350
		&"footstep", &"footstep_metal": cd = 220
		&"reverse_beep": cd = 520
		&"bus_horn": cd = 380
		&"rkn_stomp": cd = 450
		&"radio_blip": cd = 900
	_cooldown[id] = now + cd
	if id == &"ignition":
		_crank_time = 0.0
		_starter.volume_db = -9.5
		_starter.play()
		play_startup_easter_egg()
		return
	var jitter: float = 0.0
	if id == &"footstep" or id == &"footstep_metal":
		jitter = 0.09
	elif id == &"impact" or id == &"rkn_stomp":
		jitter = 0.06
	_one_shot(synthesize(id), pos, jitter)


func _one_shot(stream: AudioStream, pos: Vector3, pitch_jitter: float = 0.0) -> void:
	var voice: AudioStreamPlayer = _voices.pop_front()
	_voices.append(voice)
	var camera: Camera3D = get_viewport().get_camera_3d()
	var distance: float = pos.distance_to(camera.global_position) if camera and pos != Vector3.ZERO else 0.0
	voice.volume_db = -9.5 - clampf(distance - 4.0, 0.0, 55.0)
	voice.pitch_scale = 1.0 + _rng.randf_range(-pitch_jitter, pitch_jitter) if pitch_jitter > 0.0 else 1.0
	voice.stream = stream
	voice.play()
