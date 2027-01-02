extends SceneTree
# Test-only capture. Runtime code is unmodified. Later shifts use synthetic unlocks,
# not a claimed human playthrough. Actual on-screen controls operate the simulation.
const MAIN = preload("res://scenes/main.tscn")
const BOOT = preload("res://scenes/boot.tscn")
const Levels = preload("res://scripts/levels.gd")
const WIDTH := 720
const HEIGHT := 1280
const FPS := 15
const OUT := "res://build/main40-audit"
var ui
var game
var headless := false
var failed := false
var captures: Array[String] = []
var capture_size := Vector2i(WIDTH,HEIGHT)
var memory := {}

func _initialize() -> void:
    _capture.call_deferred()

func _fail(reason: String) -> bool:
    failed = true
    push_error("MAIN40_CAPTURE_FAIL: " + reason)
    quit(1)
    return false

func _frame() -> void:
    await process_frame
    if not headless:
        await RenderingServer.frame_post_draw

func _wait(seconds: float) -> void:
    for _i in range(ceili(seconds*FPS)):
        await process_frame

func _resize_capture(width: int, height: int, expand: bool) -> bool:
    root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND if expand else Window.CONTENT_SCALE_ASPECT_KEEP
    root.min_size = Vector2i(1,1)
    root.borderless = true
    root.position = DisplayServer.screen_get_position(root.current_screen)+Vector2i(16,16)
    root.size = Vector2i(width,height)
    capture_size = Vector2i(width,height)
    var reference: bool = capture_size == Vector2i(WIDTH,HEIGHT)
    for _i in range(FPS*2):
        await _frame()
        var client: Vector2i = DisplayServer.window_get_size()
        var texture_ok: bool = not reference or (root.get_texture().get_width() == width and root.get_texture().get_height() == height)
        if root.size == capture_size and client == capture_size and texture_ok:
            break
    var native_size: Vector2i = DisplayServer.window_get_size()
    var tex: Vector2 = root.get_texture().get_size()
    if root.size != capture_size or native_size != capture_size or (reference and tex != Vector2(capture_size)):
        return _fail("Requested framebuffer size not achieved: %s %s %s" % [capture_size,native_size,tex])
    print("MAIN40_VIEWPORT: window=%s X11-client=%s texture=%s" % [root.size,native_size,tex])
    return true

func _small_framebuffer_png(name: String) -> bool:
    if DisplayServer.get_name().to_lower() != "x11":
        return _fail("Small mobile-sized capture requires real X11")
    var native_size: Vector2i = DisplayServer.window_get_size()
    var screen: int = root.current_screen
    var screen_origin: Vector2i = DisplayServer.screen_get_position(screen)
    var client_pos: Vector2i = DisplayServer.window_get_position()
    var rect := Rect2i(client_pos-screen_origin,native_size)
    if native_size != capture_size or not Rect2i(Vector2i.ZERO,DisplayServer.screen_get_size(screen)).encloses(rect):
        return _fail("Small viewport is not physically visible")
    var display := OS.get_environment("DISPLAY")
    if display.is_empty():
        return _fail("Missing X11 display")
    var path := ProjectSettings.globalize_path(OUT + "/" + name + ".png")
    var args := PackedStringArray(["-nostdin","-y","-v","error","-f","x11grab","-draw_mouse","0","-framerate","15","-video_size","%dx%d" % [native_size.x,native_size.y],"-i","%s+%d,%d" % [display,rect.position.x,rect.position.y],"-frames:v","1","-c:v","png","-threads","1",path])
    var output: Array = []
    if OS.execute("ffmpeg",args,output,true) != 0:
        return _fail("X11 framebuffer readback failed: " + str(output))
    var image := Image.load_from_file(path)
    if image == null or image.is_empty() or image.get_size() != capture_size:
        return _fail("Invalid physical PNG")
    print("MAIN40_FRAMEBUFFER name=%s method=x11grab client=%s png=%s" % [name,native_size,image.get_size()])
    return true

