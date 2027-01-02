extends SceneTree

# Actual public simulation/controls, not synthetic station teleportation.
const Game = preload("res://scripts/rail_game.gd")
var checks := 0
var failures := 0
var simulated := 0

func _initialize() -> void:
    run.call_deferred()

func expect(ok: bool, message: String) -> void:
    checks += 1
    if not ok:
        failures += 1
        if failures <= 12:
            push_error(message)

func run() -> void:
    var game := Game.new(19)
    if not game.has_method("exchange_pairs") or not game.has_method("exchange_seconds_left"):
        expect(false,"mid-shift exchange must explicitly warn and pause for animation")
        print("STATION EXCHANGES: %d checks, %d simulations, %d failures" % [checks,simulated,failures])
        quit(1)
        return
    for level in [19,20]:
        game.reset(level)
        _play(game,18,-1,29)
    for seed_value in [0,1,123,128]:
        game.reset_endless(seed_value,19)
        _play(game,235,3,29)
    game.reset_endless(123,20)
    var first := _play(game,1100,-2,20)
    game.reset_endless(123,20)
    expect(first == _play(game,1100,-2,20),"same seed and campaign progress replay the same exchange sequence and score")
    for completed in [0,18]:
        game.reset_endless(123,completed)
        _play(game,150,0,29)
    _revive_near_boundary(game)
    game.reset(1)
    expect(game.get("exchange_phase") == "idle" and game.get("exchange_count") == 0,"ordinary campaign/retry does not retain previous exchange")
    expect(not game.call("exchange_unlocked"),"ordinary shift has no exchange")
    print("STATION EXCHANGES: %d checks, %d simulations, %d failures" % [checks,simulated,failures])
    quit(1 if failures else 0)

# Read visible signs and memory only; transfers resolve after first fork.
func _dispatch(game: Game,memory: Dictionary,wrong: Array = []) -> void:
    var reserved := []
    for train in game.trains:
        var stops: Array = game.destinations(train)
        if stops.size() == 1:
            memory[train.id] = stops[0]
        var fork: String = train.to
        if fork not in game.active_switch_ids() or fork in reserved:
            continue
        reserved.append(fork)
        var desired := -1
        if fork == "J1" and not stops.is_empty():
            desired = game.routes[fork].find(game.child_for_target(fork,stops[0]))
        elif fork != "J1" and memory.has(train.id):
            if game.config.linked:
                reserved.append_array(["J2","J3"])
            desired = game.routes[fork].find(game.child_for_target(fork,memory[train.id]))
            if train.id in wrong and desired >= 0 and not game.is_endless():
                desired = 1-desired
        if desired >= 0 and game.switches[fork] != desired:
            game.toggle_switch(fork)
    var mail: int = game.pending_mail()
    if mail >= 0:
        game.stamp_mail(mail)

