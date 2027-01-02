extends SceneTree
## Clean actual viewport states for Product Design station-exchange acceptance.
## Synthetic profiles provide eligibility only; tutorial and train dispatch
## use the actual menu/buttons/model. No station movement or progress is forced.
const SCENE = preload("res://scenes/main.tscn")
const LevelData = preload("res://scripts/levels.gd")
const FPS := 15
const WIDTH := 720
const HEIGHT := 1280
const OUT := "res://build/station-exchanges"
var ui
var game
var headless := false
var failed := false
var attempt := -1
var captures: Array[String] = []
var levels_capture_count := 0
var capture_size := Vector2i(WIDTH,HEIGHT)
var profile_name := ""
var pairs: Array = []
var before_positions := {}
var mutation_count := 0
var mutation_spawned := -1
var mutation_delivered := -1
var phase_history: Array[String] = []
var deliveries: Array[Dictionary] = []

func _initialize() -> void:
    _capture.call_deferred()

func _capture() -> void:
    headless = DisplayServer.get_name().to_lower() == "headless"
    root.content_scale_size = Vector2i(WIDTH,HEIGHT)
    root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
    root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
    if headless:
        print("EXCHANGE_CAPTURE_HEADLESS: state and key-event logic only; no pixels or PNGs")
    else:
        if not await _resize_capture(WIDTH,HEIGHT,false):
            return
        if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT)) != OK:
            _fail("Cannot create screenshot directory")
            return
    if not await _new_profile(0,"novice"):
        return
    if not await _click("levels","levels"):
        return
    if not await _capture_novice_levels():
        return
    if not await _new_profile(18,"campaign19-fixture18"):
        return
    if not await _click("levels","levels"):
        return
    if not await _capture_veteran_levels():
        return
    if not await _click("19","brief"):
        return
    if not await _lesson():
        return
    if not _observe_run(false):
        return
    if not await _dispatch_exchange():
        return
    if not await _new_profile(19,"endless-fixture19"):
        return
    if not await _click("challenges","challenges") or not await _click("endless","playing"):
        return
    if not _observe_run(true):
        return
    if not await _dispatch_exchange():
        return
    if captures.size() != 21+levels_capture_count or levels_capture_count < (4 if headless else 8):
        _fail("Expected every level-list state and all twenty-one original lesson/exchange states")
        return
    print("EXCHANGE_CAPTURE_OK: %d captures %s; rendered=%s" % [captures.size(),str(captures),str(not headless)])
    quit()

# Every small-screen PNG is a new physical X11 framebuffer capture, not a
# rescaled 720px mock. EXPAND matches the game's portrait content scaling.
# Godot's CanvasItems viewport texture size is scaled metadata at non-native
# content sizes; the X11 client's physical dimensions are authoritative.
func _resize_capture(width: int, height: int, expand: bool) -> bool:
    if headless:
        return _fail("Native viewport resize requested in headless mode")
    root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND if expand else Window.CONTENT_SCALE_ASPECT_KEEP
    root.min_size = Vector2i(1,1)
    root.borderless = true # only the actual client area is captured, no desktop chrome
    root.position = DisplayServer.screen_get_position(root.current_screen)+Vector2i(16,16)
    root.size = Vector2i(width,height)
    capture_size = Vector2i(width,height)
    var reference: bool = capture_size == Vector2i(WIDTH,HEIGHT)
    for _i in range(FPS*2):
        await process_frame
        await RenderingServer.frame_post_draw
        var client: Vector2i = DisplayServer.window_get_size()
        var texture_ok: bool = not reference or (root.get_texture().get_width() == width and root.get_texture().get_height() == height)
        if root.size == capture_size and client == capture_size and texture_ok:
            break
    var native_size: Vector2i = DisplayServer.window_get_size()
    var tex: Vector2 = root.get_texture().get_size()
    if root.size != capture_size or native_size != capture_size or (reference and tex != Vector2(capture_size)):
        return _fail("Physical size mismatch requested=%s window=%s X11-client=%s texture-metadata=%s min=%s" % [
            str(capture_size),str(root.size),str(native_size),str(tex),str(root.min_size)
        ])
    print("EXCHANGE_CAPTURE_VIEWPORT: window=%s X11-client=%s texture-metadata=%s method=%s" % [
        str(root.size),str(native_size),str(tex),"viewport" if reference else "x11grab"
    ])
    return true

