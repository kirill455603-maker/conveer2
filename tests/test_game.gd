extends SceneTree
## Deterministic gameplay smoke tests. Run with godot --headless --path . -s res://tests/test_game.gd
const RailGame = preload("res://scripts/rail_game.gd")
const LevelData = preload("res://scripts/levels.gd")
const SaveGame = preload("res://scripts/save_game.gd")
const Depot = preload("res://scripts/depot.gd")
const PlayStats = preload("res://scripts/play_stats.gd")
const STATS_SAVE := "user://test_shift_stats.cfg"
const DEPOT_SAVE := "user://test_depot.cfg"
const TEST_SAVE := "user://rail_progress_test.json"
var min_gap := INF
var checks: int = 0
var failures: int = 0

func _initialize() -> void:
    _run_tests.call_deferred()

func check(expression: bool, label: String) -> void:
    checks += 1
    if not expression:
        failures += 1
        push_error("FAIL: " + label)
    else:
        print("PASS: " + label)

func _run_tests() -> void:
    check(LevelData.build(1)["wave"].size() == 6, "First level has six trains")
    check(LevelData.build(1)["lives"] == 1, "First level teaches safe routes")
    check(LevelData.build(20)["wave"].size() == 18, "Level 20 has full traffic")
    check(LevelData.build(3).wave[2].kind == "express" and LevelData.build(2).wave[2].kind == "local", "Expresses unlock on shift 3")
    check(LevelData.build(5).wave[1].kind == "cargo" and LevelData.build(4).wave[1].kind == "local", "Cargo unlocks on shift 5")
    var game = RailGame.new(1)
    check(game.level_number == 1, "Game initialises")
    check(game.switches["J1"] == 0, "Starting main switch set")
    game.toggle_switch("J1")
    check(game.switches["J1"] == 1, "Switch toggles")
    game.toggle_switch("J1")
    check(game.use_hold(), "Time stop is available")
    var t: float = game.elapsed
    game.advance(0.1)
    check(is_equal_approx(game.elapsed, t), "Time stop freezes simulation")
    check(not game.use_hold() and game.holds == 1, "Cannot stack holds")
    game.toggle_switch("J1")
    check(game.switches.J1 == 1, "Points work while time is frozen")
    for step in range(24):
        game.advance(0.1)
    check(is_equal_approx(game.elapsed, 0.1), "Hold expires exactly and returns excess time")
    check(game.next_target() != "", "Next train is displayed")
    _dispatch(game)
    check(game.finished and game.won, "A planned level can be won")
    check(game.delivered == 6, "Every correct arrival recorded")
    check(game.stars() == 3, "Perfect game earns three stars")
    check(game.score > 600, "Combo improves score")
    var loser = RailGame.new(1)
    loser.switches["J1"] = 0
    loser.switches["J2"] = 1
    for frame in range(450):
        if loser.finished:
            break
        loser.advance(0.02)
    check(loser.finished and not loser.won, "Wrong destination fails level one")
    var crash = RailGame.new(4)
    crash.next_spawn = crash.wave.size()
    crash.trains.assign([
        {"id": 8, "from": "SPAWN", "to": "J1", "progress": 0.4, "target": "RED", "speed": 150.0, "kind": "local"},
        {"id": 9, "from": "SPAWN", "to": "J1", "progress": 0.45, "target": "BLUE", "speed": 150.0, "kind": "local"}
    ])
    crash.advance(0.01)
    check(crash.finished and not crash.won, "Collision is detected")
    for n in range(1, LevelData.MAX_LEVELS + 1):
        game.reset(n)
        var schedule: Array = game.wave.duplicate(true)
        _dispatch(game)
        print("Shift %02d | %.1f s | min gap %.2f s" % [n,game.elapsed,min_gap])
        check(min_gap >= RailGame.MIN_GAP - 0.0001, "Fork spacing on shift %d" % n)
        check(game.stars() == 3 and game.delivered == schedule.size(), "Perfect delivery on shift %d" % n)
        game.reset(n)
        check(game.wave == schedule and game.score == 0 and game.trains.is_empty(), "Repeatable shift %d" % n)
    _test_entrances()
    _test_mechanics()
    _test_depot()
    _test_ui()
    var prior: Dictionary = {"unlocked": 1, "best": {}, "completed": 0}
    var saved: Dictionary = SaveGame.record_result(prior, 1, 1000, 3, TEST_SAVE)
    check(int(saved["unlocked"]) == 2, "Winning unlocks next level")
    SaveGame.record_result(saved, 1, 800, 1, TEST_SAVE)
    var loaded: Dictionary = SaveGame.read_progress(TEST_SAVE)
    check(int(loaded["best"]["1"]["stars"]) == 3, "Stars survive save and load")
    check(int(loaded.best["1"].score) == 1000, "Replay keeps high score")
    for path in [TEST_SAVE,STATS_SAVE,DEPOT_SAVE]:
        DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
    print("RESULT: %d checks, %d failures" % [checks, failures])
    quit(1 if failures > 0 else 0)

