extends SceneTree
# Uses the real scene, rolling traffic and renderer geometry helpers.
const Main = preload("res://scenes/main.tscn")
var checks := 0
var failures := 0

func expect(ok: bool, message: String) -> void:
    checks += 1
    if not ok:
        failures += 1
        push_error(message)

func _initialize() -> void:
    run.call_deferred()

func run() -> void:
    var ui = Main.instantiate()
    root.add_child(ui)
    ui.set_process(false)
    ui.audio.enabled = false
    if not ui.board.has_method("visible_track_ids"):
        expect(false, "board filters unrevealed tracks")
        ui.free()
        quit(1)
        return
    ui._start_challenge("endless", 17931)
    var g = ui.game
    var prev_stage := 0
    var saw_zoom := false
    for _step in range(25000):
        if ui.mode != "playing":
            break
        if g.network_stage() != prev_stage:
            prev_stage = g.network_stage()
            verify_geometry(ui,prev_stage)
            if prev_stage == 5:
                # Observe animation before and after the network settles.
                var before: float = ui.board.scale.x
                for _i in range(20):
                    ui.board.update_board(0.1)
                    verify_touch_centers(ui)
                expect(ui.board.scale.x < before and absf(ui.board.scale.x - 0.94) < 0.002, "full network smoothly zooms from original scale")
                saw_zoom = true
                break
        for t in g.trains:
            var id: String = t.to
            if id not in g.active_switch_ids():
                continue
            var desired: int = (0 if g.routes.J2.has(t.target) else 1) if id == "J1" else g.routes[id].find(t.target)
            if desired >= 0 and g.switches[id] != desired:
                ui._act(id)
        ui._process(0.04)
    expect(saw_zoom and not g.finished and ui.mode == "playing", "real continuous play reaches every expansion without a result screen")
    ui._start_level(1)
    expect(is_equal_approx(ui.board.scale.x,1.0) and ui.board.visible_track_ids().size() == ui.game.tracks.size(), "campaign uses original scale and all existing tracks")
    ui.free()
    await process_frame
    print("Network layout: %d checks, %d failures" % [checks,failures])
    quit(1 if failures else 0)

func verify_geometry(ui, stage: int) -> void:
    var g = ui.game
    expect(ui.board.visible_track_ids() == g.active_track_ids(), "stage %d renderer tracks follow authoritative unlocks" % stage)
    expect(ui.board.visible_station_ids() == g.active_station_ids(), "stage %d renderer stations follow unlocks" % stage)
    expect(ui.board.visible_entry_ids() == g.active_entry_ids(), "stage %d renderer entrances follow unlocks" % stage)
    expect(ui.board.visible_switch_ids() == g.active_switch_ids(), "stage %d renderer controls follow unlocks" % stage)
    verify_touch_centers(ui)
    # Dispatch an ordinary GUI click at the projected center during the same
    # frame as a map reveal; the route must change, and can be restored.
    for id in g.SWITCH_IDS:
        var old: int = g.switches[id]
        if id not in g.active_switch_ids():
            ui._act(id)
            expect(g.switches[id] == old, "locked keyboard control cannot alter the fixed route")
            continue
        var event := InputEventMouseButton.new()
        event.button_index = MOUSE_BUTTON_LEFT
        event.pressed = true
        event.position = ui.board.get_transform() * ui.board.positions[id]
        ui._gui_input(event)
        expect(g.switches[id] != old, "touch at visible switch changes route")
        ui._act(id)
        expect(g.switches[id] == old, "touch route can be restored")
    # Portrait width 320px and wide landscape use the same normalized board
    # mapping. Use the actual world transform, not a second hand-written one.
    for extra in [0.0,563.0]:
        ui.board.layout(extra)
        verify_touch_centers(ui)
        for id in g.active_switch_ids():
            var center: Vector2 = ui.board.project_point(ui.board.positions[id])
            expect(center.x >= -extra + 55 and center.x <= 720 + extra - 55, "visible switch inside viewport")
            expect(center.y >= 260 and center.y <= 1010, "visible switch clear of HUD")
    ui.board.layout(ui.spread)

func verify_touch_centers(ui) -> void:
    ui._sync_board_buttons()
    for id in ui.game.SWITCH_IDS:
        var visible: bool = id in ui.game.active_switch_ids()
        expect(ui.buttons.has(id) == visible, "no phantom switch hotspot: " + id)
        if visible:
            var rect: Rect2 = ui.buttons[id]
            var actual: Vector2 = ui.board.get_transform() * ui.board.positions[id] - ui.board.position
            expect(rect.get_center().distance_to(actual) < 0.01, "hit center and visible switch coincide: " + id)
            expect(rect.size.x * 320.0/720.0 >= 44.0, "tap target meets 44px at a 320px viewport")
