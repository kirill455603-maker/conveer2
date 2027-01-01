extends SceneTree
## Clean screenshots of the real Godot viewport for Product Design acceptance.
## Camera/board rendering is untouched. Only deterministic menu and switch
## input events are generated; a separately named veteran profile is a fixture.
const SCENE = preload("res://scenes/main.tscn")
const FPS := 15
const WIDTH := 720
const HEIGHT := 1280
const OUT := "res://build/screen-audit"
var ui
var game
var headless := false
var failed := false
var run_attempt := -1
var captures: Array[String] = []

func _initialize() -> void:
    _capture.call_deferred()

func _capture() -> void:
    headless = DisplayServer.get_name().to_lower() == "headless"
    root.content_scale_size = Vector2i(WIDTH,HEIGHT)
    root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
    root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
    if headless:
        print("AUDIT_HEADLESS: state and key-event logic only; no pixels or PNGs")
    else:
        # Project desktop overrides are 360×640; command-line --resolution
        # alone did not override those in the successful MovieMaker CI log.
        # Resize the actual window before instantiating the UI. Never upscale
        # a 360×640 image and call it a real 720×1280 screenshot.
        root.size = Vector2i(WIDTH,HEIGHT)
        for _i in range(FPS*2):
            await process_frame
            await RenderingServer.frame_post_draw
            if root.size == Vector2i(WIDTH,HEIGHT) and root.get_texture().get_width() == WIDTH and root.get_texture().get_height() == HEIGHT:
                break
        if root.size != Vector2i(WIDTH,HEIGHT) or root.get_texture().get_width() != WIDTH or root.get_texture().get_height() != HEIGHT:
            _fail("Requested window and actual viewport did not become 720×1280 (window=%s, viewport=%s)" % [str(root.size),str(root.get_texture().get_size())])
            return
        print("AUDIT_VIEWPORT: window=%s viewport=%s" % [str(root.size),str(root.get_texture().get_size())])
        var err := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
        if err != OK:
            _fail("Cannot create screenshot directory")
            return
    if not await _start_run(0):
        return
    if not await _novice():
        return
    if not await _start_run(20):
        return
    if not await _veteran():
        return
    if captures.size() != 10:
        _fail("Expected ten screenshots, got %d" % captures.size())
        return
    print("AUDIT_OK: %d captures %s; clean viewport=%s" % [captures.size(),str(captures),str(not headless)])
    quit()

func _start_run(completed_campaign: int) -> bool:
    if is_instance_valid(ui):
        ui.free()
        await process_frame
    seed(123)
    ui = SCENE.instantiate()
    if int(ui.progress_data.completed) != 0:
        return _fail("Use an isolated fresh profile for screenshots")
    if completed_campaign == 20:
        # This is intentionally a test fixture, NOT recorded campaign progress.
        # It never writes to the actual campaign save path and grants no live
        # run state, points, lives, destinations or rail unlocks.
        ui.campaign_path = "user://design_audit_fixture_campaign.json"
        ui.progress_data = {"unlocked": 20, "completed": 20, "best": {}}
        print("AUDIT_PROFILE_FIXTURE: completed_campaign=20 (synthetic eligibility; no playthrough claim)")
    else:
        print("AUDIT_PROFILE: completed_campaign=0 (fresh profile)")
    root.add_child(ui)
    ui.audio.enabled = false
    await process_frame
    if not await _menu_click("challenges","challenges"):
        return false
    if not await _menu_click("endless","playing"):
        return false
    game = ui.game
    run_attempt = ui.attempt_id
    if ui.play_mode != "endless" or not game.is_endless() or int(game.config.get("campaign_completed",-1)) != completed_campaign:
        return _fail("Real menu did not start an endless run with expected profile eligibility")
    print("AUDIT_RUN: seed=%d campaign_completed=%d attempt=%d" % [ui.challenge_seed,completed_campaign,run_attempt])
    return true

func _menu_click(action: String, expected: String) -> bool:
    await process_frame
    if action not in ui.buttons:
        return _fail("Missing menu control " + action)
    if headless:
        # No OS mouse coordinates with Godot's dummy headless display. Only
        # menu action changes; actual routing still uses keyboard InputEvents.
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
    for _i in range(FPS*2):
        if ui.mode == expected:
            return true
        await process_frame
    return _fail("Expected menu screen " + expected + ", got " + ui.mode)

func _key(code: Key) -> void:
    for pressed in [true,false]:
        var event := InputEventKey.new()
        event.keycode = code
        event.physical_keycode = code
        event.pressed = pressed
        root.push_input(event,true)

