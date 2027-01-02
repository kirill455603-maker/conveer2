extends SceneTree

const Game = preload("res://scripts/rail_game.gd")
var checks := 0
var failures := 0

func _initialize() -> void:
    run.call_deferred()

func expect(ok: bool, message: String) -> void:
    checks += 1
    if not ok:
        failures += 1
        if failures < 12:
            push_error(message)

func run() -> void:
    var game := Game.new()
    # Red against the old model: its endless layout stops growing at four.
    game.reset_endless(123,18)
    expect(game.config.order.size() == 8, "endless map prebuilds eight stations")
    expect(game.routes.size() == 7, "endless map prebuilds seven switches")
    if not game.has_method("child_for_target") or not game.has_method("endless_mechanics"):
        expect(false, "generic routing and gated mechanics must be available")
        print("ENDLESS GROWTH: %d checks, %d failures" % [checks, failures])
        quit(1)
        return
    var counts := [[2,1,1],[3,1,2],[4,1,3],[4,2,3],[4,3,3],[5,3,4],[6,3,5],[7,3,6],[8,3,7]]
    for seed_value in [0,1,2,123,128]:
        _play(game,seed_value,18,counts) # Exchange lesson is tested by its own veteran simulation.
    for completed in [0,2,3,5,6,7,10,11,14,15,16,17]:
        _play(game,123,completed,counts)
    _proof_spring(game)
    game.reset(1)
    expect(game.call("station_ids").size() == 4 and game.call("switch_ids").size() == 3,"campaign retains original topology")
    game.reset_challenge(Game.LevelData.build_challenge("daily",123))
    expect(game.call("station_ids").size() == 4 and game.call("switch_ids").size() == 3,"daily retains original topology")
    print("ENDLESS GROWTH: %d checks, %d failures" % [checks,failures])
    quit(1 if failures else 0)

func _play(game: Game, seed_value: int, completed: int, counts: Array) -> void:
    game.call("reset_endless",seed_value,completed)
    expect(game.use_hold(),"initial free stop-time remains available")
    var positions := game.positions.duplicate(true)
    var tracks := game.tracks.duplicate()
    var stage := 0
    var seen := {}
    var train_kinds := {}
    var mechanics := {}
    var valid := true
    for tick in range(60000):
        if game.finished or game.delivered >= 140:
            break
        if game.network_stage() != stage:
            stage = game.network_stage()
            expect([game.active_station_ids().size(),game.active_entry_ids().size(),game.active_switch_ids().size()] == counts[stage-1], "stage %d reveals one complete branch" % stage)
        if tick % 29 == 0:
            var reserved := []
            for train in game.trains:
                var fork: String = train.to
                if fork not in game.active_switch_ids() or fork in reserved:
                    continue
                reserved.append(fork)
                var stops: Array = game.destinations(train)
                if stops.is_empty():
                    continue
                var child: String = game.call("child_for_target",fork,stops[0])
                var desired: int = game.routes[fork].find(child)
                if desired >= 0 and game.switches[fork] != desired:
                    game.toggle_switch(fork)
        var mail: int = game.pending_mail()
        if mail >= 0:
            game.stamp_mail(mail)
        game.advance(0.02)
        var actives := game.active_station_ids()
        for idx in range(game.wave.size()):
            var spec := game.wave[idx]
            valid = valid and spec.target in actives and spec.entry in game.active_entry_ids()
            for stop in game.preview(idx):
                valid = valid and stop in actives
        for train in game.trains:
            seen[train.target] = true
            train_kinds[train.kind] = true
            if train.transfer:
                mechanics["transfer"] = true
            if train.mail:
                mechanics["mail"] = true
            valid = valid and game.edge(train) in game.active_track_ids()
            for stop in game.destinations(train):
                valid = valid and stop in actives
            if train.kind == "express":
                valid = valid and completed >= 3
            if train.kind == "cargo":
                valid = valid and completed >= 5
            if train.get("spring",false):
                mechanics["spring"] = true
                valid = valid and completed >= 7
            if train.transfer:
                valid = valid and completed >= 15
            if train.mail:
                valid = valid and completed >= 17
        valid = valid and positions == game.positions and tracks == game.tracks
    expect(game.delivered >= 140 and game.mistakes == 0 and not game.finished, "seed %d completed %d: delivered %d %s" % [seed_value,completed,game.delivered,game.failure_reason])
    expect(valid, "no hidden destinations/edges or remapped tracks")
    expect(stage == 9 and seen.size() == 8,"every new form appears in same continuous attempt")
    var expected: Array[String] = []
    if completed >= 3:
        expected.append("express")
    if completed >= 5:
        expected.append("cargo")
    if completed >= 7:
        expected.append("spring")
    if completed >= 11:
        expected.append("reserve")
    if completed >= 15:
        expected.append("transfer")
    if completed >= 17:
        expected.append("mail")
    expect(game.call("endless_mechanics") == expected,"campaign %d unlocks only learned mechanics" % completed)
    expect(train_kinds.has("express") == (completed >= 3) and train_kinds.has("cargo") == (completed >= 5),"actual train kinds obey campaign unlock")
    expect(mechanics.has("spring") == (completed >= 7) and mechanics.has("transfer") == (completed >= 15) and mechanics.has("mail") == (completed >= 17),"actual train mechanics obey campaign unlock")
    expect(game.holds == (2 if completed >= 11 else 1),"reserve replenishes only after campaign lesson")

# Exercise a real live unlock: an earlier right-bound train retains its route and
# does not auto-return J1; a newly eligible right-bound train does so after crossing.
func _proof_spring(game: Game) -> void:
    var old_right_after_notice := false
    var new_right := false
    var noticed := false
    for seed_value in [0,1,2,3,4,5,6,7]:
        game.call("reset_endless",seed_value,7)
        var prior_notice := false
        for tick in range(15000):
            if game.finished or game.delivered >= 75:
                break
            if tick % 20 == 0:
                var reserved := []
                for train in game.trains:
                    var fork: String = train.to
                    if fork not in game.active_switch_ids() or fork in reserved:
                        continue
                    reserved.append(fork)
                    var desired: int = game.routes[fork].find(game.call("child_for_target",fork,train.target))
                    if desired >= 0 and game.switches[fork] != desired:
                        game.toggle_switch(fork)
            var crossing: Dictionary = {}
            for train in game.trains:
                if train.to == "J1" and game.switches.J1 == 1:
                    crossing = train
                    break
            game.advance(0.02)
            var notice: bool = "spring" in game.call("endless_mechanics")
            if notice and not prior_notice:
                expect(game.next_arrival_in() >= Game.WARNING_TIME,"spring notice precedes first eligible departure")
                noticed = true
            prior_notice = notice
            if crossing.is_empty() or crossing.from != "J1" or crossing.to != "J3":
                continue
            if crossing.get("spring",false):
                new_right = true
                expect(game.switches.J1 == 0,"eligible train auto-returns only after selecting the right route")
            elif notice:
                old_right_after_notice = true
                expect(game.switches.J1 == 1,"already-running pre-unlock train does not retroactively activate spring")
        expect(game.delivered >= 75 and game.mistakes == 0,"learned spring remains solvable from visible controls")
    expect(noticed and old_right_after_notice and new_right,"observed both old/new right-bound crossings around live spring introduction")