# Read the actual visible X11 client area at its physical dimensions. This
# avoids treating Godot's scaled viewport texture metadata as screen pixels.
# The same game scene is live; FFmpeg only performs native frame readback.
func _small_framebuffer_png(name: String) -> bool:
    if DisplayServer.get_name().to_lower() != "x11":
        return _fail("Physical small-screen screenshot requires real X11 display")
    var native_size: Vector2i = DisplayServer.window_get_size()
    var screen: int = root.current_screen
    var screen_origin: Vector2i = DisplayServer.screen_get_position(screen)
    var screen_size: Vector2i = DisplayServer.screen_get_size(screen)
    var client_pos: Vector2i = DisplayServer.window_get_position()
    var rect := Rect2i(client_pos-screen_origin,native_size)
    if native_size != capture_size or root.size != capture_size or not Rect2i(Vector2i.ZERO,screen_size).encloses(rect):
        return _fail("Physical client is not fully visible at requested size: size=%s rect=%s screen=%s" % [
            str(native_size),str(rect),str(screen_size)
        ])
    var display := OS.get_environment("DISPLAY")
    if display.is_empty():
        return _fail("No DISPLAY for native X11 framebuffer readback")
    var path := ProjectSettings.globalize_path(OUT + "/" + name + ".png")
    var args := PackedStringArray(["-nostdin","-y","-v","error","-f","x11grab","-draw_mouse","0",
        "-framerate","15","-video_size","%dx%d" % [native_size.x,native_size.y],
        "-i","%s+%d,%d" % [display,rect.position.x,rect.position.y],
        "-frames:v","1","-c:v","png","-threads","1",path])
    var output: Array = []
    var status := OS.execute("ffmpeg",args,output,true)
    if status != 0:
        return _fail("Native X11 capture failed (%d): %s" % [status,str(output)])
    var image := Image.load_from_file(path)
    if image == null or image.is_empty() or image.get_size() != capture_size:
        return _fail("Native X11 capture did not contain exact physical pixels: " + name)
    print("EXCHANGE_FRAMEBUFFER_CAPTURE name=%s method=x11grab client=%s rect=%s png=%s texture-metadata=%s" % [
        name,str(native_size),str(rect),str(image.get_size()),str(root.get_texture().get_size())
    ])
    return true

func _new_profile(completed: int, name: String) -> bool:
    if is_instance_valid(ui):
        ui.free()
        await process_frame
    seed(123)
    profile_name = name
    ui = SCENE.instantiate()
    if int(ui.progress_data.completed) != 0:
        return _fail("Use an isolated fresh profile for screenshots")
    # Never claim the required earlier shifts were played by this capture;
    # fixture only supplies eligibility, never lives, score, or track state.
    ui.campaign_path = "user://" + name + "-campaign.json"
    if completed > 0:
        ui.progress_data = {"unlocked":completed+1, "completed":completed, "best":{}}
        ui.selected_level = completed+1 # same selection as loading that eligibility fixture
    root.add_child(ui)
    ui.audio.enabled = false
    await process_frame
    if completed > 0:
        print("EXCHANGE_CAPTURE_PROFILE_FIXTURE: name=%s completed_campaign=%d synthetic eligibility; no playthrough claim" % [name,completed])
    else:
        print("EXCHANGE_CAPTURE_PROFILE: fresh genuine novice eligibility")
    return true

func _click(action: String, expected: String) -> bool:
    await process_frame
    if action not in ui.buttons:
        return _fail("Missing UI control " + action + " on " + ui.mode)
    if headless:
        ui._act(action) # dummy display has no actual OS mouse coordinates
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
    return _fail("Expected screen " + expected + ", got " + ui.mode)

func _key(code: Key) -> void:
    for pressed in [true,false]:
        var event := InputEventKey.new()
        event.keycode = code
        event.physical_keycode = code
        event.pressed = pressed
        root.push_input(event,true)

func _frame() -> void:
    await process_frame
    if not headless:
        await RenderingServer.frame_post_draw

