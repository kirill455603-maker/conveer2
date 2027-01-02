extends SceneTree
# Current main runtime, test-only visual recording. Fixture unlocks only selected shift.
# MovieMaker records actual gameplay including real countdown warning and exchange. No drawn overlay.
const MAIN = preload("res://scenes/main.tscn")
const Levels = preload("res://scripts/levels.gd")
const WIDTH := 720
const HEIGHT := 1280
const FPS := 15
var level := 19
var ui
var game
var headless := false
var failed := false
var memory := {}
var initial_positions := {}
var initial_order: Array = []
var swap_video_t := -1.0
var swap_game_t := -1.0
var post_video_t := -1.0
var post_station := ""
const OUT := "res://build/main40-swap-warning"
var warning_start_t := -1.0
var snapshots: Array[String] = []
var signal_shot := false
var counts: Array[int] = []

# No fake representations: read the actual viewport after the real draw pass.
func _snapshot(suffix: String) -> bool:
    if suffix in snapshots:
        return true
    if not headless:
        await RenderingServer.frame_post_draw
        var image: Image = root.get_texture().get_image()
        if image == null or image.is_empty() or image.get_size() != Vector2i(WIDTH,HEIGHT):
            return _fail("Invalid real viewport screenshot: " + suffix)
        if image.save_png(OUT + "/shift-%d-%s.png" % [level,suffix]) != OK:
            return _fail("Cannot save screenshot: " + suffix)
    snapshots.append(suffix)
    print("MAIN40_WARNING_SHOT level=%d name=%s video_t=%.3f elapsed=%.3f processed=%d remaining=%d signal=%s oncoming=%d" % [level,suffix,_video_time(),game.elapsed,game.processed,game.swap_warning_remaining(),game.signal_entry(),game.oncoming.size()])
    return true

func _warning_state(remaining: int) -> bool:
    var pairs: Array = game.swap_warning_pairs()
    if remaining < 0:
        if not pairs.is_empty() or not ui._swap_warning_text().is_empty():
            return _fail("Hidden warning still has pairs/text")
        for station in initial_order:
            if not ui.board.swap_warning_marker(station).is_empty():
                return _fail("Hidden station marker on " + str(station))
        return true
    if game.swapped or game.finished or game.processed != Levels.SWAP_AFTER - remaining or pairs.size() != 2 or ui._swap_warning_text().is_empty():
        return _fail("Unexpected warning state: remaining=%d pairs=%s text=%s" % [remaining,pairs,ui._swap_warning_text()])
    var expected_text := "Обмен станций: ждём свободные пути" if remaining == 0 else "До обмена станций: %d %s" % [remaining,"рейс" if remaining == 1 else "рейса"]
    if ui._swap_warning_text() != expected_text:
        return _fail("Warning text is not actual remaining processed trains")
    var actual: Array = []
    for pair in pairs:
        if not pair is Array or pair.size() != 2:
            return _fail("Invalid reversal pair")
        var normalized: Array = pair.duplicate()
        normalized.sort()
        actual.append(normalized)
    var first: Array = [initial_order[0],initial_order[3]]
    first.sort()
    var second: Array = [initial_order[1],initial_order[2]]
    second.sort()
    if not first in actual or not second in actual:
        return _fail("Pairs do not describe actual reversal")
    for station in initial_order:
        if ui.board.swap_warning_marker(station).is_empty():
            return _fail("Missing live warning marker: " + str(station))
    return true

func _initialize() -> void:
    _capture.call_deferred()

func _fail(reason: String) -> bool:
    failed = true
    push_error("MAIN40_SWAP_VIDEO_FAIL: " + reason)
    quit(1)
    return false

func _wait(seconds: float) -> void:
    for _i in range(ceili(seconds*FPS)):
        await process_frame

func _station_order() -> Array:
    var ids: Array = game.station_ids()
    ids.sort_custom(func(a,b): return game.positions[a].x < game.positions[b].x)
    return ids

func _video_time() -> float:
    return float(Engine.get_process_frames())/FPS

func _on_swap() -> void:
    if swap_video_t >= 0.0:
        _fail("Unexpected second map change")
        return
    var reversed := initial_order.duplicate()
    reversed.reverse()
    if not game.swapped or game.processed != Levels.SWAP_AFTER or not game.trains.is_empty() or _station_order() != reversed:
        _fail("Invalid actual station exchange")
        return
    swap_video_t = _video_time()
    swap_game_t = game.elapsed
    print("MAIN40_SWAP_EVENT level=%d video_t=%.3f elapsed=%.3f delivered=%d order_before=%s order_after=%s active_trains=%d" % [level,swap_video_t,swap_game_t,game.delivered,initial_order,_station_order(),game.trains.size()])