func _shot(name: String, expected: String = "") -> bool:
    await _frame()
    if failed or (expected != "" and (not is_instance_valid(ui) or ui.mode != expected)):
        return _fail("Cannot capture " + name + " expected " + expected)
    if not headless:
        if capture_size != Vector2i(WIDTH,HEIGHT):
            if not _small_framebuffer_png(name):
                return false
        else:
            var image: Image = root.get_texture().get_image()
            if image == null or image.is_empty() or image.get_size() != capture_size:
                return _fail("Capture is not native viewport: " + name)
            if image.save_png(OUT + "/" + name + ".png") != OK:
                return _fail("Failed saving " + name)
    captures.append(name)
    if expected == "playing" or expected == "result":
        print("MAIN40_SHOT name=%s mode=%s shift=%s delivered=%d mistakes=%d green=%s oncoming=%d score=%d" % [name,ui.mode,ui.selected_level,ui.game.delivered,ui.game.mistakes,ui.game.green,ui.game.oncoming.size(),ui.game.score])
    else:
        print("MAIN40_SHOT name=%s mode=%s" % [name,expected])
    return true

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

func _menu_from_play() -> bool:
    if ui.mode == "playing":
        if not await _click("paused","paused"):
            return false
    return await _click("menu","menu")

func _fixture(number: int) -> bool:
    if is_instance_valid(ui):
        ui.free()
        await process_frame
    ui = MAIN.instantiate()
    ui.campaign_path = "user://main40-fixture-%d.json" % number
    ui.progress_data = {"unlocked":number,"completed":number-1,"best":{}}
    for n in range(1,number):
        ui.progress_data.best[str(n)] = {"score":1200,"stars":3}
    ui.selected_level = number
    root.add_child(ui)
    current_scene = ui
    ui.audio.enabled = false
    await _wait(1.0)
    print("MAIN40_FIXTURE shift=%d prior_completion=%d synthetic eligibility only; not played" % [number,number-1])
    if not await _click("levels","levels"):
        return false
    await _wait(1.0)
    if not await _shot("fixture-%02d-page" % number,"levels"):
        return false
    if not await _click(str(number),"brief"):
        return false
    await _wait(1.0)
    if not await _shot("fixture-%02d-lesson-initial" % number,"brief"):
        return false
    await _wait(2.15)
    if not await _shot("fixture-%02d-lesson-moving" % number,"brief"):
        return false
    if not await _click("primary","playing"):
        return false
    game = ui.game
    memory.clear()
    return true

func _novice_run() -> bool:
    game = ui.game
    memory.clear()
    var guide_shot := false
    var delivery_shot := false
    for _i in range(FPS*100):
        if not guide_shot and not ui.board.guide.is_empty():
            if not await _shot("novice-first-switch-help","playing"):
                return false
            guide_shot = true
        if not delivery_shot and game.delivered >= 1 and ui.mode == "playing":
            if not await _shot("novice-first-delivery","playing"):
                return false
            delivery_shot = true
        if ui.mode == "result":
            break
        if not _route():
            return false
        await process_frame
    if not guide_shot or not delivery_shot or ui.mode != "result" or not game.won or game.mistakes != 0 or int(ui.progress_data.unlocked) != 2:
        return _fail("Fresh first shift: won=%s deliveries=%d mistakes=%d guide=%s capture=%s" % [game.won,game.delivered,game.mistakes,guide_shot,delivery_shot])
    if not await _shot("novice-first-win","result"):
        return false
    print("MAIN40_NOVICE_WIN delivered=%d stars=%d unlocked=%d" % [game.delivered,game.stars(),ui.progress_data.unlocked])
    return await _click("menu","menu")

func _late_run(number: int) -> bool:
    var opened := false
    var red_shot := false
    var auto_shot := false
    var two_shot := false
    var green_shot := false
    var delivery_shot := false
    var swapped := false
    var initial_position: Dictionary = game.positions.duplicate()
    for _i in range(FPS*120):
        if ui.mode == "result":
            break
        if game.signal_entry() != "":
            opened = true
            if game.green and not game.oncoming.is_empty() and not auto_shot:
                if not await _shot("fixture-%02d-autopusk-warning" % number,"playing"):
                    return false
                auto_shot = true
            if not game.green and not red_shot and (number == 21 or not game.oncoming.is_empty()):
                if not await _shot("fixture-%02d-red-signal" % number,"playing"):
                    return false
                red_shot = true
            if number == 40 and not game.green and game.oncoming.size() >= 2 and game.oncoming[1].progress <= 0.95 and not two_shot:
                if not await _shot("fixture-40-double-opposing" ,"playing"):
                    return false
                two_shot = true
            if game.oncoming.is_empty() and not green_shot:
                if not game.green:
                    # Use the actual light hotspot (not forced train state).
                    if not await _click("signal","playing"):
                        return false
                if game.green and game.signal_entry() != "":
                    if not await _shot("fixture-%02d-green-signal" % number,"playing"):
                        return false
                    green_shot = true
        if game.delivered >= 1 and not delivery_shot:
            if not await _shot("fixture-%02d-first-delivery" % number,"playing"):
                return false
            delivery_shot = true
        if number == 40 and game.swapped and game.positions != initial_position and not swapped:
            if not await _shot("fixture-40-station-order-changed","playing"):
                return false
            swapped = true
        if number != 40 and delivery_shot and opened and red_shot and green_shot:
            break
        if number == 40 and delivery_shot and red_shot and two_shot and green_shot and swapped:
            break
        if not _route():
            return false
        await process_frame
    if not opened or not red_shot or not green_shot or not delivery_shot or game.mistakes != 0 or (number == 40 and (not two_shot or not swapped)):
        return _fail("Shift %d failed: red=%s green=%s delivered=%d mistakes=%d reason=%s" % [number,red_shot,green_shot,game.delivered,game.mistakes,game.failure_reason])
    # Don't call this a late-stage full victory. We show successful dispatch, not fabricated completion.
    print("MAIN40_LATE_OK level=%d delivered=%d score=%d mistakes=%d double=%s swap=%s" % [number,game.delivered,game.score,game.mistakes,two_shot,swapped])
    return true

