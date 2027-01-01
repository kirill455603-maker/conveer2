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
    ui.progress_data.completed = 20
    ui._start_challenge("endless", 17931)
    var g = ui.game
    var prev_stage := 0
    var saw_zoom := false
    for _step in range(40000):
        if ui.mode != "playing":
            break
        if g.network_stage() != prev_stage:
            prev_stage = g.network_stage()
            verify_geometry(ui,prev_stage)
            if prev_stage == 9:
                # Observe animation before and after the network settles.
                var before: float = ui.board.scale.x
                for _i in range(20):
                    ui.board.update_board(0.1)
                    verify_touch_centers(ui)
                expect(ui.board.scale.x < before and absf(ui.board.scale.x - 0.88) < 0.002, "full network smoothly zooms from original scale")
                verify_viewports(ui)
                expect(g.endless_mechanics().size() == 6, "experienced profile can use all six rules")
                saw_zoom = true
                break
        for t in g.trains:
            var id: String = t.to
            if id not in g.active_switch_ids():
                continue
            var desired: int = g.routes[id].find(g.child_for_target(id,t.target))
            if desired >= 0 and g.switches[id] != desired:
                ui._act(id)
        ui._process(0.04)
    expect(saw_zoom and not g.finished and ui.mode == "playing", "real continuous play reaches every expansion without a result screen")
    verify_fixed_branch_colors(ui)
    ui.progress_data.completed = 0
    ui._start_challenge("endless", 17931)
    expect(g.endless_mechanics().is_empty(), "fresh campaign player begins without special rules")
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
    verify_track_paint(ui, stage)
    verify_touch_centers(ui)
    # Dispatch an ordinary GUI click at the projected center during the same
    # frame as a map reveal; the route must change, and can be restored.
    for id in g.switch_ids():
        var old: int = g.switches[id]
        var key := InputEventKey.new()
        key.pressed = true
        key.keycode = KEY_1 + g.switch_ids().find(id)
        if id not in g.active_switch_ids():
            ui._input(key)
            expect(g.switches[id] == old, "locked keyboard control cannot alter the fixed route")
            continue
        var event := InputEventMouseButton.new()
        event.button_index = MOUSE_BUTTON_LEFT
        event.pressed = true
        event.position = ui.board.get_transform() * ui.board.positions[id]
        ui._gui_input(event)
        expect(g.switches[id] != old, "touch at visible switch changes route")
        ui._input(key)
        expect(g.switches[id] == old, "touch route can be restored by keyboard")
    verify_viewports(ui)

func verify_viewports(ui) -> void:
    var g = ui.game
    for px in [Vector2(320,568),Vector2(393,659),Vector2(800,600),Vector2(1366,768)]:
        var factor := minf(px.x / 720.0, px.y / 1280.0)
        var extent: Vector2 = px / factor
        var extra := clampf((extent.x - 720.0) * 0.5, 0.0, 563.0)
        ui.board.layout(extra)
        verify_touch_centers(ui)
        var active: Array[String] = g.active_switch_ids()
        for i in range(active.size()):
            var id: String = active[i]
            var rect: Rect2 = ui.buttons[id]
            expect(rect.size.x * factor >= 44.0, "44 px switch at %s: %s" % [str(px),id])
            expect(rect.position.x >= -extra and rect.end.x <= 720+extra and rect.position.y>=260 and rect.end.y<=1010,"controls within board")
            for j in range(i+1,active.size()):
                expect(not rect.intersects(ui.buttons[active[j]]),"no overlapping fork hit targets")
            expect(not rect.intersects(ui.board.hit_rect(ui.board.mail_position())),"no overlap with mail control")
        for station in g.active_station_ids():
            var center: Vector2 = ui.board.project_point(ui.board.positions[station])
            var r: float = 43.0 * ui.board.scale.x
            expect(center.x-r >= -extra and center.x+r <= 720+extra,"station symbol fully within visible width")
            expect(center.y-r >= 250 and center.y+r <= 1010,"station symbol clear of HUD")
    ui.board.layout(ui.spread)