func _live() -> bool:
    if failed:
        return false
    if ui.mode != "playing" or ui.attempt_id != run_attempt or game.finished or game.won or game.mistakes != 0:
        return _fail("Real attempt interrupted at %.2fs: screen=%s mistakes=%d reason=%s" % [game.elapsed,ui.mode,game.mistakes,game.failure_reason])
    return true

func _choose(fork: String, direction: int) -> bool:
    if fork not in game.active_switch_ids():
        return _fail("Attempted to operate a hidden switch " + fork)
    if game.switches[fork] != direction:
        var i: int = game.switch_ids().find(fork)
        if i < 0 or i > 6:
            return _fail("Invalid key index for " + fork)
        _key(KEY_1 + i)
        if game.switches[fork] != direction:
            return _fail("Actual key event did not move " + fork)
    return true

# Compare the visual arrow animation to the route followed by the live model.
func _choice_is(fork: String, direction: int) -> bool:
    if game.switches[fork] != direction or fork not in ui.board.visible_switch_ids():
        return false
    return absf(wrapf(float(ui.board.angles[fork])-ui.board._direction(fork),-PI,PI)) <= 0.08

func _settle_choice(fork: String, direction: int) -> bool:
    if not _choose(fork,direction):
        return false
    for _i in range(12):
        if _choice_is(fork,direction):
            return true
        if not _route_all(fork,false):
            return false
        await process_frame
        if not _live():
            return false
    return _fail("Visual arrow failed to settle " + fork)

func _route_all(skip: String = "", stamp := true) -> bool:
    if not _live():
        return false
    var leading := {}
    # Use the visible destination signs and nearest approaching train at each
    # active fork, not a hidden target or modified schedule.
    for train: Dictionary in game.trains:
        var fork: String = train.to
        if fork == skip or fork not in game.active_switch_ids():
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
    if stamp and game.pending_mail() >= 0:
        _key(KEY_F)
    return true

func _shot(name: String, verify: Callable) -> bool:
    # Let queued canvas redraws and arrow animations actually reach a rendered
    # frame. No composed illustrations, overlays or synthesized screenshots.
    await process_frame
    if not headless:
        await RenderingServer.frame_post_draw
    if not _live() or not verify.call():
        return _fail("Capture state did not remain true through the displayed frame: " + name)
    if not headless:
        var image: Image = root.get_texture().get_image()
        if image == null or image.is_empty() or image.get_width() != WIDTH or image.get_height() != HEIGHT:
            return _fail("Viewport screenshot did not have real 720×1280 pixels: " + name)
        if image.save_png(OUT + "/" + name + ".png") != OK:
            return _fail("Failed saving viewport PNG: " + name)
    captures.append(name)
    print("AUDIT_SHOT name=%s stage=%d t=%.2f camera=%.3f warning=%s switch_1=%d switch_2=%d mail=%d fixture=%d" % [
        name,game.network_stage(),game.elapsed,ui.board.scale.x,game.warning_entry(),
        game.switches.J1,game.switches.J2,game.pending_mail(),int(game.config.campaign_completed)
    ])
    return true

func _novice() -> bool:
    # Before the first train, both fork choices are safe to display within
    # the active warning interval. Just after departure, repeat in idle mode.
    for phase in ["active","idle"]:
        if phase == "idle":
            for _i in range(FPS*3):
                if game.warning_entry().is_empty():
                    break
                if not _route_all():
                    return false
                await process_frame
        var expected_warning: String = "SPAWN" if phase == "active" else ""
        for direction in [0,1]:
            if not await _settle_choice("J2",direction):
                return false
            var name := "novice-stage1-%s-%s" % ["left" if direction == 0 else "right","warning" if phase == "active" else "idle"]
            if not await _shot(name,func():
                return game.network_stage() == 1 and game.warning_entry() == expected_warning and _choice_is("J2",direction)
            ):
                return false
    # Reach stage two by ordinary dispatch. Sample both J1 orientations only
    # while no train is approaching J1, avoiding a forced error for the photo.
    var ready := false
    for _i in range(FPS*60):
        if not _route_all():
            return false
        if game.network_stage() == 2 and absf(ui.board.scale.x-0.985) < 0.002 and not _near("J1"):
            ready = true
            break
        await process_frame
    if not ready:
        return _fail("Could not reach a safe stage-two sampling window")
    for direction in [0,1]:
        if not await _settle_choice("J1",direction):
            return false
        if not await _shot("novice-stage2-%s" % ("left" if direction == 0 else "right"),func():
            return game.network_stage() == 2 and _choice_is("J1",direction) and "J3" not in ui.board.visible_switch_ids()
        ):
            return false
    print("AUDIT_NOVICE: both directions and warning states captured on one real run; stages 1–2")
    return true