func _shot(suffix: String, verify: Callable) -> bool:
    await _frame()
    if failed or not verify.call():
        return _fail("Expected state not present in the displayed frame: " + suffix)
    var name := profile_name + "-" + suffix
    if not headless:
        if capture_size != Vector2i(WIDTH,HEIGHT):
            if not _small_framebuffer_png(name):
                return false
        else:
            var image: Image = root.get_texture().get_image()
            if image == null or image.is_empty() or image.get_size() != capture_size:
                return _fail("Reference screenshot does not match actual native viewport %s: %s" % [str(capture_size),name])
            if image.save_png(OUT + "/" + name + ".png") != OK:
                return _fail("Failed saving actual reference viewport PNG: " + name)
    captures.append(name)
    if ui.mode == "brief":
        print("EXCHANGE_SHOT name=%s lesson_step=%d lesson_time=%.2f" % [name,ui.lesson_step,ui.lesson_time])
    elif ui.mode == "levels":
        levels_capture_count += 1
        var rows: Array = _visible_rows()
        var names: Array[String] = []
        for n in rows:
            names.append("%02d %s" % [n,LevelData.TITLES[n-1]])
        print("EXCHANGE_SHOT name=%s mode=levels unlocked=%d viewport=%s visible_full=%s names=%s" % [
            name,int(ui.progress_data.unlocked),str(capture_size),str(rows),str(names)
        ])
    else:
        print("EXCHANGE_SHOT name=%s phase=%s elapsed=%.2f remaining=%.2f remaining_departures=%d trains=%d spawned=%d delivered=%d" % [
            name,game.exchange_phase,game.elapsed,game.exchange_seconds_left(),game.exchange_departures_left(),
            game.trains.size(),game.spawned_count(),game.delivered
        ])
        print("EXCHANGE_UI name=%s banner=%s highlights=%s" % [name,str(ui._exchange_banner_text()),str(ui.board.exchange_highlight_ids())])
    return true

# Fully visible rows are the only actionable cards; partial ones are clipped
# by the real scroll viewport. Record exact titles paired with their row IDs.
func _visible_rows() -> Array[int]:
    var result: Array[int] = []
    var view: Rect2 = ui._shift_view()
    for n in range(1,21):
        if view.encloses(ui._shift_hit_rect(n)):
            result.append(n)
    return result

func _send_level_mouse(event: InputEvent) -> void:
    if headless:
        ui._gui_input(event)
    else:
        root.push_input(event,true)

func _wheel(down: bool) -> bool:
    var previous: float = ui.shift_scroll
    var p: Vector2 = ui._shift_view().get_center()+ui.origin
    var event := InputEventMouseButton.new()
    event.button_index = MOUSE_BUTTON_WHEEL_DOWN if down else MOUSE_BUTTON_WHEEL_UP
    event.factor = 1.0
    event.position = p
    event.global_position = p
    event.pressed = true
    _send_level_mouse(event)
    await _frame()
    if ui.mode != "levels" or (down and ui.shift_scroll < previous) or (not down and ui.shift_scroll > previous):
        return _fail("Real scroll wheel did not move in intended direction")
    return true

func _scroll_edge(bottom: bool) -> bool:
    for _i in range(40):
        var target: float = ui._shift_scroll_max() if bottom else 0.0
        if absf(float(ui.shift_scroll)-target) <= 0.1:
            return true
        var previous: float = ui.shift_scroll
        if not await _wheel(bottom):
            return false
        if is_equal_approx(previous,float(ui.shift_scroll)):
            return _fail("Scroll wheel stopped before the list edge")
    return _fail("Could not reach requested list edge through actual scrolling")

func _locked_level_input(number: int) -> bool:
    if ui.mode != "levels" or number <= int(ui.progress_data.unlocked) or number not in _visible_rows():
        return _fail("Locked-level input requires an actual fully visible locked row")
    var current_level: int = ui.selected_level
    var current_attempt: int = ui.attempt_id
    # Click both the badge and the named part of the actual card; do not call
    # the numeric action directly (which would bypass real input hit testing).
    var card: Rect2 = ui._shift_hit_rect(number)
    for p0 in [ui._shift_position(number),card.get_center()]:
        var p: Vector2 = p0+ui.origin
        for pressed in [true,false]:
            var event := InputEventMouseButton.new()
            event.button_index = MOUSE_BUTTON_LEFT
            event.position = p
            event.global_position = p
            event.pressed = pressed
            _send_level_mouse(event)
        await process_frame
    if ui.mode != "levels" or ui.selected_level != current_level or ui.attempt_id != current_attempt:
        return _fail("A locked named row allowed a new shift to start: %d" % number)
    print("EXCHANGE_LEVELS_LOCKED profile=%s level=%d no_start=true" % [profile_name,number])
    return true

