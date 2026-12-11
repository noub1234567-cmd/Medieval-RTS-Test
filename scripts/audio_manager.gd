extends RefCounted
class_name AudioMgr

# A2 (phase 13): the game's entire audio layer. Every sound is generated
# procedurally at startup as a 16-bit mono AudioStreamWAV - no asset files, so
# fresh CI checkouts and replays never depend on an import pass. Playback uses
# a small round-robin pool; in headless mode Godot's dummy audio driver simply
# no-ops, which keeps soak/matrix untouched.
#
# D1 note: this is a self-contained system (the first tranche of the game.gd
# decomposition plan) - the game only calls AudioMgr.play(...).

const MIX_RATE := 22050
const POOL_SIZE := 8
# A2: per-sound minimum interval in sim seconds. Dozens of units hit in the
# same frame during big battles; without throttling the pool would thrash and
# the mix would turn into noise. Throttle is deterministic (sim_time driven).
const MIN_INTERVALS := {"sword": 0.14, "arrow": 0.09, "impact": 0.12, "click": 0.04, "error": 0.2, "build_place": 0.2, "recruit": 0.15, "rally": 1.0}

var players: Array = []
var sounds: Dictionary = {}
var pool_index := 0
var master_volume := 1.0
var sim_time := 0.0
var last_played: Dictionary = {}

func setup(game: Node) -> void:
        for i in range(POOL_SIZE):
                var player := AudioStreamPlayer.new()
                player.name = "AudioPool_%d" % i
                game.add_child(player)
                players.append(player)
        sounds["click"] = _blip(880.0, 0.05, 0.5, 0)
        sounds["error"] = _blip(160.0, 0.12, 0.6, 0)
        sounds["sword"] = _noise_burst(0.09, 0.9, 2600.0)
        sounds["arrow"] = _sweep_noise(0.14, 0.7, 900.0, 3200.0)
        sounds["impact"] = _thud(0.10, 0.9)
        sounds["build_place"] = _thud(0.16, 0.7)
        sounds["build_done"] = _chime([523.25, 659.25], 0.10, 0.6)
        sounds["upgrade"] = _chime([440.0, 554.37, 659.25], 0.09, 0.7)
        sounds["recruit"] = _chime([660.0, 880.0], 0.07, 0.5)
        sounds["alert"] = _chime([740.0, 740.0], 0.11, 0.8)
        sounds["rally"] = _horn(0.35, 0.8)
        sounds["victory"] = _chime([523.25, 659.25, 783.99, 1046.5], 0.16, 0.9)
        sounds["defeat"] = _chime([392.0, 329.63, 261.63], 0.22, 0.9)

func set_master_volume(volume: float) -> void:
        master_volume = clampf(volume, 0.0, 1.0)

func play(sound_name: String, gain_db: float = 0.0) -> void:
        if master_volume <= 0.0:
                return
        var interval := float(MIN_INTERVALS.get(sound_name, 0.0))
        if interval > 0.0 and sim_time < float(last_played.get(sound_name, -1.0)) + interval:
                return
        var stream: Variant = sounds.get(sound_name, null)
        if stream == null or players.is_empty():
                return
        last_played[sound_name] = sim_time
        var player: AudioStreamPlayer = players[pool_index]
        pool_index = (pool_index + 1) % players.size()
        if player.playing:
                player.stop()
        player.stream = stream
        player.volume_db = gain_db + linear_to_db(maxf(master_volume, 0.001))
        player.play()

# --- generators: everything returns an AudioStreamWAV ---

func _stream(samples: PackedFloat32Array) -> AudioStreamWAV:
        var data := PackedByteArray()
        data.resize(samples.size() * 2)
        for i in range(samples.size()):
                var value := int(clampf(samples[i], -1.0, 1.0) * 32767.0)
                data.encode_s16(i * 2, value)
        var wav := AudioStreamWAV.new()
        wav.format = AudioStreamWAV.FORMAT_16_BITS
        wav.mix_rate = MIX_RATE
        wav.stereo = false
        wav.data = data
        return wav