func _on_arrival(station: String, points: int) -> void:
    if swap_video_t < 0.0 or post_video_t >= 0.0:
        return
    if points <= 0 or not initial_positions.has(station) or game.positions[station] == initial_positions[station]:
        _fail("First delivery after swap did not reach a relocated destination")
        return
    post_video_t = _video_time()
    post_station = station
    print("MAIN40_SWAP_POST level=%d video_t=%.3f elapsed=%.3f delivered=%d station=%s old=%s new=%s points=%d mistakes=%d" % [level,post_video_t,game.elapsed,game.delivered,station,initial_positions[station],game.positions[station],points,game.mistakes])

func _click(action: String, expected: String) -> bool:
    await process_frame
    if not action in ui.buttons:
        return _fail("Missing rendered control " + action + " on " + ui.mode)
    if headless:
        ui._act(action)
    else:
        var p: Vector2 = ui.origin + ui.buttons[action].get_center()
        for pressed in [true,false]:
            var event := InputEventMouseButton.new()
            event.button_index = MOUSE_BUTTON_LEFT
            event.position = p
            event.global_position = p
            event.pressed = pressed
            root.push_input(event,true)
    for _i in range(FPS*3):
        if ui.mode == expected:
            return true
        await process_frame
    return _fail("Expected " + expected + " after " + action + " got " + ui.mode)

func _key(code: Key) -> void:
    for pressed in [true,false]:
        var event := InputEventKey.new()
        event.keycode = code
        event.physical_keycode = code
        event.pressed = pressed
        root.push_input(event,true)

func _control(action: String) -> bool:
    if headless:
        ui._act(action)
    elif action == "signal":
        _key(KEY_S)
    elif action.begins_with("stamp_"):
        _key(KEY_F)
    else:
        var index: int = game.switch_ids().find(action)
        if index < 0:
            return _fail("Invalid switch: " + action)
        _key(KEY_1 + index)
    return true

func _route() -> bool:
    if ui.mode != "playing" or game.finished:
        return true
    if ui.selected_level == 1 and ui.play_mode == "campaign" and not ui.tutorial_done:
        return true
    if not ui.board.guide.is_empty():
        # This is the actual novice switch prompt; obey it before dispatch.
        if not _control(ui.board.guide):
            return false
    if game.signal_entry() != "" and game.green != game.oncoming.is_empty():
        if not _control("signal"):
            return false
    var reserved := []
    for train: Dictionary in game.trains:
        var id: String = train.to
        var stops: Array = game.destinations(train)
        if stops.size() == 1:
            memory[train.id] = stops[0]
        if id not in game.active_switch_ids() or id in reserved:
            continue
        reserved.append(id)
        var desired: int
        if id == "J1":
            if stops.is_empty():
                continue
            desired = game.routes[id].find(game.child_for_target(id,stops[0]))
        else:
            if game.config.linked:
                reserved.append_array(["J2","J3"])
            if not memory.has(train.id):
                continue
            desired = game.routes[id].find(game.child_for_target(id,memory[train.id]))
        if desired >= 0 and game.switches[id] != desired:
            if not _control(id):
                return false
    if game.pending_mail() >= 0:
        if not _control("stamp_" + str(game.pending_mail())):
            return false
    return true