func _capture() -> void:
    headless = DisplayServer.get_name().to_lower() == "headless"
    root.content_scale_size = Vector2i(WIDTH,HEIGHT)
    root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
    root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
    if int(Levels.MAX_LEVELS) != 40 or str(ProjectSettings.get_setting("application/config/version")) != "0.7.0":
        _fail("Wrong version or campaign size")
        return
    print("MAIN40_SOURCE version=0.7.0 shifts=40")
    if headless:
        print("MAIN40_HEADLESS: state only, no PNG output")
    else:
        if not await _resize_capture(WIDTH,HEIGHT,false):
            return
        if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT)) != OK:
            _fail("Cannot create output directory")
            return
    var boot = BOOT.instantiate()
    root.add_child(boot)
    current_scene = boot
    await _wait(0.55)
    if not is_instance_valid(boot) or not await _shot("boot-city-opening"):
        _fail("Missing actual boot scene")
        return
    for _i in range(FPS*8):
        if is_instance_valid(current_scene) and current_scene != boot:
            break
        await process_frame
    ui = current_scene
    if not is_instance_valid(ui) or not "progress_data" in ui or int(ui.progress_data.completed) != 0 or int(ui.progress_data.unlocked) != 1:
        _fail("Fresh isolated boot did not reach new-player menu")
        return
    ui.audio.enabled = false
    await _wait(1.0)
    if not await _shot("novice-home","menu"):
        return
    if not await _click("levels","levels"):
        return
    await _wait(1.1)
    if not await _shot("novice-page-1-20","levels"):
        return
    if not await _click("page_second","levels"):
        return
    await _wait(1.1)
    if not await _shot("novice-page-21-40","levels"):
        return
    if not headless:
        if not await _resize_capture(320,568,true):
            return
        await _wait(1.0)
        if not await _shot("novice-mobile-page-21-40-320x568","levels"):
            return
        if not await _click("page_first","levels"):
            return
        await _wait(0.8)
        if not await _shot("novice-mobile-page-1-20-320x568","levels"):
            return
        if not await _resize_capture(WIDTH,HEIGHT,false):
            return
    if not await _click("back","menu"):
        return
    if not await _click("primary","playing"):
        return
    if not await _shot("novice-first-run","playing"):
        return
    if not await _novice_run():
        return
    await _wait(0.8)
    if not await _shot("novice-home-after-win","menu"):
        return
    if not await _click("challenges","challenges") or not await _shot("novice-challenges-weekly","challenges"):
        return
    if not await _click("daily","playing") or not await _shot("novice-daily-first-run","playing"):
        return
    if not await _menu_from_play():
        return
    if not await _click("depot","depot") or not await _shot("novice-depot","depot"):
        return
    if not await _click("fleet","fleet") or not await _shot("novice-fleet","fleet"):
        return
    for n in [21,23,31,40]:
        if not await _fixture(n) or not await _late_run(n):
            return
    # Gate context for endless, without claiming the campaign was played.
    if not await _menu_from_play():
        return
    if not await _click("challenges","challenges"):
        return
    if not await _click("endless","playing"):
        return
    if not await _shot("endless-fixture39-start","playing"):
        return
    print("MAIN40_CAPTURE_OK: %d captures rendered=%s %s" % [captures.size(),not headless,str(captures)])
    quit()
