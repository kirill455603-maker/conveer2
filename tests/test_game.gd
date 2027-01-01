extends SceneTree
## Deterministic gameplay smoke tests. Run with godot --headless --path . -s res://tests/test_game.gd
const RailGame = preload("res://scripts/rail_game.gd")
const LevelData = preload("res://scripts/levels.gd")
const SaveGame = preload("res://scripts/save_game.gd")
var checks: int = 0
var failures: int = 0

func _initialize() -> void:
    call_deferred("_run_tests")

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
    game.hold_timer = 0.0
    check(game.next_target() != "", "Next train is displayed")
    for frame in range(11000):
        if game.finished:
            break
        for train in game.trains:
            var goal: String = str(train["target"])
            if train["to"] == "J1":
                game.switches["J1"] = 0 if goal == "RED" or goal == "YELLOW" else 1
            if train["to"] == "J2":
                game.switches["J2"] = 0 if goal == "RED" else 1
            if train["to"] == "J3":
                game.switches["J3"] = 0 if goal == "BLUE" else 1
        game.advance(0.02)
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
    crash.trains = [
        {"id": 8, "from": "SPAWN", "to": "J1", "progress": 0.4, "target": "RED", "speed": 150.0, "kind": "local"},
        {"id": 9, "from": "SPAWN", "to": "J1", "progress": 0.45, "target": "BLUE", "speed": 150.0, "kind": "local"}
    ]
    crash.advance(0.01)
    check(crash.finished and not crash.won, "Collision is detected")
    var prior: Dictionary = {"unlocked": 1, "best": {}, "completed": 0}
    var saved: Dictionary = SaveGame.record_result(prior, 1, 1000, 3)
    check(int(saved["unlocked"]) == 2, "Winning unlocks next level")
    var loaded: Dictionary = SaveGame.read_progress()
    check(int(loaded["best"]["1"]["stars"]) == 3, "Stars survive save and load")
    print("RESULT: %d checks, %d failures" % [checks, failures])
    quit(1 if failures > 0 else 0)
