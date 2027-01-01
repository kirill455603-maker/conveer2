extends SceneTree
## Continuous dispatcher: same visible-sign solver as a player. No boosts or invisible targets.
const Game = preload("res://scripts/rail_game.gd")
const BoardScript = preload("res://scripts/board.gd")

var checks := 0
var failures := 0
var simulations := 0
var all_delivered := 0
var max_buffer := 0
var max_gap := 0.0

func _initialize() -> void:
    run.call_deferred()

func expect(value: bool, label: String) -> void:
    checks += 1
    if not value:
        failures += 1
        if failures <= 12:
            push_error(label)

func _dispatch(game: Game) -> void:
    var reserved := []
    for train in game.trains:
        var fork: String = train.to
        if fork not in game.SWITCH_IDS or fork in reserved:
            continue
        reserved.append(fork)
        var stops: Array = game.destinations(train)
        var desired := -1
        if fork == "J1" and not stops.is_empty():
            desired = 0 if stops[0] in game.routes.J2 else 1
        elif not stops.is_empty():
            desired = game.routes[fork].find(stops[0])
        if desired >= 0 and game.switches[fork] != desired:
            game.toggle_switch(fork)
    # Optional postal reward responds to current train id, not rotating timetable index.
    var mail: int = game.pending_mail()
    if mail >= 0:
        if not game.stamp_mail(mail) or game.stamp_mail(mail):
            push_error("Mail id must grant exactly once")
            failures += 1

func _run_seed(game: Game, seed_value: int, step: int, target := 260) -> Dictionary:
    simulations += 1
    game.reset_endless(seed_value)
    var start_order: Dictionary = game.positions.duplicate(true)
    var last_count := 0
    var prev_score := 0
    var prev_delivered := 0
    var prev_elapsed := 0.0
    var last_departure := 0.0
    var departure: Dictionary = game.wave[0].duplicate(true)
    var specs: Array[Dictionary] = []
    var valid := true
    var types := {}
    var has_transfer := false
    var has_mail := false
    var highest_buffer := 0
    var worst_gap := 0.0
    for tick in range(target * 400):
        if game.finished or game.delivered >= target:
            break
        if tick % step == 0:
            _dispatch(game)
        game.advance(0.02)
        var abs_count := game.spawned_count()
        if abs_count > last_count:
            valid = valid and abs_count == last_count+1 and game.next_spawn < game.wave.size()
            var found := false
            for train in game.trains:
                if train.id == abs_count-1:
                    found = true
                    valid = valid and train.target == departure.target
                    valid = valid and train.kind == departure.kind
                    types[train.kind] = true
                    has_transfer = has_transfer or train.transfer
                    has_mail = has_mail or train.mail
            valid = valid and found
            if last_count > 0:
                var gap: float = departure.at - last_departure
                valid = valid and gap >= 1.0 and gap <= 6.5
                worst_gap = maxf(worst_gap, gap)
            last_departure = departure.at
            specs.append(departure)
            departure = game.wave[game.next_spawn].duplicate(true)
            valid = valid and game.next_target() == departure.target
            valid = valid and game.wave.size() <= Game.ENDLESS_LOOKAHEAD
            valid = valid and departure.target in game.preview(game.next_spawn)
            highest_buffer = maxi(highest_buffer, game.wave.size())
            last_count = abs_count
        valid = valid and is_equal_approx(prev_elapsed + 0.02, game.elapsed) and prev_score <= game.score
        valid = valid and game.lives == 3 and game.holds <= 2 and game.mistakes == 0 and not game.revived and game.hold_timer == 0.0
        valid = valid and prev_delivered <= game.delivered and game.delivered == game.processed
        valid = valid and not game.won and game.next_spawn < game.wave.size() and game.positions == start_order
        prev_score = game.score
        prev_delivered = game.delivered
        prev_elapsed = game.elapsed
    all_delivered += game.delivered
    max_buffer = maxi(max_buffer, highest_buffer)
    max_gap = maxf(max_gap, worst_gap)
    expect(game.delivered >= target and not game.finished and not game.won and game.mistakes == 0, "seed %d step %.2f got %d: %s" % [seed_value,step*0.02,game.delivered,game.failure_reason])
    expect(valid, "monotonic progress, stable map, correct ids, no long departure break on seed %d (max %.2fs)" % [seed_value,worst_gap])
    expect(highest_buffer == Game.ENDLESS_LOOKAHEAD, "long-run wave storage bounded at %d" % highest_buffer)
    expect(types.size() == 3 and has_transfer and has_mail and game.mail_count > 0, "variety grows and the mail action remains valid")
    expect(game.difficulty_stage() == Game.ENDLESS_MAX_STAGE, "difficulty grows with a ceiling")
    if specs.size() >= 120:
        var early_time: float = specs[11].at - specs[0].at
        var late_time: float = specs[119].at - specs[108].at
        expect(late_time < early_time and specs[116].speed > specs[0].speed, "later trains faster and denser: %.1f→%.1fs" % [early_time,late_time])
    return {"score":game.score,"specs":specs,"order":start_order,"elapsed":game.elapsed}

func run() -> void:
    var game := Game.new()
    for seed_value in range(-5,25):
        for step in [20,29]:
            _run_seed(game,seed_value,step)
    var first := _run_seed(game,123,20,1100)
    expect(first == _run_seed(game,123,20,1100), "identical long replay on same seed")
    expect(first.order != _run_seed(game,124,20).order, "fresh seeded map at each attempt")
    expect(game.is_endless() and game.config.wave.is_empty(), "continuous layout stores no historical wave")
    var board := BoardScript.new(game)
    root.add_child(board)
    board.queue_redraw()
    await process_frame
    await process_frame
    game.reset_endless(77)
    board.reset()
    for i in range(6000):
        if game.finished:
            break
        # Deliberately ignore dispatch; keep full visual queue path running.
        game.advance(0.05)
        board.update_board(0.05)
    expect(game.finished and not game.won and not game.can_revive(), "true defeat stops endless; no reward revive")
    expect(game.mistakes == game.lives or game.failure_reason.contains("Столкновение"), "defeat only from a rule violation")
    var snapshot := [game.score,game.processed,game.elapsed,game.spawned_count()]
    game.advance(10)
    expect(snapshot == [game.score,game.processed,game.elapsed,game.spawned_count()], "traffic frozen after actual defeat")
    await process_frame
    await process_frame
    board.free()
    game.reset(1)
    expect(not game.is_endless() and game.wave.size() == 6 and game.lives == 1, "campaign reset clears stream state")
    print("ENDLESS: %d checks, %d simulations, %d deliveries, %d failures; max %d queued, max %.2fs departures" % [checks,simulations,all_delivered,failures,max_buffer,max_gap])
    quit(1 if failures else 0)
