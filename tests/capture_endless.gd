extends SceneTree
## Actual continuous gameplay capture, not a reconstruction.
## Only the demo RNG is seeded; gameplay runs with normal simulated time.
## The exported footage is sped up in FFmpeg to fit the complete network reveal.
const SCENE = preload("res://scenes/main.tscn")
const FPS := 15
const EXPECTED_COUNTS := [[2,1,1],[3,1,2],[4,1,3],[4,2,3],[4,3,3],
    [5,3,4],[6,3,5],[7,3,6],[8,3,7]]
const REVEAL_SPAWNED := [0,8,16,24,40,56,72,88,104]
const MIN_DELIVERIES := 120
const CAPTIONS := [
    "Ускоренная запись · 2 станции, один путь",
    "Ускоренная запись · Открылась третья станция",
    "Ускоренная запись · Все четыре станции",
    "Ускоренная запись · Новый боковой путь",
    "Ускоренная запись · Три входа",
    "Ускоренная запись · Пятая станция",
    "Ускоренная запись · Шестая станция",
    "Ускоренная запись · Седьмая станция",
    "Ускоренная запись · Восемь станций"
]
var ui
var captions: Label
var arrivals := {}
var seen_entries := {}
var used_switches := {}
var camera_settled := {}
var observed_stages: Array[int] = []

func _initialize() -> void:
    _capture.call_deferred()

func _capture() -> void:
    # Ensure menu's real random-run action generates a reproducible movie.
    seed(123)
    root.content_scale_size = Vector2i(720,1280)
    root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
    root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
    ui = SCENE.instantiate()
    root.add_child(ui)
    # CI creates a fresh profile: this is a genuine novice-mode run, so no
    # express/cargo/transfer/mail mechanics are silently granted for recording.
    if int(ui.progress_data.completed) != 0:
        _fail("Recording requires a fresh campaign profile without unlocked mechanics")
        return
    if DisplayServer.get_name().to_lower() == "headless":
        print("CAPTURE_HEADLESS: no rendered pixels; normal menu actions replace mouse input")
    _make_caption()
    _caption("Без конца · От двух до восьми станций")
    await _wait(2.5)
    if not await _click("challenges","challenges"):
        return
    await _wait(2.5)
    if not await _click("endless","playing"):
        return
    var game = ui.game
    if ui.play_mode != "endless" or not game.is_endless():
        _fail("Endless menu must start a continuous run")
        return
    if int(game.config.get("campaign_completed",-1)) != 0:
        _fail("Endless play must inherit the novice campaign eligibility")
        return
    print("CAPTURE_SEED: ", ui.challenge_seed, " campaign_completed=0")
    game.arrival.connect(_arrival)
    var attempt: int = ui.attempt_id
    var previous_stage := 0
    var stage_started := 0.0
    var previous_camera: float = ui.board.scale.x
    var previous_elapsed := -1.0
    var previous_delivered := 0
    var completed := false
    for frame in range(FPS*460):
        if ui.mode != "playing" or ui.play_mode != "endless" or ui.attempt_id != attempt or game.finished or game.won:
            _fail("One uninterrupted endless attempt required (screen=%s, delivered=%d, reason=%s)" % [ui.mode,game.delivered,game.failure_reason])
            return
        if game.elapsed < previous_elapsed or game.delivered < previous_delivered or game.mistakes > 0:
            _fail("Unexpected reset or missed delivery at t=%.2f, delivered=%d, mistakes=%d" % [game.elapsed,game.delivered,game.mistakes])
            return
        previous_elapsed = game.elapsed
        previous_delivered = game.delivered
        var stage: int = game.network_stage()
        if stage < 1 or stage > EXPECTED_COUNTS.size():
            _fail("Unknown network stage %d" % stage)
            return
        var counts := [game.active_station_ids().size(),game.active_entry_ids().size(),game.active_switch_ids().size()]
        if not game.endless_mechanics().is_empty():
            _fail("Novice capture introduced gated campaign mechanics")
            return
        if counts != EXPECTED_COUNTS[stage-1] or game.preview_count() <= 0:
            _fail("Network/preview mismatch at stage %d: %s" % [stage,str(counts)])
            return
        var camera: float = ui.board.scale.x
        if absf(camera-previous_camera) > 0.012:
            _fail("Camera jumps instead of zooming smoothly: %.4f -> %.4f" % [previous_camera,camera])
            return
        previous_camera = camera
        if stage != previous_stage:
            if stage != previous_stage+1 or game.spawned_count() != REVEAL_SPAWNED[stage-1]:
                _fail("Network expansion out of order: stage %d, spawned %d" % [stage,game.spawned_count()])
                return
            observed_stages.append(stage)
            previous_stage = stage
            stage_started = game.elapsed
            _caption(CAPTIONS[stage-1])
            print("CAPTURE_REVEAL stage=%d t=%.2f delivered=%d spawned=%d stations=%s entries=%s switches=%s camera=%.4f" % [
                stage,game.elapsed,game.delivered,game.spawned_count(),str(game.active_station_ids()),
                str(game.active_entry_ids()),str(game.active_switch_ids()),camera
            ])
        var target_camera := 1.0 - 0.015 * (stage-1)
        if not camera_settled.has(stage) and game.elapsed-stage_started >= 1.8:
            if absf(camera-target_camera) > 0.004:
                _fail("Camera did not reach stage %d scale %.3f (actual %.4f)" % [stage,target_camera,camera])
                return
            camera_settled[stage] = camera
            print("CAPTURE_CAMERA stage=%d t=%.2f scale=%.4f target=%.4f video_t=%.3f" % [
                stage,game.elapsed,camera,target_camera,float(Engine.get_process_frames())/FPS
            ])
        for train in game.trains:
            if train.from in game.active_entry_ids():
                seen_entries[train.from] = true
        if not _route_once():
            return
        if stage == EXPECTED_COUNTS.size() and game.delivered >= MIN_DELIVERIES \
                and seen_entries.size() == 3 and arrivals.size() == 8 and used_switches.size() == 7 \
                and camera_settled.size() == EXPECTED_COUNTS.size() and game.elapsed-stage_started >= 8.0:
            completed = true
            break
        await process_frame
    if not completed:
        _fail("Timed out before all nine reveals, actual deliveries and seven switch actions")
        return
    print("CAPTURE_PROOF t=%.2f delivered=%d score=%d attempt=%d stations_used=%s entries_used=%s switches_used=%s stage=%d camera=%.4f campaign_completed=0" % [
        game.elapsed,game.delivered,game.score,attempt,str(arrivals.keys()),str(seen_entries.keys()),
        str(used_switches.keys()),game.network_stage(),ui.board.scale.x
    ])
    _caption("Одна смена · %d доставок · Без пауз и победы" % game.delivered)
    # Keep input running for a final view instead of pausing the game.
    for frame in range(FPS*4):
        if ui.mode != "playing" or ui.attempt_id != attempt or game.finished or game.won or game.mistakes > 0:
            _fail("Unexpected interruption during final network view")
            return
        if not _route_once():
            return
        await process_frame
    print("CAPTURE_OK: stages=%s camera=%s delivered=%d score=%d elapsed=%.2f no_wins=true" % [
        str(observed_stages),str(camera_settled),game.delivered,game.score,game.elapsed
    ])
    quit()

