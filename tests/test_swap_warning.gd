extends SceneTree
# The warning is a projection of actual processing, never a timer or a new rule.
const Main = preload("res://scenes/main.tscn")
const RailGame = preload("res://scripts/rail_game.gd")
const Levels = preload("res://scripts/levels.gd")
var checks := 0
var failures := 0
var memory := {}

func expect(ok: bool, message: String) -> void:
    checks += 1
    if not ok:
        failures += 1
        push_error(message)

func _initialize() -> void:
    run.call_deferred()

func route(game) -> void:
    if game.signal_entry() != "" and game.green != game.oncoming.is_empty():
        game.toggle_signal()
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
            game.toggle_switch(id)
    var mail: int = game.pending_mail()
    if mail >= 0:
        game.stamp_mail(mail)

func run() -> void:
    var ui = Main.instantiate()
    root.add_child(ui)
    ui.set_anchors_preset(Control.PRESET_TOP_LEFT)
    ui.set_process(false)
    ui.audio.enabled = false
    var g = ui.game
    # Red phase: fails as assertion, rather than parser/missing method error.
    var has_warning: bool = g.has_method("swap_warning_remaining") and g.has_method("swap_warning_pairs")
    expect(has_warning,"model exposes pre-exchange warning based on processed trains")
    expect(ui.has_method("_swap_warning_text") and ui.has_method("_swap_warning_rect") and ui.has_method("_swap_warning_hint_pos"),"UI has independent warning banner layout")
    expect(ui.board.has_method("swap_warning_marker"),"station renderer exposes pair marker identity and geometry")
    if failures > 0:
        ui.free()
        print("Swap warning: %d checks, %d failures" % [checks,failures])
        quit(1)
        return
    for level in range(1,Levels.MAX_LEVELS+1):
        g.reset(level)
        ui.board.reset()
        ui.mode = "playing"
        expect(g.swap_warning_remaining() == -1,"hidden initially: level %d" % level)
        if not g.config.swap:
            g.processed = Levels.SWAP_AFTER - 1
            expect(g.swap_warning_remaining() == -1 and g.swap_warning_pairs().is_empty(),"non-swap level %d never warns" % level)
            expect(ui._swap_warning_text().is_empty(),"non-swap banner hidden")
            continue
        var order: Array = g.config.order.duplicate()
        var expected := [[order[0],order[3]],[order[1],order[2]]]
        memory.clear()
        var saw := {}
        for step in range(18000):
            var remaining: int = g.swap_warning_remaining()
            if g.swapped:
                expect(g.processed == Levels.SWAP_AFTER and g.trains.is_empty(),"original exchange trigger unchanged: level %d" % level)
                expect(g.swap_warning_remaining() == -1 and g.swap_warning_pairs().is_empty(),"warning immediately clears after real exchange")
                expect(ui._swap_warning_text().is_empty(),"banner clears after actual exchange")
                expect(ui.board.swap_warning_marker(order[0]).is_empty(),"no stale pair marker")
                break
            if g.finished:
                break
            if remaining >= 1:
                if not saw.has(remaining):
                    saw[remaining] = true
                    expect(g.swap_warning_pairs() == expected,"actual reversal has exact two station pairs")
                    expect(ui._swap_warning_text() == "До обмена станций: %d %s" % [remaining,"рейс" if remaining == 1 else "рейса"],"text matches remaining processed trains")
                    verify_layout(ui)
                    if remaining == 3:
                        var before: int = g.processed
                        var before_elapsed: float = g.elapsed
                        expect(g.use_hold(),"stop-time can be used during warning")
                        for _i in range(5):
                            g.advance(0.1)
                        expect(g.processed == before and g.elapsed == before_elapsed and g.swap_warning_remaining()==remaining,"stop-time preserves warning and actual progress")
                        ui.mode = "paused"
                        expect(ui._swap_warning_text().is_empty(),"pause hides playing-only HUD")
                        ui.mode = "playing"
                        expect(not ui._swap_warning_text().is_empty(),"resume restores warning")
                expect(remaining == Levels.SWAP_AFTER-g.processed,"count follows processed not elapsed")
            elif g.processed < 6:
                expect(g.swap_warning_remaining() == -1,"no premature warning")
            route(g)
            g.advance(0.05)
        expect(saw.has(3) and saw.has(2) and saw.has(1) and g.swapped and g.mistakes==0, "real level %d reaches all 3 warning steps and swaps without mistakes" % level)
        print("Warning real run level=%d: processed=%d, delivered=%d, swapped=%s" % [level,g.processed,g.delivered,str(g.swapped)])
        g.reset(level)
        ui.board.reset()
        expect(g.swap_warning_remaining()==-1 and ui._swap_warning_text().is_empty(),"restart hides warning")
    # Verify an actual missed gate after six processed trains of a real swap
    # level: the remaining count follows processed, not delivered.
    g.reset(39)
    ui.board.reset()
    memory.clear()
    var target_index := -1
    var missed := false
    for _i in range(18000):
        if g.finished or g.swapped:
            break
        if target_index < 0 and g.processed >= 6 and g.signal_entry() != "":
            target_index = g.next_spawn
        route(g)
        if target_index == g.next_spawn and g.signal_entry() != "" and g.green:
            g.toggle_signal()
        g.advance(0.05)
        if g.mistakes == 1:
            missed = true
            expect(g.processed > g.delivered,"miss counts as processed rather than delivered")
            if g.processed < Levels.SWAP_AFTER:
                expect(g.swap_warning_remaining() == Levels.SWAP_AFTER-g.processed,"warning counts missed gate truthfully")
            break
    expect(missed,"real red gate expires during swap approach")
    # Boundary projection: a waiting state is displayed only if game is truly
    # unswapped after nine, never by inventing a countdown in ordinary run.
    g.reset(40)
    ui.board.reset()
    g.processed = Levels.SWAP_AFTER
    expect(g.swap_warning_remaining()==0 and ui._swap_warning_text()=="Обмен станций: ждём свободные пути","pending projection at actual unswapped boundary")
    g.finished = true
    g.won = false
    g.fatal_id = 8
    g.mistakes = g.lives
    expect(g.swap_warning_remaining()==-1 and g.swap_warning_pairs().is_empty() and ui._swap_warning_text().is_empty(),"finished attempt clears banner and pairs")
    expect(g.revive(),"real recovery API resumes noncollision loss")
    expect(g.swap_warning_remaining()==0 and not ui._swap_warning_text().is_empty(),"recover restores true pending state")
    g.reset_endless(1279,40)
    ui.board.reset()
    g.processed = 8
    expect(g.swap_warning_remaining()==-1 and ui._swap_warning_text().is_empty(),"endless does not promise a nonexistent exchange")
    ui.free()
    await process_frame
    print("Swap warning: %d checks, %d failures" % [checks,failures])
    quit(1 if failures else 0)

