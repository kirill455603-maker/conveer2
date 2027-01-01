extends AudioStreamPlayer
## Short, locally generated UI clicks, bell and warning buzzer.
const SETTINGS := "user://dispatch.cfg"
const RATE := 22050
var enabled := true
var sounds := {}

func _ready() -> void:
    var settings := ConfigFile.new()
    if settings.load(SETTINGS) == OK:
        enabled = settings.get_value("audio", "enabled", true) == true
    sounds.click = _sound(740, 0.045)
    sounds.switch = _sound(430, 0.085)
    sounds.bell = _sound(990, 0.4)
    sounds.buzz = _sound(105, 0.3)

func toggle() -> void:
    enabled = not enabled
    var settings := ConfigFile.new()
    settings.set_value("audio", "enabled", enabled)
    settings.save(SETTINGS)
    if enabled:
        cue("click")
    else:
        stop()

func cue(kind: String) -> void:
    if enabled:
        stream = sounds[kind]
        play()

func _sound(frequency: float, duration: float) -> AudioStreamWAV:
    var wav := AudioStreamWAV.new()
    wav.mix_rate = RATE
    wav.format = AudioStreamWAV.FORMAT_16_BITS
    var samples := PackedByteArray()
    samples.resize(2 * int(duration * RATE))
    for i in range(int(duration * RATE)):
        var t := float(i) / RATE
        var phase := TAU * frequency * t
        var envelope := minf(1, t*500) * pow(1-t/duration, 3)
        var sample := sin(phase) + 0.32 * sin(phase * 2.71)
        samples.encode_s16(i*2, int(sample * envelope * 7000))
    wav.data = samples
    return wav
