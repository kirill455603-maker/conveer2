extends RefCounted
## Deterministic levels. Spawn times are seconds from the start of the shift.
const MAX_LEVELS: int = 20
const STATIONS: Array[String] = ["RED", "YELLOW", "BLUE", "GREEN"]
const TITLES: Array[String] = [
    "Первый рейс", "Вторая платформа", "Четыре пути", "Час пик",
    "Срочная доставка", "Тяжёлый состав", "Утренний экспресс",
    "Плотный график", "Три решения", "Большой узел",
    "Ночной рейс", "Сбой расписания", "Точный расчёт",
    "Жаркий перегон", "Поезда без паузы", "Диспетчерская",
    "Опасный интервал", "Последний вагон", "Все направления",
    "Главный диспетчер"
]

# Physical order from left to right. Each district changes the routing puzzle.
const DISTRICTS := ["Центр", "Острова", "Парк", "Порт"]
const ORDERS := [
    ["RED", "YELLOW", "BLUE", "GREEN"],
    ["BLUE", "RED", "GREEN", "YELLOW"],
    ["YELLOW", "GREEN", "RED", "BLUE"],
    ["GREEN", "BLUE", "YELLOW", "RED"]
]

static func build(number: int) -> Dictionary:
    var level: int = clampi(number, 1, MAX_LEVELS)
    var destinations: Array[String] = ["RED", "BLUE"]
    if level >= 2:
        destinations.append("YELLOW")
    if level >= 3:
        destinations.append("GREEN")
    var count: int = mini(4 + level * 2, 18)
    var interval: float = maxf(1.5, 3.9 - float(level) * 0.15)
    var wave: Array[Dictionary] = []
    var district := floori((level - 1) / 5.0)
    var rng := RandomNumberGenerator.new()
    rng.seed = 9320 + level
    var bag: Array[String] = []
    for i in range(count):
        # No identical consecutive destinations. In particular a cargo train
        # and a following express must be able to diverge at the last fork.
        var station := destinations[i % destinations.size()]
        if level >= 4:
            if bag.is_empty():
                bag = destinations.duplicate()
            var index := rng.randi_range(0, bag.size()-1)
            if i > 0 and bag[index] == wave.back().target:
                index = (index+1) % bag.size()
            station = bag.pop_at(index)
        var kind: String = "local"
        if level >= 4 and i % 4 == 2:
            kind = "express"
        elif level >= 6 and i % 5 == 1:
            kind = "cargo"
        var speed: float = 148.0 + minf(float(level * 3), 44.0)
        if kind == "express":
            speed += 55.0
        elif kind == "cargo":
            speed -= 26.0
        wave.append({
            "at": 1.1 + float(i) * interval,
            "target": station,
            "speed": speed,
            "kind": kind
        })
    return {
        "number": level,
        "district": DISTRICTS[district],
        "order": ORDERS[district],
        "title": TITLES[level - 1],
        "wave": wave,
        "lives": 1 if level == 1 else (2 if level < 8 else 3),
        "holds": 2 if level < 10 else 1,
        "intro": _hint(level)
    }

static func _hint(level: int) -> String:
    if level == 1:
        return "Первый поезд едет к кругу. Путь уже верный."
    if level == 2:
        return "К треугольнику ведёт правая ветка стрелки 2."
    if level == 3:
        return "Четыре станции. Планируй сразу два переключения."
    if level == 4:
        return "Экспресс быстрее обычного поезда. Не пропусти его!"
    if level == 6:
        return "Грузовой поезд медленнее. Следи за интервалом."
    return "Сверяй фигуры поездов и станций."