func _capture() -> void:
    for arg in OS.get_cmdline_user_args():
        if arg.begins_with("--level="):
            level = int(arg.trim_prefix("--level="))
    if level not in [19,40] or Levels.MAX_LEVELS != 40:
        _fail("Wrong version, campaign size, or level")
        return
    headless = DisplayServer.get_name().to_lower() == "headless"
    root.content_scale_size = Vector2i(WIDTH,HEIGHT)
    root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
    root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
    if not headless:
        root.min_size = Vector2i(1,1)
        root.borderless = true
        root.position = Vector2i(16,16)
        root.size = Vector2i(WIDTH,HEIGHT)
        for _i in range(FPS*2):
            await process_frame
            await RenderingServer.frame_post_draw
            if root.size == Vector2i(WIDTH,HEIGHT) and root.get_texture().get_width() == WIDTH and root.get_texture().get_height() == HEIGHT:
                break
        if root.size != Vector2i(WIDTH,HEIGHT) or root.get_texture().get_width() != WIDTH or root.get_texture().get_height() != HEIGHT:
            _fail("Native viewport does not match 720x1280")
            return
        if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT)) != OK:
            _fail("Cannot create warning screenshot output")
            return
    else:
        print("MAIN40_SWAP_HEADLESS: no pixels")
    seed(123)
    ui = MAIN.instantiate()
    if int(ui.progress_data.completed) != 0:
        _fail("Recording requires isolated fresh profile")
        return
    ui.campaign_path = "user://swap-video-fixture-%d.json" % level
    ui.progress_data = {"unlocked":level,"completed":level-1,"best":{}}
    ui.selected_level = level
    root.add_child(ui)
    current_scene = ui
    ui.audio.enabled = false
    await _wait(1.0)
    print("MAIN40_SWAP_SOURCE version=%s shifts=40 level=%d fixture_eligibility_only=true" % [ProjectSettings.get_setting("application/config/version"),level])
    if not await _click("levels","levels"):
        return
    await _wait(0.7)
    if not await _click(str(level),"brief"):
        return
    await _wait(0.7)
    if not await _click("primary","playing"):
        return
    game = ui.game
    memory.clear()
    initial_order = _station_order()
    initial_positions = game.positions.duplicate(true)
    if not game.config.swap or game.swapped or game.delivered != 0:
        _fail("Expected unmodified station order at start")
        return
    game.map_changed.connect(_on_swap)
    game.arrival.connect(_on_arrival)
    var attempt: int = ui.attempt_id
    for _i in range(FPS*150):
        if failed:
            return
        if ui.attempt_id != attempt or ui.mode != "playing" or game.finished or game.mistakes != 0:
            _fail("Attempt interrupted: delivered=%d reason=%s" % [game.delivered,game.failure_reason])
            return
        var remaining: int = game.swap_warning_remaining()
        if not _warning_state(remaining):
            return
        if remaining == -1 and not game.swapped and game.processed == 5 and not "before-warning" in snapshots:
            if not await _snapshot("before-warning"):
                return
        if remaining in [3,2,1] and remaining not in counts:
            counts.append(remaining)
            if warning_start_t < 0.0:
                warning_start_t = _video_time()
            print("MAIN40_WARNING_COUNT level=%d remaining=%d text=%s pairs=%s" % [level,remaining,ui._swap_warning_text(),game.swap_warning_pairs()])
            if not await _snapshot("warning-%d" % remaining):
                return
        if remaining >= 0 and level == 40 and game.signal_entry() != "" and not game.oncoming.is_empty() and not signal_shot:
            var hint: String = ui._signal_hint()
            if hint.is_empty() or hint == ui._swap_warning_text() or not ui.buttons.has("signal"):
                _fail("Warning must coexist with actual signal control")
                return
            print("MAIN40_WARNING_SIGNAL level=40 remaining=%d hint=%s text=%s" % [remaining,hint,ui._swap_warning_text()])
            if not await _snapshot("warning-with-signal"):
                return
            signal_shot = true
        if game.swapped and not "after-exchange" in snapshots:
            if remaining != -1:
                _fail("Warning did not clear after swap")
                return
            if not await _snapshot("after-exchange"):
                return
        if post_video_t >= 0.0 and not "after-delivery" in snapshots:
            if not await _snapshot("after-delivery"):
                return
        if not _route():
            return
        if post_video_t >= 0.0 and _video_time() >= post_video_t+1.7:
            break
        await process_frame
    if failed or swap_video_t < 4.5 or post_video_t <= swap_video_t or not game.swapped or game.delivered < 10 or counts != [3,2,1] or warning_start_t < 0.0 or not "before-warning" in snapshots or not "after-delivery" in snapshots or (level == 40 and not signal_shot):
        _fail("No verified station exchange and subsequent delivery")
        return
    var clip_start := maxf(0.0,warning_start_t-1.0)
    var clip_end := post_video_t+1.3
    print("MAIN40_SWAP_CLIP level=%d start=%.3f end=%.3f duration=%.3f" % [level,clip_start,clip_end,clip_end-clip_start])
    print("MAIN40_WARNING_CAPTURE_OK level=%d rendered=%s counts=%s snapshots=%d warning_start=%.3f swap=%.3f post=%.3f actual_delivered=%d mistakes=%d target=%s" % [level,not headless,counts,snapshots.size(),warning_start_t,swap_video_t,post_video_t,game.delivered,game.mistakes,post_station])
    quit()