func _levels_state(unlocked: int) -> bool:
    if ui.mode != "levels" or int(ui.progress_data.unlocked) != unlocked or LevelData.TITLES.size() != 20:
        return false
    var rows := _visible_rows()
    if rows.is_empty():
        return false
    for i in range(1,21):
        if str(LevelData.TITLES[i-1]).is_empty():
            return false
        # The single-column list draws the full source title; if the old
        # title-lines helper is retained, independently reconstruct the text.
        if ui.has_method("_shift_title_lines") and " ".join(ui._shift_title_lines(i)) != str(LevelData.TITLES[i-1]):
            return false
        var actionable := i <= unlocked and i in rows
        if (str(i) in ui.buttons) != actionable:
            return false
        if actionable and ui.buttons[str(i)] != ui._shift_hit_rect(i):
            return false
    return true

func _capture_small_names(suffix: String, bottom: bool) -> bool:
    if headless:
        return true # no invented small-screen pixels during headless scenario
    # Scroll to the edge at reference resolution, then render the same live
    # UI at the exact small framebuffer dimensions. Device/CSS simulation,
    # not a physical Safari claim and not image downsampling.
    for size in [Vector2i(320,568),Vector2i(393,852)]:
        if not await _scroll_edge(bottom) or not await _resize_capture(size.x,size.y,true):
            return false
        if not await _shot(suffix+"-%dx%d" % [size.x,size.y],func():
            var rows := _visible_rows()
            return _levels_state(1) and (20 in rows if bottom else 1 in rows)
        ):
            return false
        if not await _resize_capture(WIDTH,HEIGHT,false):
            return false
    return true

func _capture_novice_levels() -> bool:
    if not await _scroll_edge(false) or not await _locked_level_input(2):
        return false
    if not await _capture_small_names("list-top",false):
        return false
    var seen := {}
    var part := 1
    for _i in range(10):
        if not await _shot("all-shifts-scroll-%02d" % part,func(): return _levels_state(1)):
            return false
        for n in _visible_rows():
            seen[n] = true
        if absf(float(ui.shift_scroll)-ui._shift_scroll_max()) <= 0.1:
            break
        # Four real wheel ticks move about 680 logical px, overlapping
        # neighboring 1004px list windows so a partly clipped title is never
        # mistaken for fully reviewed coverage.
        for _wheel_tick in range(4):
            if not await _wheel(true):
                return false
        part += 1
    if seen.size() != 20:
        return _fail("Scrolled screenshots did not show all 20 exact titles in full: " + str(seen.keys()))
    if not await _locked_level_input(20) or not await _capture_small_names("list-bottom",true):
        return false
    print("EXCHANGE_LEVELS_COVERAGE profile=novice full_titles=20/20 parts=%d exact_names=%s" % [part,str(LevelData.TITLES)])
    return true

