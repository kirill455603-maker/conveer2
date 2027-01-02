extends SceneTree
## Public-model smoke/seed corpus; exercises the same switch controls as gameplay.
const Levels = preload("res://scripts/levels.gd")
const Game = preload("res://scripts/rail_game.gd")
var failures := 0
var checks := 0
var simulated := 0

func _initialize() -> void:
    run.call_deferred()

func expect(value: bool, label: String) -> void:
    checks += 1
    if not value:
        failures += 1
        if failures <= 12:
            push_error(label)

func _consistent(cfg: Dictionary) -> bool:
    if cfg.order.size() != Levels.STATIONS.size():
        return false
    for station in Levels.STATIONS:
        if cfg.order.count(station) != 1:
            return false
    for i in range(cfg.wave.size()):
        var spec: Dictionary = cfg.wave[i]
        if spec.target not in cfg.order or not cfg.entries.has(spec.entry):
            return false
        var left: bool = cfg.order.find(spec.target) < 2
        if cfg.swap and i >= Levels.SWAP_AFTER:
            left = not left
        var fork: String = cfg.entries[spec.entry]
        if fork != "J1" and (spec.transfer or fork != ("J2" if left else "J3")):
            return false
    return true

# Read visible signs and public switches only. No holds, ads, revivals, config wave targets,
# train.target or test-only shortcuts. A transfer is resolved by its pair, then its single sign.
func _solve(game: Game, fps_between_actions: int) -> bool:
    simulated += 1
    var memory := {}
    for tick in range(6000):
        if game.finished:
            break
        if tick % fps_between_actions == 0:
            if game.signal_entry() != "" and game.green != game.oncoming.is_empty():
                game.toggle_signal()
            var reserved := []
            for train in game.trains:
                var stops: Array = game.destinations(train)
                if stops.size() == 1:
                    memory[train.id] = stops[0]
                var fork: String = train.to
                if fork not in game.SWITCH_IDS or fork in reserved:
                    continue
                reserved.append(fork)
                var desired := -1
                if fork == "J1" and not stops.is_empty():
                    desired = 0 if stops[0] in game.routes.J2 else 1
                elif fork != "J1" and memory.has(train.id):
                    if game.config.linked:
                        reserved.append_array(["J2","J3"])
                    desired = game.routes[fork].find(memory[train.id])
                if desired >= 0 and game.switches[fork] != desired:
                    game.toggle_switch(fork)
        game.advance(0.02)
    return game.finished and game.won and game.mistakes == 0 and game.delivered == game.wave.size() and game.swapped == game.config.swap

func run() -> void:
    var original := ["RED","YELLOW","BLUE","GREEN"]
    expect(Levels.build(1).order == original and Levels.build(2).order == original, "guided switches keep both original maps")
    var orders := {}
    var last: Array = Levels.build(2).order
    var game := Game.new()
    for n in range(3,Levels.MAX_LEVELS+1):
        var cfg := Levels.build(n)
        expect(cfg.order != last, "new station positions each campaign shift %s" % n)
        expect(cfg == Levels.build(n), "replay restores whole campaign shift %s" % n)
        expect(_consistent(cfg), "reachable entries at both phases of campaign %s" % n)
        orders[str(cfg.order)] = true
        last = cfg.order
    expect(orders.size() >= 12, "campaign varies beyond a four-district cycle")
    for step in [20,29]:
        for n in range(1,Levels.MAX_LEVELS+1):
            game.reset(n)
            expect(_solve(game,step), "campaign %s playable at %.2fs" % [n,step*0.02])
    _check_modes(game)
    print("VARIATION: %d checks, %d simulations, %d failures" % [checks,simulated,failures])
    quit(1 if failures else 0)

func _check_modes(game: Game) -> void:
    var dates := {}
    var configs := 0
    for key in range(-10,86):
        var daily: Dictionary = Levels.build_challenge("daily",key,1)
        expect(daily == Levels.build_challenge("daily",key,19), "daily key alone sets challenge %d" % key)
        dates[str(daily.order) + str(daily.map)] = true
        for kind in ["daily","endless"]:
            var previous: Dictionary = {}
            var rounds := [1] if kind == "daily" else [1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,99]
            for round_number: int in rounds:
                var cfg: Dictionary = Levels.build_challenge(kind,key,round_number)
                configs += 1
                expect(cfg == Levels.build_challenge(kind,key,round_number), "identical rules for retry")
                expect(cfg.mode == kind and cfg.seed == key and cfg.round == round_number, "challenge identity into UI")
                expect(_consistent(cfg), "all generated targets reachable incl. direct after swap")
                expect(cfg.wave.size() >= 6 and cfg.wave.size() <= 18, "bounded stage length")
                if not previous.is_empty() and round_number == previous.round + 1:
                    expect(cfg.order != previous.order and cfg.map != previous.map, "new station order and geometry next endless round")
                if kind == "endless" and round_number == 5:
                    expect(cfg.wave.size() > 6, "endless grows beyond the first short round")
                previous = cfg
                for step in [20,29]:
                    game.reset_challenge(cfg)
                    expect(_solve(game,step), "%s seed %s round %s at %.2fs: %s (%s/%s)" % [kind,key,round_number,step*0.02,game.failure_reason,game.delivered,game.wave.size()])
    expect(dates.size() >= 24, "substantial daily variation without depending on global RNG")
    var base: Dictionary = Levels.build_challenge("daily",17,1)
    var copy: Dictionary = base.duplicate(true)
    game.reset_challenge(base)
    game.wave[0].at = 9999
    game.config.order.reverse()
    expect(base == copy, "runtime mutations cannot alter the seed or another attempt")
    print("GENERATOR: %d seed/mode/round configurations" % configs)