func _play(game: Game, target: int, expected_count: int, step: int) -> Dictionary:
    simulated += 1
    var events := []
    var memory := {}
    var prior_phase := "idle"
    var before_positions := {}
    var before_tracks := {}
    var pairs := []
    var boundary := 0
    var frozen := []
    var prior_eta := INF
    var valid := true
    var swaps := 0
    var snapshot: Dictionary = {"safe_map_changes":0}
    var changed := func():
        expect(game.trains.is_empty(),"map_changed is emitted only after network empty")
        snapshot.safe_map_changes += 1
    game.map_changed.connect(changed)
    for tick in range(target*430 + 10000):
        if game.finished or (game.is_endless() and game.delivered>=target):
            break
        if tick % step == 0:
            _dispatch(game,memory)
        game.advance(0.02)
        var phase: String = game.get("exchange_phase")
        if phase != prior_phase:
            events.append([phase,game.spawned_count(),game.delivered,game.call("exchange_pairs")])
            match phase:
                "warning":
                    swaps += 1
                    pairs = game.call("exchange_pairs")
                    before_positions = game.positions.duplicate(true)
                    before_tracks = game.tracks.duplicate()
                    boundary = game.spawned_count() + int(game.call("exchange_departures_left"))
                    expect(game.call("exchange_unlocked"),"exchange only after required campaign tutorial")
                    expect(boundary == (120+48*(swaps-1) if game.is_endless() else 9),"deterministic departure boundary")
                    expect(pairs.size() == (1 if game.is_endless() else 2),"planned two stations or both campaign pairs")
                    var distinct := []
                    for pair: Array in pairs:
                        expect(pair.size() == 2 and pair[0] != pair[1],"real distinct station IDs in pair")
                        for id in pair:
                            expect(id in game.active_station_ids() and id not in distinct,"announced pairs are visible before exchange")
                            distinct.append(id)
                        if game.is_endless():
                            expect(game.child_for_target("J1",pair[0]) != game.child_for_target("J1",pair[1]),"endless exchange crosses left/right branches")
                    expect(float(game.call("exchange_seconds_left")) >= Game.WARNING_TIME,"notice precedes the final allowed departure")
                    prior_eta = INF
                "draining":
                    expect(prior_phase == "warning" and game.spawned_count() == boundary,"warning ends exactly at safe departure cutoff")
                    expect(game.positions == before_positions and game.tracks == before_tracks,"already-departed trains retain their physical paths")
                "animation":
                    expect(prior_phase == "draining" and game.trains.is_empty() and game.processed == boundary,"animation starts only after all issued trains arrive")
                    expect(game.get("exchange_count") == swaps,"actual exchange counted exactly once")
                    expect(game.call("exchange_pairs") == pairs,"animation matches warned identity pair(s)")
                    var touched := []
                    for pair: Array in pairs:
                        touched.append_array(pair)
                        expect(game.positions[pair[0]] == before_positions[pair[1]] and game.positions[pair[1]] == before_positions[pair[0]],"both station identities moved to announced slots")
                        expect(game.tracks[pair[0]] == before_tracks[pair[1]] and game.tracks[pair[1]] == before_tracks[pair[0]],"rail geometry rekeyed, not rebuilt")
                    for id in before_positions:
                        if id not in touched:
                            expect(game.positions[id] == before_positions[id],"unrelated node stays fixed")
                    for id in before_tracks:
                        if id not in touched:
                            expect(game.tracks[id] == before_tracks[id],"unrelated physical path stays identical")
                    frozen = [game.elapsed,game.score,game.lives,game.holds,game.delivered,game.spawned_count()]
                    var old_switch: int = game.switches.J1
                    game.toggle_switch("J1")
                    expect(game.switches.J1 == old_switch and not game.use_hold(),"animation cannot spend a hold or change a switch")
                    prior_eta = INF
                "idle":
                    expect(prior_phase == "animation","proper intermission completion")
                    expect(frozen == [game.elapsed,game.score,game.lives,game.holds,game.delivered,game.spawned_count()],"elapsed/score/lives/holds unchanged throughout animation")
                    expect(game.next_arrival_in() >= Game.WARNING_TIME,"first post-exchange departure offers full preview time")
                    for i in range(game.next_spawn,game.next_spawn+game.preview_count()):
                        var spec: Dictionary = game.wave[i]
                        expect(game.child_for_target(game.config.entries[spec.entry],spec.target) != "","next side entrance matches new station topology")
                        for id in game.preview(i):
                            expect(id in game.active_station_ids(),"only real station identities previewed")
                    expect(game.call("exchange_pairs") == pairs,"post-change highlighting can retain exact pair IDs")
            prior_phase = phase
        if phase == "warning":
            var eta: float = game.call("exchange_seconds_left")
            valid = valid and eta <= prior_eta+0.001 and game.positions == before_positions and game.tracks == before_tracks
            prior_eta = eta
        elif phase == "draining":
            valid = valid and game.spawned_count() == boundary and game.preview_count()==0 and game.warning_entry()=="" and game.next_target()=="" and game.positions==before_positions
        elif phase == "animation":
            var eta: float = game.call("exchange_seconds_left")
            valid = valid and eta <= prior_eta+0.001 and eta>=0 and game.trains.is_empty() and game.preview_count()==0 and game.warning_entry()=="" and frozen==[game.elapsed,game.score,game.lives,game.holds,game.delivered,game.spawned_count()]
            prior_eta = eta
        for train in game.trains:
            valid = valid and game.edge(train) in game.active_track_ids()
            for id in game.destinations(train):
                valid = valid and id in game.active_station_ids()
    game.map_changed.disconnect(changed)
    expect(valid,"countdown monotonic, no spawned or modified live traffic during exchange")
    expect(game.delivered>=target and game.mistakes==0 and (not game.finished if game.is_endless() else game.won),"play remains solvable across swaps (%d/%d; %s)" % [game.delivered,target,game.failure_reason])
    var count: int = game.get("exchange_count")
    var required := 1 if expected_count == -1 else (1 + floori(float(target-120)/48.0) if expected_count == -2 else expected_count)
    expect(count==required and snapshot.safe_map_changes==required,"exchange count matches each completed departure boundary")
    return {"events":events,"score":game.score,"delivered":game.delivered,"elapsed":game.elapsed}

func _revive_near_boundary(game: Game) -> void:
    game.reset(19)
    # Target the exact vulnerable recovery boundary with one life remaining.
    game.lives=1
    var memory := {}
    var accepted := false
    for tick in range(12000):
        if game.finished:
            if not accepted and game.can_revive():
                expect(game.get("exchange_phase") == "draining","fatal pre-exchange train reached the drain boundary")
                accepted=game.revive()
            else:
                break
        if tick%20==0:
            _dispatch(game,memory,[8] if not accepted else [])
        game.advance(0.02)
    expect(accepted and game.revived and game.won and game.get("exchange_count")==1,"revival near last pre-exchange train does not strand the timetable")