func _drag_unlocked_row() -> bool:
    if ui.mode != "levels":
        return _fail("Drag must begin on real level list")
    var previous: float = ui.shift_scroll
    var current_level: int = ui.selected_level
    var current_attempt: int = ui.attempt_id
    var view: Rect2 = ui._shift_view()
    var start := Vector2.ZERO
    var found := false
    # At the bottom, pull the list down from an unlocked card, enough to
    # turn a tap into a drag while keeping all events inside the viewport.
    for n in _visible_rows():
        var p: Vector2 = ui._shift_hit_rect(n).get_center()
        if n <= int(ui.progress_data.unlocked) and p.y < view.end.y-260:
            start = p+ui.origin
            found = true
            break
    if not found:
        return _fail("No fully visible unlocked row to exercise drag-versus-tap")
    var press := InputEventMouseButton.new()
    press.button_index = MOUSE_BUTTON_LEFT
    press.position = start
    press.global_position = start
    press.pressed = true
    _send_level_mouse(press)
    await _frame()
    var p := start
    for _i in range(6):
        var motion := InputEventMouseMotion.new()
        motion.relative = Vector2(0,40)
        p += motion.relative
        motion.position = p
        motion.global_position = p
        motion.button_mask = MOUSE_BUTTON_MASK_LEFT
        _send_level_mouse(motion)
        await _frame()
    var release := InputEventMouseButton.new()
    release.button_index = MOUSE_BUTTON_LEFT
    release.position = p
    release.global_position = p
    release.pressed = false
    _send_level_mouse(release)
    await _frame()
    if ui.mode != "levels" or ui.selected_level != current_level or ui.attempt_id != current_attempt or ui.shift_scroll >= previous-50.0:
        return _fail("Drag over an unlocked named row did not scroll safely without starting a shift")
    print("EXCHANGE_LEVELS_DRAG profile=%s from=%.1f to=%.1f no_start=true" % [profile_name,previous,ui.shift_scroll])
    return true

func _capture_veteran_levels() -> bool:
    if not await _scroll_edge(true) or not await _locked_level_input(20):
        return false
    if not await _shot("all-shifts-bottom",func(): return _levels_state(19) and 19 in _visible_rows() and 20 in _visible_rows()):
        return false
    if not await _drag_unlocked_row() or not await _scroll_edge(false):
        return false
    if not await _shot("all-shifts-top",func(): return _levels_state(19) and 1 in _visible_rows()):
        return false
    if not await _scroll_edge(true) or "19" not in ui.buttons:
        return _fail("Actual scrolling could not reach playable shift19")
    return true

func _live() -> bool:
    if failed:
        return false
    if ui.mode != "playing" or ui.attempt_id != attempt or game.finished or game.won or game.mistakes != 0:
        return _fail("Attempt interrupted: %s t=%.2f mistakes=%d reason=%s" % [ui.mode,game.elapsed,game.mistakes,game.failure_reason])
    return true

func _choose(fork: String, direction: int) -> bool:
    if fork not in game.active_switch_ids():
        return _fail("Attempted to operate a hidden switch " + fork)
    if game.switches[fork] != direction:
        var i: int = game.switch_ids().find(fork)
        if i < 0 or i > 6:
            return _fail("Invalid real switch key")
        _key(KEY_1 + i)
        if game.switches[fork] != direction:
            return _fail("Actual key event did not move " + fork)
    return true

func _route_all() -> bool:
    if not _live():
        return false
    var leading := {}
    # Dispatch by visible destination signs and nearest approaching train,
    # including the altered graph only after the actual model exchanges it.
    for train: Dictionary in game.trains:
        var fork: String = train.to
        if fork not in game.active_switch_ids():
            continue
        var eta: float = game.tracks[game.edge(train)].length*(1.0-float(train.progress))/float(train.speed)
        if not leading.has(fork) or eta < float(leading[fork].eta):
            leading[fork] = {"train":train,"eta":eta}
    for fork in leading:
        var stops: Array = game.destinations(leading[fork].train)
        if stops.is_empty():
            continue
        var child: String = game.child_for_target(fork,stops[0])
        var desired: int = game.routes[fork].find(child)
        if desired < 0 or not _choose(fork,desired):
            return _fail("No visible route to destination at " + fork)
    if game.pending_mail() >= 0:
        _key(KEY_F)
    return true

func _observe_run(endless: bool) -> bool:
    game = ui.game
    attempt = ui.attempt_id
    if game.is_endless() != endless or ui.mode != "playing" or ui.play_mode != ("endless" if endless else "campaign"):
        return _fail("Actual UI did not start expected exercise")
    if endless and int(game.config.get("campaign_completed",-1)) != 19:
        return _fail("Endless exchange eligibility not inherited from completed19 fixture")
    if not endless and ui.selected_level != 19:
        return _fail("Expected actual campaign shift19")
    pairs.clear()
    before_positions.clear()
    mutation_count = 0
    mutation_spawned = -1
    mutation_delivered = -1
    phase_history.clear()
    deliveries.clear()
    game.exchange_changed.connect(_phase_changed)
    game.map_changed.connect(_map_changed)
    game.arrival.connect(_arrival)
    print("EXCHANGE_CAPTURE_RUN: profile=%s attempt=%d endless=%s" % [profile_name,attempt,str(endless)])
    return true

