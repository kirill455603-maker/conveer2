extends RefCounted
## Only the livery preference is local. Paid access comes from the store.
signal changed
const PRODUCT := "polar_train"
const REMOVE_ADS := "remove_ads"
const PRODUCTS := [PRODUCT, REMOVE_ADS]
const ADAPTER := "res://scripts/rustore_pay.gd"
const GOAL := 12
# Earned from campaign stars; no claims, purchases or expiring rewards.
const FREE := {
    "classic": {"stars": 0, "title": "Классика"},
    "amber": {"stars": GOAL, "title": "Янтарь"},
    "jade": {"stars": 24, "title": "Малахит"},
    "cobalt": {"stars": 36, "title": "Кобальт"},
    "sunset": {"stars": 48, "title": "Закат"},
    "comet": {"stars": 60, "title": "Комета"},
}
const SETTINGS := "user://depot.cfg"
var selected := "classic"
var rights := {}
var prices := {}
var verified := false
var status := ""
var busy := false
var deadline := 0
var provider
var settings_path: String

func _init(path := SETTINGS) -> void:
    settings_path = path
    var cfg := ConfigFile.new()
    if cfg.load(path) == OK:
        selected = str(cfg.get_value("depot","skin","classic"))

func connect_android() -> void:
    if Engine.has_singleton("RuStoreGodotPay") and Engine.has_singleton("RuStoreGodotCore") and ResourceLoader.exists(ADAPTER):
        attach(load(ADAPTER).new())

func attach(client) -> void:
    provider = client
    provider.receipts.connect(_receipts)
    provider.synced.connect(_synced)
    provider.failed.connect(_failed)
    restore()

func restore() -> void:
    if provider == null or busy:
        return
    busy = true
    deadline = Time.get_ticks_msec() + 30000
    prices.clear()
    status = "Проверяем покупки…"
    changed.emit()
    provider.sync(PRODUCTS)

func owns(id: String) -> bool:
    return rights.has(id)

func price(id: String) -> String:
    return prices.get(id,"")

func buy(id := PRODUCT) -> void:
    if provider == null or busy or not id in PRODUCTS or owns(id) or price(id).is_empty():
        return
    busy = true
    deadline = Time.get_ticks_msec() + 300000
    status = "Ожидаем ответ RuStore…"
    changed.emit()
    provider.buy(id)

func poll_timeout() -> void:
    if busy and Time.get_ticks_msec() >= deadline:
        # Only allow checking receipts again, never retry a payment automatically.
        _failed()

func _receipts(confirmed: Dictionary) -> void:
    verified = true
    rights = confirmed.duplicate()
    changed.emit()

func _synced(amounts: Dictionary) -> void:
    busy = false
    prices = amounts.duplicate()
    status = "" if not prices.is_empty() or rights.size() == PRODUCTS.size() else "Покупки сейчас недоступны"
    changed.emit()

func _failed() -> void:
    busy = false
    prices.clear()
    status = "Покупка не подтверждена. Проверь покупки."
    changed.emit()

func available(key: String, stars: int) -> bool:
    if key == "polar":
        return owns(PRODUCT)
    return FREE.has(key) and stars >= int(FREE[key].stars)

static func next_livery(stars: int) -> String:
    for key in FREE:
        if int(FREE[key].stars) > stars:
            return key
    return ""

func current(stars: int) -> String:
    return selected if available(selected, stars) else "classic"

func select(key: String, stars: int) -> void:
    if not available(key, stars):
        return
    selected = key
    var cfg := ConfigFile.new()
    cfg.set_value("depot","skin",key)
    cfg.save(settings_path)
    changed.emit()
