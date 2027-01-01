extends RefCounted
## Aggregate playtest counters on this device only. No account or event log.
var file := ConfigFile.new()
var path: String

func _init(location := "user://shift_stats.cfg") -> void:
    path = location
    file.load(path)

func record(level: int, event: String, seconds := 0.0) -> void:
    var section := "shift_%02d" % level
    file.set_value(section,event,int(file.get_value(section,event,0)) + 1)
    if seconds > 0:
        file.set_value(section,"seconds",float(file.get_value(section,"seconds",0.0)) + seconds)
    file.save(path)

func played(level: int) -> bool:
    return file.has_section_key("shift_%02d" % level,"starts")