func _near(fork: String) -> bool:
    for train in game.trains:
        if train.to == fork:
            var eta: float = game.tracks[game.edge(train)].length*(1.0-float(train.progress))/float(train.speed)
            if eta < 1.0:
                return true
    return false

func _lead_to(fork: String) -> Dictionary:
    var lead := {}
    var closest := -1.0
    for train in game.trains:
        if train.to == fork and float(train.progress) > closest:
            lead = train
            closest = float(train.progress)
    return lead

func _spring_ready() -> bool:
    var lead := _lead_to("J1")
    return not lead.is_empty() and bool(lead.get("spring",false)) and game.switches.J1 == 1 and _choice_is("J1",1) and float(lead.progress) < 0.84 and float(lead.progress) > 0.15 and "spring" in game.endless_mechanics()

func _transfer_visible(id: int) -> bool:
    for train in game.trains:
        if int(train.id) == id and game.destinations(train).size() == 2 and float(train.progress) < 0.85 and float(train.progress) > 0.1:
            return true
    return false

func _veteran() -> bool:
    var spring_shot := false
    var spring_reset := false
    var spring_id := -1
    var transfer_shot := false
    var mail_shot := false
    var mail_stamped := false
    var all_stations_shot := false
    for _i in range(FPS*520):
        if not _live():
            return false
        # Observe the actual automatic return before any next key event.
        if spring_id >= 0 and not spring_reset:
            for train in game.trains:
                if int(train.id) == spring_id and train.to != "J1":
                    if game.switches.J1 != 0:
                        return _fail("Spring train did not return the switch to its left default after crossing")
                    spring_reset = true
                    print("AUDIT_SPRING_RESET: train=%d t=%.2f J1=%d" % [spring_id,game.elapsed,game.switches.J1])
                    break
        if not _route_all("",mail_shot):
            return false
        if not spring_shot and _spring_ready():
            spring_id = int(_lead_to("J1").id)
            if not await _shot("veteran-fixture20-spring-active",func(): return _spring_ready()):
                return false
            spring_shot = true
        if not transfer_shot and "transfer" in game.endless_mechanics():
            var id := -1
            for train in game.trains:
                if _transfer_visible(int(train.id)):
                    id = int(train.id)
                    break
            if id >= 0:
                if not await _shot("veteran-fixture20-transfer-signs",func(): return _transfer_visible(id)):
                    return false
                transfer_shot = true
        if not mail_shot and game.pending_mail() >= 0:
            var id: int = game.pending_mail()
            ui._sync_board_buttons()
            if "stamp_%d" % id not in ui.buttons:
                return _fail("Mail is available but its real interface button is absent")
            if not await _shot("veteran-fixture20-mail-button",func(): return game.pending_mail() == id and "stamp_%d" % id in ui.buttons):
                return false
            mail_shot = true
            _key(KEY_F)
            if game.pending_mail() == id:
                return _fail("Real F key did not stamp pending mail")
            mail_stamped = true
            print("AUDIT_MAIL_STAMP: train=%d t=%.2f" % [id,game.elapsed])
        if game.network_stage() == 9 and game.delivered >= 120 and absf(ui.board.scale.x-0.88) < 0.002 and spring_shot and spring_reset and transfer_shot and mail_shot and mail_stamped and game.mail_count > 0:
            if not await _shot("veteran-fixture20-full-network",func():
                return game.active_station_ids().size() == 8 and game.active_switch_ids().size() == 7 and game.active_entry_ids().size() == 3 and absf(ui.board.scale.x-0.88) < 0.002
            ):
                return false
            all_stations_shot = true
            break
        await process_frame
    if not all_stations_shot:
        return _fail("Veteran fixture did not cover all requested mechanics/network: spring=%s reset=%s transfer=%s mail=%s stamped=%s delivered=%d mail_count=%d" % [
            spring_shot,spring_reset,transfer_shot,mail_shot,mail_stamped,game.delivered,game.mail_count
        ])
    print("AUDIT_VETERAN_FIXTURE: %d deliveries, %d stamped letters, one attempt, 8 stations/7 switches/3 entries; no campaign playthrough" % [game.delivered,game.mail_count])
    return true

func _fail(reason: String) -> bool:
    if not failed:
        failed = true
        push_error("AUDIT_FAIL: " + reason)
        quit(1)
    return false