func _phase_changed(phase: String) -> void:
    phase_history.append(phase)
    print("EXCHANGE_PHASE name=%s phase=%s elapsed=%.2f trains=%d spawned=%d delivered=%d pairs=%s" % [
        profile_name,phase,game.elapsed,game.trains.size(),game.spawned_count(),game.delivered,str(game.exchange_pairs())
    ])
    if phase == "warning" and mutation_count == 0:
        pairs = game.exchange_pairs()
        before_positions = game.positions.duplicate(true)
        if pairs.is_empty():
            _fail("Warning did not name the exact stations to exchange")
            return
        for pair in pairs:
            if pair.size() != 2 or pair[0] == pair[1] or pair[0] not in game.active_station_ids() or pair[1] not in game.active_station_ids():
                _fail("Warning includes a hidden or invalid station pair")
                return

func _map_changed() -> void:
    if mutation_count != 0:
        _fail("Unexpected second mutation before first post-exchange delivery")
        return
    if not game.trains.is_empty():
        _fail("Map mutation took place with a live train on rails")
        return
    if pairs.is_empty() or before_positions.is_empty():
        _fail("Map mutated without named warning and before-position snapshot")
        return
    var affected := {}
    for pair in pairs:
        var a: String = pair[0]
        var b: String = pair[1]
        if game.positions[a] != before_positions[b] or game.positions[b] != before_positions[a] or a in affected or b in affected:
            _fail("Named station pair failed to exchange actual map positions")
            return
        affected[a] = true
        affected[b] = true
        print("EXCHANGE_MUTATION_PAIR name=%s first=%s second=%s first_before=%s first_after=%s second_before=%s second_after=%s trains=0" % [
            profile_name,a,b,str(before_positions[a]),str(game.positions[a]),str(before_positions[b]),str(game.positions[b])
        ])
    for id in before_positions:
        if id not in affected and game.positions[id] != before_positions[id]:
            _fail("Unannounced node moved during exchange: " + id)
            return
    mutation_count += 1
    mutation_spawned = game.spawned_count()
    mutation_delivered = game.delivered
    print("EXCHANGE_MUTATION_SAFE name=%s trains=0 spawned=%d delivered=%d pairs=%d" % [
        profile_name,mutation_spawned,mutation_delivered,pairs.size()
    ])

func _arrival(station: String, points: int) -> void:
    if mutation_count == 1:
        deliveries.append({"station":station,"points":points})

func _train(id: int) -> Dictionary:
    for train in game.trains:
        if int(train.id) == id:
            return train
    return {}

func _visible_train(id: int) -> bool:
    var train := _train(id)
    return not train.is_empty() and not game.destinations(train).is_empty() and float(train.progress) > 0.1 and float(train.progress) < 0.85

func _affected_ids() -> Array[String]:
    var result: Array[String] = []
    for pair in pairs:
        for id in pair:
            result.append(str(id))
    return result

func _banner(first_line: String) -> bool:
    var words: Array = ui._exchange_banner_text()
    if words.size() != 2 or words[0] != first_line or str(words[1]).is_empty():
        return false
    var ids: Array = ui.board.exchange_highlight_ids()
    var affected := _affected_ids()
    if ids.size() != affected.size():
        return false
    for id in affected:
        if id not in ids:
            return false
    return true

func _warning_ready(late := false) -> bool:
    return _live() and game.exchange_phase == "warning" and game.exchange_departures_left() > 0 \
        and (not late or (game.exchange_departures_left() == 1 and game.exchange_seconds_left() > 0.10 and game.exchange_seconds_left() <= 1.0)) \
        and _banner("Скоро обмен станций")

