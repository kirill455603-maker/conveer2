extends RefCounted
## Pure simulation; independent of the scene tree and rendering.
signal arrival(station: String, points: int)

const HOLD_TIME := 2.4
const LevelData = preload("res://scripts/levels.gd")
const Route = preload("res://scripts/route.gd")
const STATIONS = LevelData.STATIONS
const SWITCH_IDS: Array[String] = ["J1", "J2", "J3"]
const JUNCTIONS := {
    "SPAWN": Vector2(360, 975),
    "J1": Vector2(360, 785),
    "J2": Vector2(180, 535),
    "J3": Vector2(540, 535)
}

# Edges are keyed by destination since each node has a single parent.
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
var failure_reason: String = ""

func _build_tracks(order: Array) -> void:
    positions = JUNCTIONS.duplicate()
    routes = {"SPAWN": ["J1"], "J1": ["J2", "J3"], "J2": order.slice(0, 2), "J3": order.slice(2)}
    for i in range(order.size()):
        positions[order[i]] = Vector2(90 + i * 180, 330)
    tracks = make_paths(positions)

func make_paths(nodes: Dictionary) -> Dictionary:
    var paths := {"J1": Route.new([nodes.SPAWN, nodes.J1])}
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
    level_number = clampi(number, 1, LevelData.MAX_LEVELS)
    config = LevelData.build(level_number)
    _build_tracks(config["order"])
    wave = config["wave"].duplicate(true)
    trains.clear()
    switches = {"J1": 0, "J2": 0, "J3": 0}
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
    failure_reason = ""

func toggle_switch(id: String) -> void:
    if finished or not switches.has(id):
        return
    switches[id] = 1 - int(switches[id])

func use_hold() -> bool:
    if finished or holds <= 0 or hold_timer > 0.0:
        return false
    holds -= 1
    hold_timer = HOLD_TIME
    return true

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
            "from": "SPAWN",
            "to": "J1",
            "progress": 0.0,
            "target": str(spec["target"]),
            "speed": float(spec["speed"]),
            "kind": str(spec["kind"])
        })
        next_spawn += 1
    var remaining_trains: Array[Dictionary] = []
    for train in trains:
        var since_spawn := elapsed - float(train.get("at", 0.0))
        if _move_train(train, minf(dt, since_spawn)):
            remaining_trains.append(train)
        if finished:
            break
    if not finished:
        trains = remaining_trains
        _check_collisions()
    if not finished and next_spawn == wave.size() and trains.is_empty():
        finished = true
        won = mistakes < lives

func _move_train(train: Dictionary, dt: float) -> bool:
    var distance_left: float = float(train["speed"]) * dt
    for _iteration in range(8):
        if distance_left <= 0.0:
            return true
        var length: float = tracks[train["to"]].length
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
                score += earned
                arrival.emit(arrived, earned)
            else:
                mistakes += 1
                arrival.emit(arrived, 0)
                combo = 0
                if mistakes >= lives:
                    _fail("Поезд прибыл не на свою станцию.")
            return false
        train["from"] = arrived
        train["to"] = outbound(arrived)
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
    var path: Route = tracks[train.to]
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
