extends SceneTree
## Deterministic gameplay smoke tests. Run with godot --headless --path . -s res://tests/test_game.gd
const RailGame = preload("res://scripts/rail_game.gd")
const LevelData = preload("res://scripts/levels.gd")
const SaveGame = preload("res://scripts/save_game.gd")
const TEST_SAVE := "user://rail_progress_test.json"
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
    check(LevelData.build(4)["wave"][2]["kind"] == "express", "Expresses unlock on level four")
    check(LevelData.build(6)["wave"][1]["kind"] == "cargo", "Cargo trains unlock on level six")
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
        check(game.stars() == 3 and game.delivered == schedule.size(), "Perfect delivery on shift %d" % n)
        game.reset(n)
        check(game.wave == schedule and game.score == 0 and game.trains.is_empty(), "Repeatable shift %d" % n)
    _test_ui()
    var prior: Dictionary = {"unlocked": 1, "best": {}, "completed": 0}
    var saved: Dictionary = SaveGame.record_result(prior, 1, 1000, 3, TEST_SAVE)
    check(int(saved["unlocked"]) == 2, "Winning unlocks next level")
    SaveGame.record_result(saved, 1, 800, 1, TEST_SAVE)
    var loaded: Dictionary = SaveGame.read_progress(TEST_SAVE)
    check(int(loaded["best"]["1"]["stars"]) == 3, "Stars survive save and load")
    check(int(loaded.best["1"].score) == 1000, "Replay keeps high score")
    DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
    print("RESULT: %d checks, %d failures" % [checks, failures])
    quit(1 if failures > 0 else 0)

func _dispatch(game: RailGame) -> void:
    for frame in range(4000):
        if game.finished:
            break
        # The leading train gets the last word on each switch.
        for j in range(game.trains.size()-1, -1, -1):
            var train: Dictionary = game.trains[j]
            if train.to == "J1":
                game.switches.J1 = 0 if train.target in game.routes.J2 else 1
            elif train.to in game.SWITCH_IDS:
                game.switches[train.to] = game.routes[train.to].find(train.target)
        game.advance(0.02)

func _test_ui() -> void:
    var ui = preload("res://scenes/main.tscn").instantiate()
    root.add_child(ui)
    ui.audio.enabled = false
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
    ui.free()