func _moving_pair(index: int, from: float, to: float) -> bool:
    if game.exchange_phase != "animation" or not game.trains.is_empty():
        return false
    if not _banner("Станции меняются местами"):
        return false
    # The scene really draws both ghost tokens away from their old/new
    # endpoints during this pair's allotted animation, not an already-settled
    # map labeled as the middle of an exchange.
    var pair: Array = pairs[index]
    for id in pair:
        var t: float = ui.board.exchange_motion_progress(id)
        var ghost: Vector2 = ui.board.exchange_ghost_position(id)
        var a: Vector2 = before_positions[id]
        var b: Vector2 = game.positions[id]
        if t < from or t > to or ghost.distance_to(a) < 6.0 or ghost.distance_to(b) < 6.0:
            return false
    for id in game.switch_ids():
        if id in ui.buttons:
            return false
    return true

func _dispatch_exchange() -> bool:
    var warning := false
    var warning_late := false
    var draining := false
    var midpoint_pairs: Array[int] = []
    var settled := false
    var first_train := false
    var first_target := ""
    var first_delivered := false
    var affected_delivered := false
    var needs_affected_delivery: bool = game.is_endless()
    for _i in range(FPS*540):
        if not _route_all():
            return false
        if not warning and not pairs.is_empty() and _warning_ready():
            if not await _shot("exchange-warning",func(): return _warning_ready()):
                return false
            warning = true
        if warning and not warning_late and _warning_ready(true) and game.exchange_seconds_left() >= 0.45:
            if not await _shot("exchange-warning-last-second",func(): return _warning_ready(true)):
                return false
            warning_late = true
        if game.exchange_phase == "draining" and not draining and not game.trains.is_empty():
            if not await _shot("exchange-draining",func():
                return _live() and game.exchange_phase == "draining" and not game.trains.is_empty() and _banner("Обмен после последнего поезда")
            ):
                return false
            draining = true
        if game.exchange_phase == "animation":
            if mutation_count != 1 or not game.trains.is_empty() or game.spawned_count() != mutation_spawned:
                return _fail("Train entered the network during station exchange animation")
            for index in range(pairs.size()):
                if index in midpoint_pairs or not _moving_pair(index,0.35,0.60):
                    continue
                var suffix := "exchange-midpoint" if index == 0 else "exchange-midpoint-pair%d" % (index+1)
                if not await _shot(suffix,func(): return _live() and _moving_pair(index,0.30,0.82)):
                    return false
                var pair: Array = pairs[index]
                print("EXCHANGE_MOTION name=%s pair=%s progress=%.3f positions=%s" % [
                    profile_name,str(pair),ui.board.exchange_motion_progress(pair[0]),
                    str([ui.board.exchange_ghost_position(pair[0]),ui.board.exchange_ghost_position(pair[1])])
                ])
                midpoint_pairs.append(index)
        if game.exchange_phase == "idle" and mutation_count == 1 and not settled and game.spawned_count() == mutation_spawned:
            if not await _shot("exchange-settled",func():
                return _live() and game.exchange_phase == "idle" and game.trains.is_empty() and game.spawned_count() == mutation_spawned and _banner("Станции поменялись!")
            ):
                return false
            settled = true
        if settled and not first_train and _visible_train(mutation_spawned):
            first_target = str(_train(mutation_spawned).target)
            if not await _shot("exchange-first-train",func(): return _live() and _visible_train(mutation_spawned)):
                return false
            first_train = true
        if first_train and not first_delivered and _train(mutation_spawned).is_empty() and game.delivered > mutation_delivered:
            var found := false
            for arrival in deliveries:
                if arrival.station == first_target and int(arrival.points) > 0:
                    found = true
                    break
            if not found:
                return _fail("Could not verify the first new train was delivered to its intended station")
            if not await _shot("exchange-first-delivery",func():
                return _live() and game.delivered > mutation_delivered and _train(mutation_spawned).is_empty()
            ):
                return false
            first_delivered = true
        if first_delivered and needs_affected_delivery and not affected_delivered:
            # The first new train might target an unaffected station. In that
            # case, keep playing until a moved station receives its own train.
            var affected := _affected_ids()
            var affected_station := ""
            for arrival in deliveries:
                if int(arrival.points) > 0 and arrival.station in affected:
                    affected_station = arrival.station
                    break
            if not affected_station.is_empty():
                if not await _shot("exchange-swapped-destination-delivery",func():
                    return _live() and game.delivered > mutation_delivered and game.exchange_count == 1
                ):
                    return false
                print("EXCHANGE_AFFECTED_DELIVERY name=%s station=%s old=%s new=%s delivered=%d" % [
                    profile_name,affected_station,str(before_positions[affected_station]),str(game.positions[affected_station]),game.delivered
                ])
                affected_delivered = true
        if first_delivered and (not needs_affected_delivery or affected_delivered):
            break
        await process_frame
    if not warning or not warning_late or not draining or midpoint_pairs.size() != pairs.size() or not settled or not first_train or not first_delivered or (needs_affected_delivery and not affected_delivered) or mutation_count != 1 or game.exchange_count != 1 or phase_history.slice(0,4) != ["warning","draining","animation","idle"]:
        return _fail("Missing complete uninterrupted exchange journey: %s warning=%s late=%s drain=%s midpoint=%s settled=%s first_train=%s first_delivery=%s affected=%s" % [
            str(phase_history),warning,warning_late,draining,str(midpoint_pairs),settled,first_train,first_delivered,affected_delivered
        ])
    print("EXCHANGE_CAPTURE_CONTINUED name=%s attempt=%d first_new_train=%d target=%s delivered=%d mistakes=%d phases=%s" % [
        profile_name,attempt,mutation_spawned,first_target,game.delivered,game.mistakes,str(phase_history)
    ])
    return true