func verify_layout(ui) -> void:
    for px: Vector2 in [Vector2(320,568),Vector2(393,852),Vector2(800,600),Vector2(1366,768)]:
        var factor := minf(px.x / 720.0, px.y / 1280.0)
        var extent := px / factor
        ui.size = extent
        ui._layout()
        var warning: Rect2 = ui._swap_warning_rect()
        var hint: Vector2 = ui._swap_warning_hint_pos()
        var global_warning := Rect2(warning.position+Vector2(0,ui.headroom),warning.size)
        expect(warning.position.x >= -ui.spread and warning.end.x <= 720+ui.spread,"warning lies inside field")
        expect(warning.end.y+2 < hint.y-17,"warning does not obscure original signal / hint row")
        expect(hint.y+17 <= 1108 or ui.spread >= 350,"hint does not overlap narrow hold/queue")
        var seen := {}
        for pair: Array in ui.game.swap_warning_pairs():
            var previous := ""
            for id: String in pair:
                var marker: Dictionary = ui.board.swap_warning_marker(id)
                expect(not marker.is_empty(),"affected station marker exists")
                if marker.is_empty():
                    continue
                var badge: Rect2 = marker.badge_rect
                expect(badge.position.x >= -ui.spread and badge.end.x <= 720+ui.spread,"pair badge within viewport")
                expect(badge.position.y >= 240,"pair badge below HUD progress")
                expect(marker.label != "" and (previous == "" or marker.label == previous),"pair has matching non-colour label")
                previous = marker.label
                seen[marker.label] = true
            # A source station is always in exactly one pair.
        expect(seen.size() == 2,"reversal pairs distinguishable without colour")
        for entry in ui.board.visible_entry_ids():
            var p: Vector2 = ui.board.project_point(ui.board.positions[entry])
            # Entrance warning and signal markers retain their full space.
            expect(not global_warning.intersects(Rect2(p-Vector2(66,66),Vector2(132,132))),"banner clears entrance warning pulse")
            if entry == ui.game.signal_entry():
                var signal_rect: Rect2 = ui.board.hit_rect(ui.board.light_position(entry),58)
                expect(not global_warning.intersects(signal_rect),"banner clears live traffic light hit target")
    ui.size = Vector2(720,1280)
    ui._layout()
