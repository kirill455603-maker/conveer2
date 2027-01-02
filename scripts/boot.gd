extends "res://scripts/city.gd"
## The city stays visible until the playable scene is ready. The route
## animation can be skipped without triggering the Start button underneath.
const MAIN := "res://scenes/main.tscn"
const TRIP := 1.65
var age := 0.0
var ready_scene: PackedScene
var failed := false

func _ready() -> void:
    failed = ResourceLoader.load_threaded_request(MAIN) != OK

func _input(event: InputEvent) -> void:
    if (event is InputEventMouseButton or event is InputEventScreenTouch or event is InputEventKey) and event.is_pressed():
        get_viewport().set_input_as_handled()
        if failed:
            get_tree().reload_current_scene()
        else:
            age = TRIP

func _process(delta: float) -> void:
    age += delta
    if not ready_scene and not failed:
        match ResourceLoader.load_threaded_get_status(MAIN):
            ResourceLoader.THREAD_LOAD_LOADED:
                ready_scene = ResourceLoader.load_threaded_get(MAIN)
            ResourceLoader.THREAD_LOAD_FAILED, ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
                failed = true
    if ready_scene and age >= TRIP:
        set_process(false)
        get_tree().change_scene_to_packed(ready_scene)
        return
    queue_redraw()

func _draw() -> void:
    var origin := ((size-Vector2(720,1280))*0.5).round()
    draw_set_transform(origin)
    masthead()
    var t := clampf(age/TRIP,0,1)
    panorama(age-TRIP,550-660*pow(1-t,2),origin)
    var text := "Готовим маршруты" if not failed else "Ошибка загрузки. Нажми для повтора"
    label(text,Vector2(360,958),36,INK,800,625)
    var u := minf(t,1.0 if ready_scene else 0.84)
    stroke([Vector2(120,1065),Vector2(600,1065)],FAINT,12)
    if u>0:
        stroke([Vector2(120,1065),Vector2(120+480*u,1065)],VERMILION,12)
    for i in range(5):
        var p := Vector2(120+i*120,1065)
        disk(p,20,INK if i<=u*4 else FAINT)
        disk(p,13,PAPER)
        if i<=u*4:
            disk(p,8,VERMILION)
    disk(Vector2(120+480*u,1065),32,INK)
    icon("train",Vector2(120+480*u,1065),PAPER)
