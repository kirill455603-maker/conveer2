extends SceneTree
## The map, not only speed, grows during one live continuous dispatch.
const Game = preload("res://scripts/rail_game.gd")
var checks := 0
var failures := 0
var delivered := 0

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
        if fork not in game.active_switch_ids() or fork in reserved:
            continue
        reserved.append(fork)
        var stops: Array = game.destinations(train)
        var desired := -1
        if not stops.is_empty():
            desired = game.routes[fork].find(game.child_for_target(fork, stops[0]))
        if desired >= 0 and game.switches[fork] != desired:
            game.toggle_switch(fork)

func _play(game: Game, seed_value: int, step: int) -> void:
    game.reset_endless(seed_value,18) # Preserve the expansion-only geometry invariant.
    expect(game.network_stage() == 1, "starts with smallest network")
    expect(game.active_station_ids() == game.config.order.slice(0,2), "start only two connected destinations")
    expect(game.active_entry_ids() == ["SPAWN"], "start only central incoming line")
    expect(game.active_switch_ids() == ["J2"], "unnecessary switches inactive")
    var order: Array = game.active_station_ids()
    order.clear()
    expect(game.active_station_ids().size() == 2, "active views detached from model")
    game.toggle_switch("J1")
    game.toggle_switch("J3")
    expect(game.switches.J1 == 0 and game.switches.J3 == 0, "keyboard cannot select unrevealed tracks")
    var announcements := []
    var on_expand := func(stage: int):
        announcements.append({
            "stage":stage,"at":game.elapsed,"spawned":game.spawned_count(),
            "upcoming_eta":game.next_arrival_in()
        })
    game.network_expanded.connect(on_expand)
    var start_positions := game.positions.duplicate(true)
    var initial_tracks := game.tracks.duplicate()
    var valid := true
    var prev_stage := 1
    var seen_entries := {}
    var seen_stations := {}
    var counts := [[2,1,1],[3,1,2],[4,1,3],[4,2,3],[4,3,3],[5,3,4],[6,3,5],[7,3,6],[8,3,7]]
    for tick in range(120000):
        if game.finished or game.delivered >= 150:
            break
        if tick % step == 0:
            _dispatch(game)
        game.advance(0.02)
        var stage: int = game.network_stage()
        var station_ids: Array = game.active_station_ids()
        var entry_ids: Array = game.active_entry_ids()
        var switch_ids: Array = game.active_switch_ids()
        var track_ids: Array = game.active_track_ids()
        if stage != prev_stage or tick == 0:
            valid = valid and [station_ids.size(),entry_ids.size(),switch_ids.size()] == counts[stage-1]
            if stage == 2:
                game.toggle_switch("J3")
                valid = valid and game.switches.J3 == 0 and game.child_for_target("J3", station_ids[2]) == game.outbound("J3")
            prev_stage = stage
        var upcoming: int = game.preview_count()
        valid = valid and upcoming == game.wave.size()-game.next_spawn and upcoming > 0
        for spec in game.wave:
            valid = valid and spec.target in station_ids and spec.entry in entry_ids
        for train in game.trains:
            for stop in game.destinations(train):
                valid = valid and stop in station_ids
            valid = valid and game.edge(train) in track_ids
            seen_stations[train.target] = true
            if game.config.entries.has(train.from):
                seen_entries[train.from] = true
        for station in station_ids:
            valid = valid and station in track_ids
        for entry in entry_ids:
            valid = valid and entry in track_ids
        valid = valid and game.positions == start_positions and game.tracks == initial_tracks
    game.network_expanded.disconnect(on_expand)
    delivered += game.delivered
    expect(game.delivered >= 150 and not game.finished and not game.won and game.mistakes == 0,"seed %d stage %d completed continuous route" % [seed_value,game.network_stage()])
    expect(valid, "network reveals before previews/traffic, active path identity unchanged")
    expect(seen_stations.size() == 8 and seen_entries.size() == 3, "new stations and side paths used in play")
    expect(announcements.size() == Game.NETWORK_THRESHOLDS.size(), "eight live expansion notifications")
    if announcements.size() == Game.NETWORK_THRESHOLDS.size():
        for i in range(Game.NETWORK_THRESHOLDS.size()):
            expect(announcements[i].stage == i+2 and announcements[i].spawned == Game.NETWORK_THRESHOLDS[i], "expansion at monotonic traffic boundary")
            expect(announcements[i].upcoming_eta >= Game.WARNING_TIME, "reveal before new route's warning")

func run() -> void:
    var game := Game.new()
    for seed_value in [0,1,2,3,4,23,123,128]:
        _play(game,seed_value,20)
        _play(game,seed_value,29)
    game.reset(1)
    expect(game.active_station_ids().size() == 4 and game.active_switch_ids().size() == 3, "campaign map unchanged")
    game.reset_challenge(Game.LevelData.build_challenge("daily",123))
    expect(game.active_station_ids().size() == 4 and game.active_track_ids().size() == game.tracks.size(), "daily map unchanged")
    print("NETWORK: %d checks, %d deliveries, %d failures" % [checks,delivered,failures])
    quit(1 if failures else 0)