func _arrival(station: String, points: int) -> void:
    if points > 0:
        arrivals[station] = true

func _make_caption() -> void:
    var layer := CanvasLayer.new()
    layer.layer = 5
    root.add_child(layer)
    captions = Label.new()
    captions.position = Vector2(18,1235)
    captions.size = Vector2(684,39)
    captions.mouse_filter = Control.MOUSE_FILTER_IGNORE
    captions.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    captions.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    captions.add_theme_font_override("font",preload("res://fonts/Manrope.ttf"))
    captions.add_theme_font_size_override("font_size",22)
    captions.add_theme_color_override("font_color",Color.WHITE)
    var panel := StyleBoxFlat.new()
    panel.bg_color = Color("#202833")
    panel.set_corner_radius_all(13)
    captions.add_theme_stylebox_override("normal",panel)
    layer.add_child(captions)

func _caption(value: String) -> void:
    captions.text = value

func _wait(seconds: float) -> void:
    for frame in range(ceili(seconds*FPS)):
        await process_frame

func _click(action: String, expected: String) -> bool:
    await _wait(0.25)
    if not ui.buttons.has(action):
        _fail("Missing button %s on %s" % [action,ui.mode])
        return false
    if DisplayServer.get_name().to_lower() == "headless":
        ui._act(action)
        await process_frame
        if ui.mode != expected:
            _fail("Expected headless screen %s, got %s" % [expected,ui.mode])
            return false
        return true
    var bounds: Rect2 = ui.buttons[action]
    var position: Vector2 = ui.origin + bounds.get_center()
    for pressed in [true,false]:
        var event := InputEventMouseButton.new()
        event.button_index = MOUSE_BUTTON_LEFT
        event.position = position
        event.global_position = position
        event.pressed = pressed
        root.push_input(event,true)
    for frame in range(FPS*2):
        if ui.mode == expected:
            return true
        await process_frame
    _fail("Expected screen %s, got %s" % [expected,ui.mode])
    return false

func _key(code: Key) -> void:
    for pressed in [true,false]:
        var event := InputEventKey.new()
        event.keycode = code
        event.physical_keycode = code
        event.pressed = pressed
        root.push_input(event,true)

func _route_once() -> bool:
    # Act on each train's visible destination signs; do not read hidden target,
    # modify schedules, grant lives, advance the clock or teleport the trains.
    var game = ui.game
    var reserved := {}
    for train: Dictionary in game.trains:
        var fork: String = train.to
        if fork not in game.active_switch_ids() or reserved.has(fork):
            continue
        reserved[fork] = true
        var visible: Array = game.destinations(train)
        if visible.is_empty():
            continue
        var child: String = game.child_for_target(fork,visible[0])
        var desired: int = game.routes[fork].find(child)
        if desired >= 0 and game.switches[fork] != desired:
            var i: int = game.switch_ids().find(fork)
            if i < 0 or i > 6:
                _fail("Invalid real switch key for " + fork)
                return false
            _key(KEY_1 + i)
            if game.switches[fork] != desired:
                _fail("Keyboard action did not change " + fork)
                return false
            used_switches[fork] = true
    if game.pending_mail() >= 0:
        _key(KEY_F)
    return true

func _fail(reason: String) -> void:
    push_error("CAPTURE_FAIL: " + reason)
    quit(1)
