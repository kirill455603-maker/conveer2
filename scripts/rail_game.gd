extends RefCounted
## Pure simulation; independent of the scene tree and rendering.
signal map_changed
signal arrival(station: String, points: int)

const HOLD_TIME := 2.4
const LevelData = preload("res://scripts/levels.gd")
const Route = preload("res://scripts/route.gd")
const STATIONS = LevelData.STATIONS
const SWITCH_IDS: Array[String] = ["J1", "J2", "J3"]
const WARNING_TIME := 1.6
const MIN_GAP := 1.25

# Incoming lines are keyed by origin. Outbound tracks are keyed by destination.
var positions: Dictionary
var routes: Dictionary
var tracks: Dictionary

var level_number: int = 1
var config: Dictionary = {}
var wave: Array[Dictionary] = []
var trains: Array[Dictionary] = []
var switches: Dictionary = {"J1": 0, "J2": 0, "J3": 0}
var next_spawn: int = 0
var processed: int = 0
var delivered: int = 0
var mistakes: int = 0
var score: int = 0
var combo: int = 0
var best_combo: int = 0
var elapsed: float = 0.0
var hold_timer: float = 0.0
var holds: int = 0
var lives: int = 1
var finished: bool = false
var won: bool = false
var swapped := false
var mail_count := 0
var charge_until := 0.0
var revived := false
var fatal_id := -1
var failure_reason: String = ""

func _build_tracks(order: Array) -> void:
    var layout: Array = LevelData.MAPS[config.map]
    positions = {"J1":layout[0], "J2":layout[1], "J3":layout[2]}
    positions.SPAWN = Vector2(positions.J1.x, 966)
    positions.WEST = Vector2(79, 912)
    positions.EAST = Vector2(641, 912)
    routes = {"J1": ["J2", "J3"], "J2": order.slice(0, 2), "J3": order.slice(2)}
    for i in range(order.size()):
        positions[order[i]] = Vector2(90 + i * 180, layout[3][i])
    tracks = make_paths(positions)

func edge(train: Dictionary) -> String:
    return train.from if config.entries.has(train.from) else train.to

func make_paths(nodes: Dictionary) -> Dictionary:
    var paths := {}
    for entry in config.entries:
        var a: Vector2 = nodes[entry]
        var b: Vector2 = nodes[config.entries[entry]]
        if entry == "SPAWN":
            paths[entry] = Route.new([a,b])
        else:
            var inset := minf(absf(b.x-a.x),a.y-b.y)
            var diagonal := Vector2(signf(b.x-a.x),-1)*inset
            var bend := a.lerp(Vector2(a.x,b.y),0.58) if config.direct else b - diagonal
            paths[entry] = Route.new([a,bend,b],44)
    for id in SWITCH_IDS:
        var a: Vector2 = nodes[id]
        for target in routes[id]:
            var b: Vector2 = nodes[target]
            var dx := absf(b.x - a.x)
            var dy := a.y - b.y
            if dx > dy + 8:
                var diagonal := Vector2(signf(b.x - a.x), -1) * dy * 0.5
                paths[target] = Route.new([a, a + diagonal, b - diagonal, b])
            elif dy > dx + 8:
                paths[target] = Route.new([a, Vector2(b.x, a.y - dx), b])
            else:
                paths[target] = Route.new([a, b])
    return paths

func outbound(id: String) -> String:
    return routes[id][switches.get(id, 0)]

func _init(number: int = 1) -> void:
    reset(number)

func reset(number: int) -> void:
    reset_challenge(LevelData.build(number))

# Campaign and both challenge modes share one simulation, including safe timetable spacing.
func reset_challenge(layout: Dictionary) -> void:
    config = layout.duplicate(true)
    level_number = config.number
    _build_tracks(config["order"])
    wave = config["wave"].duplicate(true)
    _space_arrivals()
    trains.clear()
    switches = {"J1": 0, "J2": 0, "J3": 0}
    if config.linked:
        switches.J3 = 1
    swapped = false
    mail_count = 0
    charge_until = 0.0
    next_spawn = 0
    processed = 0
    delivered = 0
    mistakes = 0
    score = 0
    combo = 0
    best_combo = 0
    elapsed = 0.0
    hold_timer = 0.0
    holds = int(config["holds"])
    lives = int(config["lives"])
    finished = false
    won = false
    revived = false
    fatal_id = -1
    failure_reason = ""