func verify_touch_centers(ui) -> void:
    ui._sync_board_buttons()
    for id in ui.game.switch_ids():
        var visible: bool = id in ui.game.active_switch_ids()
        expect(ui.buttons.has(id) == visible, "no phantom switch hotspot: " + id)
        if visible:
            var rect: Rect2 = ui.buttons[id]
            var actual: Vector2 = ui.board.get_transform() * ui.board.positions[id] - ui.board.position
            expect(rect.get_center().distance_to(actual) < 0.01, "hit center and visible switch coincide: " + id)
            expect(rect.size.x * 320.0/720.0 >= 44.0, "tap target meets 44px at a 320px viewport")

# These draw runs are consumed directly by Board._draw: a fixed junction is
# a continuous terminal-colored path, not two disconnected painted edges.
func verify_track_paint(ui, stage: int) -> void:
    if not ui.board.has_method("visible_track_runs"):
        expect(false, "renderer must join station path over a fixed junction")
        return
    var g = ui.game
    var board = ui.board
    var coverage := {}
    for run in board.visible_track_runs():
        for segment in run.segments:
            coverage[segment] = int(coverage.get(segment,0))+1
        for node in run.segments.slice(0,-1):
            expect(node not in g.active_switch_ids(), "no active switch concealed by rail paint")
            expect(run.points.count(board.positions[node])==1,"one point at fixed junction")
        if run.segments.size()>1 and run.segments.back() in g.active_station_ids():
            expect(run.color == board.TINT[run.segments.back()] and not run.gap,"continuous terminal paint")
    for track in g.active_track_ids():
        if track not in g.active_entry_ids():
            expect(coverage.get(track,0)==1,"each visible track drawn once")
    if stage == 2:
        var terminal: String = g.config.order[2]
        var original: int = g.switches.J1
        for direction in [0,1]:
            if g.switches.J1 != direction:
                ui._act("J1")
            var joined := {}
            for run in board.visible_track_runs():
                if run.segments.back() == terminal and run.source == "J1":
                    joined = run
            expect(not joined.is_empty(), "stage 2 keeps the new branch visible")
            if joined.is_empty():
                continue
            expect(joined.segments.size() >= 2, "fixed segments are one paint run")
            expect(joined.points[0] == board.positions.J1 and joined.points[-1] == board.positions[terminal], "continuous color covers the entire path")
            expect(joined.color == board.TINT[terminal], "whole uninterrupted branch uses its actual station color")
            expect(joined.active == (direction == 1) and joined.width == (18 if direction == 1 else 13), "arrow selection still visible by track weight")
            expect(not joined.gap, "inactive fixed branch must not erase a piece of color")
        if g.switches.J1 != original:
            ui._act("J1")
    if stage == 9:
        expect(g.active_station_ids().size() == 8 and g.active_switch_ids().size() == 7,"all extra markers visible")
        var symbols := {}
        var tints := {}
        for id in g.active_station_ids():
            expect(board.SYMBOL.has(id) and board.TINT.has(id),"registered symbol and tint")
            symbols[board.SYMBOL[id]] = true
            tints[board.TINT[id]] = true
        expect(symbols.size() == 8 and tints.size() == 8,"eight unique shapes and colors")

# Seeds cover each actual station in the new single-route branch, including
# RED as reported by the player. Reach the unlock through normal play.
func verify_fixed_branch_colors(ui) -> void:
    var colors: Array[String] = []
    for seed_value in [0,1,2,8]:
        ui._start_challenge("endless",seed_value)
        var g = ui.game
        for _step in range(5000):
            if g.network_stage() == 2 or ui.mode != "playing":
                break
            for t in g.trains:
                var id: String = t.to
                if id not in g.active_switch_ids():
                    continue
                var desired: int = g.routes[id].find(g.child_for_target(id,t.target))
                if desired >= 0 and g.switches[id] != desired:
                    ui._act(id)
            ui._process(0.04)
        expect(g.network_stage() == 2 and ui.mode == "playing", "actual seed %d reveals third station" % seed_value)
        if g.network_stage() != 2:
            continue
        colors.append(g.config.order[2])
        expect(not ("J3" in ui.board.visible_switch_ids()), "unopened junction has no visible marker")
        verify_track_paint(ui,2)
    for station in ["RED","BLUE","YELLOW","GREEN"]:
        expect(station in colors, "single route regression covers " + station)
