extends RefCounted
## Deterministic levels. Spawn times are seconds from the start of the shift.
const SWAP_AFTER := 9
const MAX_LEVELS: int = 20
const STATIONS: Array[String] = ["RED", "YELLOW", "BLUE", "GREEN"]
const TITLES: Array[String] = [
    "Первый рейс", "Вторая платформа", "Экспресс", "Час пик",
    "Грузовой состав", "Островной узел", "Пружинная стрелка",
    "Обратный ход", "Тоннель", "Подземная линия",
    "Запас времени", "Длинная серия", "Связанные стрелки",
    "Зеркальный парк", "Пересадка", "Портовый узел",
    "Почтовый рейс", "Срочная доставка", "Смена путей",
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
    "После 9 рейсов станции сменят места.\nСверь фигуры, пока на путях перерыв."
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
    "После 9 рейсов станции поменяются местами."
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
const ORDERS := [
    ["RED", "YELLOW", "BLUE", "GREEN"],
    ["BLUE", "RED", "GREEN", "YELLOW"],
    ["YELLOW", "GREEN", "RED", "BLUE"],
    ["GREEN", "BLUE", "YELLOW", "RED"]
]

static func build(number: int) -> Dictionary:
    var level := clampi(number, 1, MAX_LEVELS)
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
    var wave: Array[Dictionary] = []
    var rng := RandomNumberGenerator.new()
    rng.seed = 9320 + level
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
            var left: bool = ORDERS[district].find(station) < 2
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
        "entries": entries, "direct": direct, "map": pair % MAPS.size(),
        "number": level, "district": DISTRICTS[district], "order": ORDERS[district],
        "title": TITLES[level - 1], "wave": wave,
        "lives": 1 if level == 1 else (2 if level < 8 else 3),
        "holds": 2 if level < 10 else 1,
        "spring": spring, "tunnel": tunnel, "reserve": level >= 11, "linked": linked,
        "swap": level >= 19, "lesson": LESSONS[pair],
        "intro": "К треугольнику ведёт правая ветка стрелки 2." if level == 2 else REMINDERS[pair]
    }
