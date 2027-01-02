extends RefCounted
## Deterministic levels. Spawn times are seconds from the start of the shift.
const SWAP_AFTER := 9
const MAX_LEVELS: int = 20
const STATIONS: Array[String] = ["RED", "YELLOW", "BLUE", "GREEN"]
const EXTRA_STATIONS: Array[String] = ["PURPLE", "ORANGE", "PINK", "TEAL"]
const TITLES: Array[String] = [
    "Первый рейс", "Вторая платформа", "Экспресс", "Час пик",
    "Грузовой состав", "Островной узел", "Пружинная стрелка",
    "Обратный ход", "Тоннель", "Подземная линия",
    "Запас времени", "Длинная серия", "Связанные стрелки",
    "Зеркальный парк", "Пересадка", "Портовый узел",
    "Почтовый рейс", "Срочная доставка", "Обмен станций",
    "Главный диспетчер"
]

# Each pair teaches one rule, then combines it with earlier ones.
const LESSONS := [
    "Сверяй фигуры поездов и станций.",
    "Поезд с полосками едет быстрее.\nСледи за очередью внизу экрана.",
    "Поезд с вагоном едет медленнее.\nНе переводи стрелку раньше времени.",
    "После проезда поезда стрелка 1\nсама возвращается влево.",
    "После стрелки 1 знак поезда скроется.\nЗапомни его до выхода из тоннеля.",
    "Каждые 5 верных рейсов подряд дают\nещё одно стоп-время. В запасе до 2.",
    "Стрелки 2 и 3 меняют путь вместе\nи всегда смотрят в разные стороны.",
    "Два знака на поезде ведут на одну ветку.\nПосле стрелки 1 останется нужный знак.",
    "Нажми на конверт до прибытия поезда.\nВерная доставка принесёт ещё 150 очков.",
    "После 9-го отправления пути освободят.\nДве пары станций поменяются местами."
]
const REMINDERS := [
    "Сверяй фигуры поездов и станций.",
    "Полоски на поезде — это быстрый экспресс.",
    "С вагоном поезд едет медленнее.",
    "Стрелка 1 возвращается влево.",
    "Запомни знак до входа в тоннель.",
    "Серия из 5 рейсов даёт стоп-время.",
    "Стрелки 2 и 3 работают в паре.",
    "После стрелки 1 останется один знак.",
    "Конверт до прибытия даёт ещё 150 очков.",
    "После 9 отправлений две пары станций обменяются."
]

# The three forks and the four platform heights, in map order.
const MAPS := [
    [Vector2(360,785),Vector2(180,535),Vector2(540,535),[330,330,330,330]],
    [Vector2(423,740),Vector2(219,577),Vector2(545,499),[375,313,342,307]],
    [Vector2(310,755),Vector2(159,508),Vector2(499,593),[310,344,322,386]],
    [Vector2(360,738),Vector2(137,567),Vector2(583,567),[381,313,313,381]],
    [Vector2(360,796),Vector2(236,526),Vector2(484,526),[310,353,353,310]]
]
const APPROACHES := ["SPAWN","WEST","EAST","WEST","SPAWN","EAST","SPAWN","EAST","WEST"]
const ENTRY_NAMES := {"SPAWN":"Снизу","WEST":"Слева","EAST":"Справа"}
const DISTRICTS := ["Центр", "Острова", "Парк", "Порт"]
# Enumerate all 24 permutations deterministically (four choices, then three, then two).
# Ordered blocks are not used in play: a stride coprime to 24 prevents a four-map cycle.
static func _station_order(serial: int) -> Array[String]:
    var index := posmod(serial, 24)
    var pool: Array[String] = STATIONS.duplicate()
    var result: Array[String] = []
    for stride: int in [6, 2, 1, 1]:
        result.append(pool.pop_at(floori(float(index) / stride)))
        index %= stride
    return result

static func build(number: int) -> Dictionary:
    var level := clampi(number, 1, MAX_LEVELS)
    var serial := 0 if level <= 2 else (level - 2) * 7
    return _assemble(level, ((level - 1) >> 1) % MAPS.size(), _station_order(serial), 9320 + level)

# seed is supplied by the caller: a UTC day key or a saved run seed, never a clock here.
# Replays use identical entrance, station and timetable rules on every device.
static func build_challenge(mode: String, seed_value: int, round_number: int = 1) -> Dictionary:
    if mode not in ["daily", "endless"]:
        return {}
    var stage := 1 if mode == "daily" else maxi(1, round_number)
    var from_zero := stage - 1
    var rank := posmod(seed_value, 24) + posmod(from_zero, 24) * 7
    var map_index := (posmod(seed_value, MAPS.size()) + posmod(from_zero, MAPS.size())) % MAPS.size()
    var archetype: int
    var count: int
    if mode == "daily":
        # A compact route puzzle; access never depends on a late campaign purchase/unlock.
        const DAILY := [3, 5, 6, 7, 8, 11]
        archetype = DAILY[posmod(seed_value, DAILY.size())]
        count = 10 + posmod(seed_value, 3)
    else:
        const INTRO := [3, 4, 5, 7, 8, 11, 13, 15, 17]
        const ADVANCED := [16, 18, 19, 20, 13, 15, 17]
        archetype = INTRO[from_zero] if from_zero < INTRO.size() else ADVANCED[posmod(from_zero - INTRO.size(), ADVANCED.size())]
        # Never allocate an unbounded 'infinite' wave; the next round starts on a cleared board.
        count = 6 + 2 * mini(from_zero, 6)
    # Mixing keeps nearby seeds useful but never perturbs global random state.
    var wave_seed := posmod(seed_value, 2147483647) * 48271 + posmod(from_zero, 2147483647) * 8191
    var cfg := _assemble(archetype, map_index, _station_order(rank), wave_seed, count)
    cfg.mode = mode
    cfg.seed = seed_value
    cfg.round = stage
    cfg.title = "Смена дня" if mode == "daily" else "Раунд %d" % stage
    return cfg

