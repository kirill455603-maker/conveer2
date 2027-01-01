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
    var saw_warning := false
    var saw_idle := false
    for _step in range(40000):
        if ui.mode != "playing":
            break
        if g.network_stage() == 1:
            if not saw_warning and g.warning_entry() != "":
                verify_track_paint(ui,1)
                saw_warning = true
            if not saw_idle and g.warning_entry() == "" and g.elapsed > 0.1:
                verify_track_paint(ui,1)
                saw_idle = true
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
    expect(saw_warning and saw_idle,"fixed entrance paint verified during warning and idle")
    expect(saw_zoom and not g.finished and ui.mode == "playing", "real continuous play reaches every expansion without a result screen")
    verify_fixed_branch_colors(ui)
    ui.progress_data.completed = 0
    ui._start_challenge("endless", 17931)
    expect(g.endless_mechanics().is_empty(), "fresh campaign player begins without special rules")
    ui._start_level(1)
    expect(is_equal_approx(ui.board.scale.x,1.0) and ui.board.visible_track_ids().size() == ui.game.tracks.size(), "campaign uses original scale and all existing tracks")
    var campaign_gap := false
    for run in ui.board.visible_track_runs():
        if run.get("gap",false):
            campaign_gap = true
    expect(campaign_gap,"campaign retains original inactive-route style")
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
        verify_gap_for_source(ui,id)
        var before_angle: float = ui.board._direction(id)
        var event := InputEventMouseButton.new()
        event.button_index = MOUSE_BUTTON_LEFT
        event.pressed = true
        event.position = ui.board.get_transform() * ui.board.positions[id]
        ui._gui_input(event)
        expect(g.switches[id] != old, "touch at visible switch changes route")
        verify_gap_for_source(ui,id)
        var after_angle: float = ui.board._direction(id)
        expect(absf(angle_difference(before_angle,after_angle)) >= 0.9,"selected arrow rotates to a meaningfully distinct heading")
        expect(signf(cos(after_angle)) == signf(ui.board.positions[g.outbound(id)].x-ui.board.positions[id].x),"arrow points to chosen branch")
        ui._input(key)
        expect(g.switches[id] == old, "touch route can be restored by keyboard")
    verify_viewports(ui)

func verify_gap_for_source(ui,id: String) -> void:
    var board = ui.board
    var selected := {}
    var inactive := {}
    for run in board.visible_track_runs():
        if run.get("entry",false) or run.source != id:
            continue
        if run.active:
            selected = run
        else:
            inactive = run
    expect(not selected.is_empty() and not inactive.is_empty(),"real fork has selected and inactive run")
    if selected.is_empty() or inactive.is_empty():
        return
    expect(not selected.gap and inactive.gap,"only disconnected branch has a gap")
    expect(inactive.points[0].distance_to(board.positions[id])>=65.0,"gap extends visibly past marker")
    var min_distance := INF
    for i in range(1,selected.points.size()):
        var closest := Geometry2D.get_closest_point_to_segment(inactive.points[0],selected.points[i-1],selected.points[i])
        min_distance = minf(min_distance,closest.distance_to(inactive.points[0]))
    expect(min_distance>=20.0,"gap does not erase selected sibling")