# Protect decision time at each physical fork, accounting for the actual
# approach, speed, bypasses, linked points and second-half platform swap.
func _space_arrivals() -> void:
    var last := {}
    var delay := 0.0
    for i in range(wave.size()):
        var spec := wave[i]
        var left: bool = spec.target in routes.J2
        if config.swap and i >= LevelData.SWAP_AFTER:
            left = not left
        var branch := "J2" if left else "J3"
        var travel: float = tracks[spec.entry].length / spec.speed
        var crossings := {}
        if config.entries[spec.entry] == "J1":
            crossings.J1 = travel
            travel += tracks[branch].length / spec.speed
        crossings["pair" if config.linked else branch] = travel
        for id in crossings:
            if last.has(id):
                delay = maxf(delay, last[id] + MIN_GAP - spec.at - crossings[id])
        spec.at += delay
        for id in crossings:
            last[id] = spec.at + crossings[id]

func warning_entry() -> String:
    if next_spawn == wave.size() or next_arrival_in() > WARNING_TIME:
        return ""
    return wave[next_spawn].entry

func toggle_switch(id: String) -> void:
    if finished or not switches.has(id):
        return
    switches[id] = 1 - int(switches[id])
    if config.linked and id != "J1":
        var other := "J2" if id == "J3" else "J3"
        switches[other] = 1 - switches[id]

func in_tunnel(train: Dictionary) -> bool:
    return config.tunnel and train.from == "J1"

func destinations(train: Dictionary) -> Array:
    if in_tunnel(train):
        return []
    if train.to == "J1" and train.get("transfer", false):
        return routes.J2 if train.target in routes.J2 else routes.J3
    return [train.target]

func preview(index: int) -> Array:
    var spec := wave[index]
    if not spec.transfer:
        return [spec.target]
    var pair: Array = routes.J2 if spec.target in routes.J2 else routes.J3
    if config.swap and not swapped and index >= LevelData.SWAP_AFTER:
        pair = pair.duplicate()
        pair.reverse()
    return pair

func pending_mail() -> int:
    for train in trains:
        if train.get("mail", false) and not train.stamped and train.to != "J1":
            return train.id
    return -1

func stamp_mail(id: int) -> bool:
    if finished or id < 0 or id != pending_mail():
        return false
    for train in trains:
        if train.id == id:
            train.stamped = true
            return true
    return false

func use_hold() -> bool:
    if finished or holds <= 0 or hold_timer > 0.0:
        return false
    holds -= 1
    hold_timer = HOLD_TIME
    return true

func can_revive() -> bool:
    return finished and not won and not revived and fatal_id >= 0 and mistakes == lives

func revive() -> bool:
    if not can_revive():
        return false
    revived = true
    lives += 1
    finished = false
    failure_reason = ""
    hold_timer = HOLD_TIME
    # If the last arrival was fatal, retry it instead of winning on payment.
    if processed == wave.size():
        processed -= 1
        next_spawn -= 1
        wave[next_spawn] = wave[fatal_id].duplicate()
        wave[next_spawn].at = elapsed + WARNING_TIME
    elif _has_stranded_train():
        # A second wrong turn may already be irreversible. Reissue only the
        # trains still on the map, preserving their gaps and the next departures.
        var pending: Array[Dictionary] = []
        for train in trains:
            var spec := wave[train.id].duplicate()
            spec.stamped = train.stamped
            pending.append(spec)
        var delay: float = elapsed + WARNING_TIME - pending[0].at
        next_spawn = processed
        for i in range(pending.size()):
            wave[next_spawn+i] = pending[i]
        for i in range(next_spawn,wave.size()):
            wave[i].at += delay
        trains.clear()
    return true

func _has_stranded_train() -> bool:
    for train in trains:
        if train.to == "J1":
            continue
        if train.to in STATIONS:
            if train.to != train.target:
                return true
        elif not train.target in routes[train.to]:
            return true
    return false