# React only to visible information. Remember the sign before a tunnel.
# Reserve both switches when they are mechanically linked.
func _dispatch(game: RailGame, mail := false) -> void:
    min_gap = INF
    var last_crossing := {}
    var seen := {}
    var memory := {}
    for frame in range(4000):
        if game.finished:
            break
        if frame % 20 == 0:
            var reserved := []
            for train in game.trains:
                var id: String = train.to
                var key := str(train.id) + id
                if id in game.SWITCH_IDS and not seen.has(key):
                    seen[key] = true
                    var crossing: float = game.elapsed + (1.0 - train.progress) * game.tracks[game.edge(train)].length / train.speed
                    if last_crossing.has(id):
                        min_gap = minf(min_gap,crossing - last_crossing[id])
                    last_crossing[id] = crossing
                var stops := game.destinations(train)
                if stops.size() == 1:
                    memory[train.id] = stops[0]
                if not id in game.SWITCH_IDS or id in reserved:
                    continue
                reserved.append(id)
                var desired: int
                if id == "J1":
                    desired = 0 if stops[0] in game.routes.J2 else 1
                else:
                    if game.config.linked:
                        reserved.append_array(["J2","J3"])
                    desired = game.routes[id].find(memory[train.id])
                if game.switches[id] != desired:
                    game.toggle_switch(id)
            if mail and game.pending_mail() >= 0:
                var ticket := game.pending_mail()
                check(game.stamp_mail(ticket) and not game.stamp_mail(ticket),"Stamp exactly once")
        game.advance(0.02)

func _test_entrances() -> void:
    var game := RailGame.new(3)
    check(game.warning_entry() == "WEST", "First side departure is announced on its line")
    var eta := game.next_arrival_in()
    game.use_hold()
    game.advance(0.1)
    check(game.next_arrival_in() == eta and game.warning_entry() == "WEST", "Departure signal freezes with traffic")
    game.reset(3)
    for i in range(12):
        game.advance(0.1)
    check(game.trains[0].from == "WEST" and game.train_position(game.trains[0]).x < 140, "West train uses its approach")
    check(game.warning_entry() == "", "Signal clears between departures")
    var maps := {}
    for n in range(1,21):
        game.reset(n)
        maps[game.positions.J1] = true
        var entries := {}
        var valid := true
        for i in range(game.wave.size()):
            var spec := game.wave[i]
            var first: String = game.config.entries[spec.entry]
            entries[spec.entry] = true
            var line: RailGame.Route = game.tracks[spec.entry]
            valid = valid and line.at(0) == game.positions[spec.entry] and line.at(line.length).is_equal_approx(game.positions[first])
            if first != "J1":
                var left: bool = spec.target in game.routes.J2
                if game.config.swap and i >= LevelData.SWAP_AFTER:
                    left = not left
                valid = valid and not spec.transfer and first == ("J2" if left else "J3")
        check(valid and entries.size() == game.config.entries.size(),"All entrances active and connected on shift %d" % n)
    check(maps.size() == 5,"Five map geometries in the campaign")
    game.reset(20)
    check(game.config.tunnel and game.config.linked and game.config.direct and game.config.swap and game.config.reserve, "Final shift combines rules and bypasses")

