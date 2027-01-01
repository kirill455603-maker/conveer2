extends RefCounted
## Deterministic, reproducible levels. All times are seconds from the first train.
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
    for i in range(count):
        var station: String = destinations[(i * 3 + (level - 1) + int(i / 3)) % destinations.size()]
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
        "title": TITLES[level - 1],
        "wave": wave,
        "lives": 1 if level == 1 else (2 if level < 8 else 3),
        "holds": 2 if level < 10 else 1,
        "intro": _hint(level)
    }

static func _hint(level: int) -> String:
    if level == 1:
        return "Нажимай на стрелки, чтобы отправлять поезда к станциям."
    if level == 2:
        return "Теперь открыта жёлтая станция. Следи за второй стрелкой!"
    if level == 3:
        return "Четыре станции. Планируй сразу два переключения."
    if level == 4:
        return "Экспресс быстрее обычного поезда. Не пропусти его!"
    if level == 6:
        return "Грузовой состав медленный. Опасайся догоняющих поездов."
    return "Проводи составы по цветам и избегай столкновений."