func advance(delta: float) -> void:
    if finished:
        return
    var dt: float = clampf(delta, 0.0, 0.15)
    if hold_timer > 0.0:
        var frozen := minf(hold_timer, dt)
        hold_timer -= frozen
        dt -= frozen
        if dt <= 0.0:
            return
    elapsed += dt
    while next_spawn < wave.size() and float(wave[next_spawn]["at"]) <= elapsed:
        var spec: Dictionary = wave[next_spawn]
        trains.append({
            "id": next_spawn,
            "at": float(spec.at),
            "from": spec.entry,
            "to": config.entries[spec.entry],
            "progress": 0.0,
            "target": str(spec["target"]),
            "speed": float(spec["speed"]),
            "kind": str(spec["kind"]),
            "transfer": spec.transfer, "mail": spec.mail, "stamped": spec.get("stamped",false)
        })
        next_spawn += 1
    var remaining_trains: Array[Dictionary] = []
    for i in range(trains.size()):
        var train := trains[i]
        var since_spawn := elapsed - float(train.get("at", 0.0))
        if _move_train(train, minf(dt, since_spawn)):
            remaining_trains.append(train)
        if finished:
            remaining_trains.append_array(trains.slice(i+1))
            break
    trains = remaining_trains
    if not finished:
        _check_collisions()
        if config.swap and not swapped and processed == LevelData.SWAP_AFTER and trains.is_empty():
            swapped = true
            var order: Array = config.order.duplicate()
            order.reverse()
            _build_tracks(order)
            map_changed.emit()
    if not finished and next_spawn == wave.size() and trains.is_empty():
        finished = true
        won = mistakes < lives

func _move_train(train: Dictionary, dt: float) -> bool:
    var distance_left: float = float(train["speed"]) * dt
    for _iteration in range(8):
        if distance_left <= 0.0:
            return true
        var length: float = tracks[edge(train)].length
        var remaining: float = length * (1.0 - float(train["progress"]))
        if distance_left < remaining:
            train["progress"] = float(train["progress"]) + distance_left / length
            return true
        distance_left -= remaining
        var arrived: String = str(train["to"])
        if STATIONS.has(arrived):
            processed += 1
            if arrived == str(train["target"]):
                delivered += 1
                combo += 1
                best_combo = maxi(best_combo, combo)
                var earned := 100 + mini(combo * 20, 200)
                if train.get("stamped", false):
                    earned += 150
                    mail_count += 1
                if config.reserve and combo % 5 == 0 and holds < 2:
                    holds += 1
                    charge_until = elapsed + 1.5
                score += earned
                arrival.emit(arrived, earned)
            else:
                mistakes += 1
                arrival.emit(arrived, 0)
                combo = 0
                if mistakes >= lives:
                    fatal_id = train.id
                    _fail("Поезд прибыл не на свою станцию.")
            return false
        train["from"] = arrived
        train["to"] = outbound(arrived)
        if config.spring and arrived == "J1":
            switches.J1 = 0
        train["progress"] = 0.0
    return true

func _check_collisions() -> void:
    for i in range(trains.size()):
        for j in range(i + 1, trains.size()):
            var a: Dictionary = trains[i]
            var b: Dictionary = trains[j]
            # Also catch a rear-end collision spanning a junction.
            if a.to == b.to or a.to == b.from or b.to == a.from:
                if train_position(a).distance_to(train_position(b)) < 60.0:
                    _fail("Столкновение! Следи за скоростью составов.")
                    return

func _fail(reason: String) -> void:
    finished = true
    won = false
    failure_reason = reason

func train_position(train: Dictionary) -> Vector2:
    var path: Route = tracks[edge(train)]
    return path.at(path.length * train.progress)

func next_target() -> String:
    if next_spawn >= wave.size():
        return ""
    return str(wave[next_spawn]["target"])

func next_arrival_in() -> float:
    if next_spawn >= wave.size():
        return 0.0
    return maxf(0.0, float(wave[next_spawn]["at"]) - elapsed)

func stars() -> int:
    if not won:
        return 0
    if mistakes == 0:
        return 3
    if mistakes == 1:
        return 2
    return 1