func _test_mechanics() -> void:
    var game := RailGame.new(7)
    game.toggle_switch("J1")
    while game.trains.is_empty() or game.trains[0].to == "J1":
        game.advance(0.1)
    check(game.trains[0].to == "J3" and game.switches.J1 == 0, "Spring resets after routing")
    game.reset(9)
    while game.trains.is_empty() or game.trains[0].to == "J1":
        game.advance(0.1)
    check(game.destinations(game.trains[0]).is_empty(), "Hidden in tunnel")
    game.reset(11)
    check(game.holds == 1, "Reserve starts with one charge")
    _dispatch(game)
    check(game.holds == 2, "Charge earned and capped")
    game.reset(13)
    game.toggle_switch("J3")
    check(game.switches.J2 == 1 and game.switches.J3 == 0, "Linked switches mirror both ways")
    game.reset(15)
    for i in range(16):
        game.advance(0.1)
    check(game.destinations(game.trains[0]).size() == 2, "Transfer shows two possible stations")
    for i in range(10):
        game.advance(0.1)
    check(game.destinations(game.trains[0]).size() == 1, "Transfer resolves after first fork")
    game.reset(17)
    _dispatch(game)
    var base := game.score
    game.reset(17)
    check(not game.stamp_mail(-1), "Mail cannot be stamped in advance")
    _dispatch(game,true)
    check(game.mail_count == 4 and game.score == base+600, "Optional mail bonus doesn't gate stars")
    game.reset(19)
    var position: Vector2 = game.positions.RED
    _dispatch(game)
    check(game.swapped and game.positions.RED != position, "Map changes in second half")
    game.reset(19)
    check(not game.swapped and game.positions.RED == position, "Restart restores original stations")

func _test_depot() -> void:
    var depot := Depot.new(DEPOT_SAVE)
    depot.select("amber",11)
    check(depot.current(11) == "classic","Amber requires 12 stars")
    depot.select("amber",12)
    var loaded := Depot.new(DEPOT_SAVE)
    check(loaded.current(12) == "amber","Free livery persists")
    loaded.select("polar",60)
    loaded.buy()
    check(loaded.current(60) == "amber" and not loaded.busy,"No checkout or unlock without store")
    loaded.selected = "polar"
    check(loaded.current(60) == "classic","Skin preference cannot grant paid access")

func _test_ui() -> void:
    var ui = preload("res://scenes/main.tscn").instantiate()
    root.add_child(ui)
    ui.audio.enabled = false
    if FileAccess.file_exists(STATS_SAVE):
        DirAccess.remove_absolute(ProjectSettings.globalize_path(STATS_SAVE))
    ui.stats = PlayStats.new(STATS_SAVE)
    var starts := int(ui.stats.file.get_value("shift_01","starts",0))
    ui.progress_data = {"unlocked": 1, "best": {}, "completed": 0}
    ui._start_level(1)
    for i in range(120):
        ui._process(0.05)
    check(ui.board.guide == "J1", "Tutorial waits before the second train reaches switch 1")
    var t: float = ui.game.elapsed
    ui._act("hold")
    ui._process(0.1)
    check(ui.game.elapsed == t and ui.game.holds == 2, "Tutorial freezes without using a hold")
    ui._act("J1")
    ui._process(0.1)
    check(ui.game.elapsed > t and ui.game.switches.J1 == 1, "Guided tap resumes dispatch")
    ui._back()
    t = ui.game.elapsed
    ui._process(0.1)
    check(ui.mode == "paused" and ui.game.elapsed == t, "Pause freezes traffic")
    ui._act("primary")
    ui._act("retry")
    check(ui.mode == "playing" and ui.game.elapsed == 0 and ui.game.holds == 2, "Retry resets the shift")
    ui.board.layout(563)
    check(ui.board.positions.RED.x < 0 and ui.game.positions.RED.x == 90, "Wide layout leaves physics unchanged")
    check(PlayStats.new(STATS_SAVE).file.get_value("shift_01","starts") == starts+2,"Stats count starts, not resumes")
    ui.progress_data.unlocked = 20
    ui._start_level(2)
    for i in range(230):
        ui._process(0.05)
    check(ui.board.guide == "J2","Second tutorial teaches upper fork")
    ui._act("J2")
    check(ui.board.guide.is_empty(),"Second guide released")
    for n in range(3,21,2):
        ui._start_level(n)
        ui._process(0.1)
        check(ui.mode == "brief" and ui.game.elapsed == 0,"Untimed lesson on shift %d" % n)
        ui._act("primary")
        ui._act("retry")
        check(ui.mode == "playing","Retry skips lesson")
    ui.free()