# One complete, precomputed expanding network. No live edge is ever replaced.
static func build_endless(seed_value: int, completed_campaign: int = MAX_LEVELS) -> Dictionary:
    var layout := _assemble(8, posmod(seed_value, MAPS.size()), _station_order(posmod(seed_value, 24)), 0, 6)
    layout.mode = "endless"
    layout.seed = seed_value
    layout.continuous = true
    layout.title = "Без конца"
    layout.intro = "Сверяй фигуры поездов и станций."
    layout.spring = false
    layout.reserve = false
    layout.campaign_completed = clampi(completed_campaign, 0, MAX_LEVELS)
    for i in range(EXTRA_STATIONS.size()):
        layout.order.append(EXTRA_STATIONS[posmod(seed_value + i, EXTRA_STATIONS.size())])
    layout.holds = 2
    layout.lives = 3
    layout.wave.clear()
    return layout

static func _assemble(level: int, map_index: int, order: Array[String], wave_seed: int, count_override := 0) -> Dictionary:
    var pair := (level - 1) >> 1
    var district := floori((level - 1) / 5.0)
    var spring := level in [7, 8, 10, 12, 16, 18]
    var tunnel := level in [9, 10, 12, 14, 20]
    var linked := level in [13, 14, 20]
    var transfer := level in [15, 16, 18, 19]
    var entries := {"SPAWN":"J1"}
    if level >= 3:
        entries.WEST = "J1"
    if level >= 5:
        entries.EAST = "J1"
    # On these maps the outside lines bypass the central fork.
    var direct := level in [8, 10, 12, 14, 16, 18, 20]
    if direct:
        entries = {"SPAWN":"J1", "WEST":"J2", "EAST":"J3"}
    var destinations: Array[String] = ["RED", "BLUE"]
    if level >= 2:
        destinations.append("YELLOW")
    if level >= 3:
        destinations.append("GREEN")
    var count := mini(4 + level * 2, 18)
    # Pull back on the first shift of each pair. A linked fork needs
    # a clear decision window even when a fast train follows a slow one.
    var interval := maxf(1.8, 3.9 - level * 0.15)
    if level >= 7 and level % 2:
        interval += 0.3
        if level < 19:
            count -= 3
    if count_override > 0:
        count = count_override
    var wave: Array[Dictionary] = []
    var rng := RandomNumberGenerator.new()
    rng.seed = wave_seed
    var bag: Array[String] = []
    var at := 1.1
    for i in range(count):
        var station := destinations[i % destinations.size()]
        if level >= 4:
            if bag.is_empty():
                bag = destinations.duplicate()
            var index := rng.randi_range(0, bag.size()-1)
            if i > 0 and bag[index] == wave.back().target:
                index = (index+1) % bag.size()
            station = bag.pop_at(index)
        var kind := "local"
        if level >= 3 and i % 4 == 2:
            kind = "express"
        elif level >= 5 and i % 5 == 1:
            kind = "cargo"
        var speed := 148.0 + minf(level * 3.0, 44.0)
        if kind == "express":
            speed += 55.0
        elif kind == "cargo":
            speed -= 26.0
        var dual := transfer and i % 3 == 0
        var entry: String = APPROACHES[(i+level) % APPROACHES.size()]
        if level < 5:
            entry = "WEST" if level >= 3 and (i+level) % 2 else "SPAWN"
        if direct:
            var left: bool = order.find(station) < 2
            if level >= 19 and i >= SWAP_AFTER:
                left = not left
            entry = "SPAWN" if dual or i % 3 == 1 else ("WEST" if left else "EAST")
        if i > 0:
            at += interval
        if level >= 19 and i == SWAP_AFTER:
            at += 6.0
        wave.append({
            "at": at, "target": station, "speed": speed, "kind": kind,
            "transfer": dual, "entry": entry,
            "mail": level >= 17 and i % 4 == 1
        })
    return {
        "entries": entries, "direct": direct, "map": map_index,
        "number": level, "district": DISTRICTS[district], "order": order,
        "title": TITLES[level - 1], "wave": wave,
        "lives": 1 if level == 1 else (2 if level < 8 else 3),
        "holds": 2 if level < 10 else 1,
        "spring": spring, "tunnel": tunnel, "reserve": level >= 11, "linked": linked,
        "swap": level >= 19, "lesson": LESSONS[pair],
        "intro": "К треугольнику ведёт правая ветка стрелки 2." if level == 2 else REMINDERS[pair]
    }