# Play the actual interactive lesson, including an incorrect answer that is
# free to retry. No progress, life or attempt is spent inside the lesson.
func _lesson() -> bool:
    game = ui.game
    var initial_lives: int = game.lives
    var initial_attempt: int = ui.attempt_id
    var lesson_clean := func():
        return ui.mode == "brief" and ui.selected_level == 19 and game.lives == initial_lives \
            and game.mistakes == 0 and game.delivered == 0 and game.elapsed == 0.0 and ui.attempt_id == initial_attempt
    if not await _shot("lesson-initial",func():
        return lesson_clean.call() and ui.lesson_step == 0 and "lesson_swap" in ui.buttons and "primary" not in ui.buttons
    ):
        return false
    if not await _click("lesson_swap","brief"):
        return false
    for _i in range(FPS*2):
        if ui.lesson_step == 1 and ui.lesson_time >= 0.4:
            break
        await process_frame
    if not await _shot("lesson-preview",func():
        return lesson_clean.call() and ui.lesson_step == 1 and ui.lesson_time >= 0.4 and ui.lesson_time < 0.9
    ):
        return false
    for _i in range(FPS*2):
        if ui.lesson_step == 2:
            break
        await process_frame
    if not await _shot("lesson-quiz",func():
        return lesson_clean.call() and ui.lesson_step == 2 and "lesson_swap_left" in ui.buttons and "lesson_swap_right" in ui.buttons and "lesson_swap_again" in ui.buttons and "primary" not in ui.buttons
    ):
        return false
    if not await _click("lesson_swap_again","brief"):
        return false
    if ui.lesson_step != 0 or not lesson_clean.call():
        return _fail("Replay did not return to the start of the free lesson")
    if not await _click("lesson_swap","brief"):
        return false
    for _i in range(FPS*2):
        if ui.lesson_step == 2:
            break
        await process_frame
    if ui.lesson_step != 2 or not lesson_clean.call():
        return _fail("Replay did not reach the same routing question")
    if not await _click("lesson_swap_left","brief"):
        return false
    if not await _shot("lesson-wrong-free-retry",func():
        return lesson_clean.call() and ui.lesson_step == 2 and ui.lesson_wrong and "primary" not in ui.buttons
    ):
        return false
    if not await _click("lesson_swap_right","brief"):
        return false
    if not await _shot("lesson-completed",func():
        return lesson_clean.call() and ui.lesson_step == 3 and not ui.lesson_wrong and "primary" in ui.buttons
    ):
        return false
    print("EXCHANGE_LESSON_OK: actual preview, quiz, lesson replay, incorrect free retry, corrected answer; no game progress or lives consumed")
    return await _click("primary","playing")

func _fail(reason: String) -> bool:
    if not failed:
        failed = true
        push_error("EXCHANGE_CAPTURE_FAIL: " + reason)
        quit(1)
    return false