func verify_viewports(ui) -> void:
    var g = ui.game
    for px in [Vector2(320,568),Vector2(393,659),Vector2(800,600),Vector2(1366,768)]:
        var factor := minf(px.x / 720.0, px.y / 1280.0)
        var extent: Vector2 = px / factor
        var extra := clampf((extent.x - 720.0) * 0.5, 0.0, 563.0)
        ui.board.layout(extra)
        verify_touch_centers(ui)
        var active: Array[String] = g.active_switch_ids()
        var label_boxes: Array[Rect2] = []
        for i in range(active.size()):
            var id: String = active[i]
            verify_gap_for_source(ui,id)
            var rect: Rect2 = ui.buttons[id]
            expect(rect.size.x * factor >= 44.0, "44 px switch at %s: %s" % [str(px),id])
            expect(rect.position.x >= -extra and rect.end.x <= 720+extra and rect.position.y>=260 and rect.end.y<=1010,"controls within board")
            for j in range(i+1,active.size()):
                expect(not rect.intersects(ui.buttons[active[j]]),"no overlapping fork hit targets")
            expect(not rect.intersects(ui.board.hit_rect(ui.board.mail_position())),"no overlap with mail control")
            if ui.board.has_method("switch_label_position"):
                var q: Vector2 = ui.board.project_point(ui.board.switch_label_position(id))
                var half: Vector2 = Vector2(15,14)*ui.board.scale.x
                var box := Rect2(q-half,half*2)
                for other in label_boxes:
                    expect(not box.intersects(other),"switch labels are separated")
                label_boxes.append(box)
                expect(box.position.x >= -extra and box.end.x <= 720+extra,"switch label inside field")
            else:
                expect(false,"switch label positions available for visual checks")
        for station in g.active_station_ids():
            var center: Vector2 = ui.board.project_point(ui.board.positions[station])
            var r: float = 43.0 * ui.board.scale.x
            expect(center.x-r >= -extra and center.x+r <= 720+extra,"station symbol fully within visible width")
            expect(center.y-r >= 250 and center.y+r <= 1010,"station symbol clear of HUD")
            if ui.board.has_method("arrival_label_position"):
                for age in [0.0,0.78]:
                    var q: Vector2 = ui.board.project_point(ui.board.arrival_label_position(station,age))
                    var half: Vector2 = Vector2(32,12)*ui.board.scale.x
                    expect(q.x-half.x >= -extra and q.x+half.x <= 720+extra and q.y-half.y >= 268,"arrival label stays within playfield")
                    # Closest point of score box to another station's center.
                    for other in g.active_station_ids():
                        if other == station:
                            continue
                        var c: Vector2 = ui.board.project_point(ui.board.positions[other])
                        var near := c.clamp(q-half,q+half)
                        expect(near.distance_to(c) >= r,"arrival label does not overlap another station")
            else:
                expect(false,"arrival label positions available for HUD overlap checks")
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
    var entry_run := {}
    for run in board.visible_track_runs():
        var should_gap: bool = not run.get("entry",false) and not run.active and run.source in g.active_switch_ids()
        expect(run.gap==should_gap,"gap only at unselected real fork")
        var distance: float = float(run.get("trim_start",0.0))
        expect(is_equal_approx(distance,76.0 if should_gap else 0.0),"only inactive real branch start trimmed")
        expect(run.points[0].distance_to(board.paths[run.segments[0]].at(distance)) < 0.01,"drawn points start at intended rail distance")
        expect(run.points[-1] == board.paths[run.segments.back()].points[-1],"trim preserves downstream endpoint")
        if run.get("entry",false) and run.source == "SPAWN":
            entry_run = run
        for segment in run.segments:
            coverage[segment] = int(coverage.get(segment,0))+1
        for node in run.segments.slice(0,-1):
            expect(node not in g.active_switch_ids(), "no active switch concealed by rail paint")
            expect(run.points.count(board.positions[node])==1,"one point at fixed junction")
        if run.segments.size()>1 and run.segments.back() in g.active_station_ids():
            var hue: Color = board.TINT[run.segments.back()]
            var expected_color: Color = hue if run.active else hue.lerp(board.PAPER,0.32)
            expect(run.tint == hue and run.color == expected_color,"uniform station tint along downstream rail")
    for track in g.active_track_ids():
        expect(coverage.get(track,0)==1,"each visible track including entries drawn once")
    if stage == 1:
        expect(not entry_run.is_empty(),"fixed SPAWN and J1 drawn in one entry run")
        if not entry_run.is_empty():
            expect(entry_run.segments == ["SPAWN","J2"],"single uninterrupted central entrance")
            expect(entry_run.points[0] == board.positions.SPAWN and entry_run.points[-1] == board.positions.J2 and entry_run.points.count(board.positions.J1)==1,"continuous centerline with one fixed join")
            expect(entry_run.color == board.INK and entry_run.width==16 and not entry_run.gap,"same neutral width/color during warning and idle")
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
            expect(joined.points[0].distance_to(board.paths[joined.segments[0]].at(0.0 if direction==1 else 76.0)) < 0.01 and joined.points[-1] == board.positions[terminal], "gap only near true arrow, continuous downstream")
            var hue: Color = board.TINT[terminal]
            expect(joined.color == (hue if direction==1 else hue.lerp(board.PAPER,0.32)), "whole downstream branch uses uniform station hue")
            expect(joined.active == (direction == 1) and joined.width == (18 if direction == 1 else 13), "arrow selection still visible by track weight")
            expect(joined.gap==(direction==0), "inactive branch gap only at true J1")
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