func _samples(duration: float) -> PackedFloat32Array:
        var samples := PackedFloat32Array()
        samples.resize(int(duration * MIX_RATE))
        return samples

func _blip(freq: float, duration: float, decay: float, noise_mix: float) -> AudioStreamWAV:
        var samples := _samples(duration)
        var rng := RandomNumberGenerator.new()
        rng.seed = int(freq * 1000.0)
        for i in range(samples.size()):
                var t := float(i) / MIX_RATE
                var envelope := exp(-t * decay * 30.0) * (1.0 - float(i) / samples.size())
                var value := sin(TAU * freq * t)
                if noise_mix > 0.0:
                        value = lerp(value, rng.randf_range(-1.0, 1.0), noise_mix)
                samples[i] = value * envelope * 0.7
        return _stream(samples)

func _noise_burst(duration: float, decay: float, ring_freq: float) -> AudioStreamWAV:
        var samples := _samples(duration)
        var rng := RandomNumberGenerator.new()
        rng.seed = 424242
        for i in range(samples.size()):
                var t := float(i) / MIX_RATE
                var envelope := exp(-t * decay * 28.0)
                var ring := 0.35 * sin(TAU * ring_freq * t) * exp(-t * 40.0)
                samples[i] = (rng.randf_range(-1.0, 1.0) * 0.8 + ring) * envelope * 0.7
        return _stream(samples)

func _sweep_noise(duration: float, decay: float, f0: float, f1: float) -> AudioStreamWAV:
        var samples := _samples(duration)
        var rng := RandomNumberGenerator.new()
        rng.seed = 777
        var phase := 0.0
        for i in range(samples.size()):
                var t := float(i) / MIX_RATE
                var progress := float(i) / samples.size()
                var envelope := exp(-t * decay * 16.0) * (0.35 + 0.65 * sin(progress * PI))
                phase += TAU * lerpf(f0, f1, progress) / MIX_RATE
                samples[i] = (sin(phase) * 0.4 + rng.randf_range(-1.0, 1.0) * 0.6) * envelope * 0.7
        return _stream(samples)

func _thud(duration: float, decay: float) -> AudioStreamWAV:
        var samples := _samples(duration)
        for i in range(samples.size()):
                var t := float(i) / MIX_RATE
                var envelope := exp(-t * decay * 26.0)
                samples[i] = (sin(TAU * 90.0 * t) * 0.7 + sin(TAU * 55.0 * t) * 0.4) * envelope * 0.8
        return _stream(samples)

func _chime(freqs: Array, note_duration: float, decay: float) -> AudioStreamWAV:
        var total := int(note_duration * MIX_RATE) * freqs.size()
        var samples := PackedFloat32Array()
        samples.resize(total)
        for f in range(freqs.size()):
                var offset := int(note_duration * MIX_RATE) * f
                var length := mini(int(note_duration * MIX_RATE), total - offset)
                for i in range(length):
                        var t := float(i) / MIX_RATE
                        var envelope := exp(-t * decay * 10.0) * (1.0 - float(i) / length)
                        samples[offset + i] += sin(TAU * float(freqs[f]) * t) * envelope * 0.55
        return _stream(samples)

func _horn(duration: float, decay: float) -> AudioStreamWAV:
        var samples := _samples(duration)
        for i in range(samples.size()):
                var t := float(i) / MIX_RATE
                var envelope := (1.0 - exp(-t * 60.0)) * exp(-maxf(0.0, t - duration * 0.7) * 10.0)
                var value := 0.0
                for harmonic in [1.0, 2.0, 3.0]:
                        value += sin(TAU * 174.6 * harmonic * t) / harmonic
                samples[i] = value * envelope * 0.4
        return _stream(samples)
