extends RefCounted
## Only the livery preference is local. Paid access comes from the store.
signal changed
const PRODUCT := "polar_train"
const ADAPTER := "res://scripts/rustore_pay.gd"
const GOAL := 12
const SETTINGS := "user://depot.cfg"
var selected := "classic"
var owned := false
var price := ""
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
    provider.synced.connect(_synced)
    provider.failed.connect(_failed)
    restore()

func restore() -> void:
    if provider == null or busy:
        return
    busy = true
    deadline = Time.get_ticks_msec() + 30000
    price = ""
    status = "Проверяем покупки…"
    changed.emit()
    provider.sync(PRODUCT)

func buy() -> void:
    if provider == null or busy or owned or price.is_empty():
        return
    busy = true
    deadline = Time.get_ticks_msec() + 300000
    status = "Ожидаем ответ RuStore…"
    changed.emit()
    provider.buy(PRODUCT)

func poll_timeout() -> void:
    if busy and Time.get_ticks_msec() >= deadline:
        # Only allow checking receipts again, never retry a payment automatically.
        _failed()

func _synced(has_product: bool, amount: String) -> void:
    owned = has_product
    busy = false
    price = "" if owned else amount
    status = "" if owned or price != "" else "Покупка сейчас недоступна"
    changed.emit()

func _failed() -> void:
    busy = false
    price = ""
    status = "Покупка не подтверждена. Проверь покупки."
    changed.emit()

func available(key: String, stars: int) -> bool:
    return key == "classic" or (key == "amber" and stars >= GOAL) or (key == "polar" and owned)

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
