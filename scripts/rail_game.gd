extends RefCounted
## Pure simulation; independent of the scene tree and rendering.
const LevelData = preload("res://scripts/levels.gd")
const STATIONS: Array[String] = ["RED", "YELLOW", "BLUE", "GREEN"]
const POSITIONS: Dictionary = {
    "SPAWN": Vector2(104, 575),
    "J1": Vector2(262, 575),
    "U": Vector2(370, 438),
    "D": Vector2(370, 711),
    "J2": Vector2(462, 438),
    "J3": Vector2(462, 711),
    "RED": Vector2(619, 378),
    "YELLOW": Vector2(619, 505),
    "BLUE": Vector2(619, 644),
    "GREEN": Vector2(619, 775)
}
const ROUTES: Dictionary = {
    "SPAWN": ["J1"],
    "J1": ["U", "D"],
    "U": ["J2"],
    "D": ["J3"],
    "J2": ["RED", "YELLOW"],
    "J3": ["BLUE", "GREEN"]
}
const COLORS: Dictionary = {
    "RED": Color("#ff697a"),
    "YELLOW": Color("#ffcb61"),
    "BLUE": Color("#5dc8ff"),
    "GREEN": Color("#6fe3ad")
}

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
var message: String = ""
var failure_reason: String = ""
var _next_train_id: int = 0

func _init(number: int = 1) -> void:
    reset(number)

func reset(number: int) -> void:
    level_number = clampi(number, 1, LevelData.MAX_LEVELS)
    config = LevelData.build(level_number)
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
    message = str(config["intro"])
    failure_reason = ""
    _next_train_id = 0

func toggle_switch(id: String) -> void:
    if finished or not switches.has(id):
        return
    switches[id] = 1 - int(switches[id])

func use_hold() -> bool:
    if finished or holds <= 0 or hold_timer > 0.0:
        return false
    holds -= 1
    hold_timer = 2.4
    message = "Время остановлено — настрой маршрут!"
    return true

func advance(delta: float) -> void:
    if finished:
        return
    var dt: float = clampf(delta, 0.0, 0.15)
    if hold_timer > 0.0:
        hold_timer = maxf(hold_timer - dt, 0.0)
        return
    elapsed += dt
    while next_spawn < wave.size() and float(wave[next_spawn]["at"]) <= elapsed:
        var spec: Dictionary = wave[next_spawn]
        trains.append({
            "id": _next_train_id,
            "from": "SPAWN",
            "to": "J1",
            "progress": 0.0,
            "target": str(spec["target"]),
            "speed": float(spec["speed"]),
            "kind": str(spec["kind"])
        })
        _next_train_id += 1
        next_spawn += 1
    var remaining_trains: Array[Dictionary] = []
    for train in trains:
        if _move_train(train, dt):
            remaining_trains.append(train)
        if finished:
            break
    if not finished:
        trains = remaining_trains
        _check_collisions()
    if not finished and next_spawn == wave.size() and trains.is_empty():
        finished = true
        won = mistakes < lives
        message = "Маршруты выполнены!" if won else "Попробуй ещё раз."

func _move_train(train: Dictionary, dt: float) -> bool:
    var distance_left: float = float(train["speed"]) * dt
    for _iteration in range(8):
        if distance_left <= 0.0:
            return true
        var start: Vector2 = POSITIONS[str(train["from"])]
        var destination: Vector2 = POSITIONS[str(train["to"])]
        var length: float = start.distance_to(destination)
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
                score += 100 + mini(combo * 20, 200)
                message = "Верный маршрут! +%d" % (100 + mini(combo * 20, 200))
            else:
                mistakes += 1
                combo = 0
                message = "Не та станция! Осталось ошибок: %d" % maxi(lives - mistakes, 0)
                if mistakes >= lives:
                    _fail("Слишком много поездов не на своих станциях.")
            return false
        var choices: Array = ROUTES[arrived]
        var choice: int = int(switches.get(arrived, 0))
        train["from"] = arrived
        train["to"] = str(choices[choice])
        train["progress"] = 0.0
    return true

func _check_collisions() -> void:
    for i in range(trains.size()):
        for j in range(i + 1, trains.size()):
            var a: Dictionary = trains[i]
            var b: Dictionary = trains[j]
            if str(a["from"]) == str(b["from"]) and str(a["to"]) == str(b["to"]):
                if train_position(a).distance_to(train_position(b)) < 43.0:
                    _fail("Столкновение! Следи за быстрыми и грузовыми поездами.")
                    return

func _fail(reason: String) -> void:
    finished = true
    won = false
    failure_reason = reason
    message = reason

func train_position(train: Dictionary) -> Vector2:
    var start: Vector2 = POSITIONS[str(train["from"])]
    var destination: Vector2 = POSITIONS[str(train["to"])]
    return start.lerp(destination, float(train["progress"]))

func train_rotation(train: Dictionary) -> float:
    var start: Vector2 = POSITIONS[str(train["from"])]
    var destination: Vector2 = POSITIONS[str(train["to"])]
    return (destination - start).angle()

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
