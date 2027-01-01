extends Node
## Yandex Mobile Ads 8.8.0. SDK scripts are loaded only in an enabled Android build.
signal changed
signal closed(rewarded: bool)
signal interstitial_shown
const API := "res://addons/yandex_mobile_ads/api/"
const VIDEO := "rewarded"
const BREAK := "interstitial"
const RETRY_MS := 45000
const MAX_AGE_MS := 45 * 60 * 1000
var units := {}
var loaders := {}
var cached := {}
var loaded_at := {}
var retry_at := {}
var enabled := false
var initialized := false
var starting := false
var presenting := ""
var current
var serial := 0
var earned := false
var dismissed := false
var deadline := 0

func _ready() -> void:
    if not Engine.has_singleton("YandexMobileAds") or not ResourceLoader.exists(API+"yandex_ads.gd"):
        return
    for kind in [VIDEO,BREAK]:
        var unit := str(ProjectSettings.get_setting("monetization/yandex/"+kind,"")).strip_edges()
        if OS.is_debug_build():
            unit = "demo-%s-yandex" % kind
        if not unit.is_empty() and (OS.is_debug_build() or not unit.begins_with("demo-")):
            units[kind] = unit

func allow_ads(value: bool) -> void:
    enabled = value
    if not enabled:
        for item in cached.values():
            item.dispose()
        cached.clear()
        for loader in loaders.values():
            loader.cancel_loading()
        retry_at.clear()
        return
    if units.is_empty() or initialized or starting:
        return
    starting = true
    var sdk = load(API+"yandex_ads.gd")
    sdk.set_location_tracking(false)
    sdk.set_user_consent(false)
    if sdk.initialize(_initialized) != OK:
        starting = false

func _initialized() -> void:
    initialized = true
    starting = false
    for kind in units:
        var loader = load(API+"yandex_"+kind+"_ad_loader.gd").new()
        loaders[kind] = loader
        loader.ad_loaded.connect(_loaded.bind(kind))
        loader.ad_failed_to_load.connect(_load_failed.bind(kind))
        _preload(kind)

func _preload(kind: String) -> void:
    if not enabled or not loaders.has(kind):
        return
    var request = load(API+"yandex_ad_request.gd").new(units[kind])
    retry_at[kind] = Time.get_ticks_msec() + RETRY_MS
    if loaders[kind].load_ad(request) != OK:
        _load_failed(null,kind)

func _load_failed(_error, kind: String) -> void:
    retry_at[kind] = Time.get_ticks_msec() + RETRY_MS

func _loaded(ad, kind: String) -> void:
    if not enabled:
        ad.dispose()
        return
    cached[kind] = ad
    loaded_at[kind] = Time.get_ticks_msec()
    changed.emit()

func available(kind: String) -> bool:
    return enabled and presenting == "" and cached.has(kind) and Time.get_ticks_msec()-loaded_at[kind] < MAX_AGE_MS

func present(kind: String) -> bool:
    if not available(kind):
        return false
    current = cached[kind]
    cached.erase(kind)
    presenting = kind
    serial += 1
    earned = false
    dismissed = false
    deadline = Time.get_ticks_msec() + 180000
    current.ad_dismissed.connect(_dismissed.bind(serial))
    current.ad_failed_to_show.connect(_failed.bind(serial))
    if kind == VIDEO:
        current.ad_rewarded.connect(_reward.bind(serial))
    if current.show() != OK:
        _finish(false,serial)
    return true

func _reward(_info, token: int) -> void:
    if token == serial and presenting == VIDEO:
        earned = true
        if dismissed:
            _finish(true,token)

func _dismissed(token: int) -> void:
    if token != serial or presenting == "" or dismissed:
        return
    dismissed = true
    if presenting == BREAK:
        interstitial_shown.emit()
    if presenting == VIDEO and not earned:
        # Yandex may deliver ad_rewarded after ad_dismissed.
        deadline = Time.get_ticks_msec() + 3000
    else:
        _finish(earned,token)

func _failed(_error, token: int) -> void:
    _finish(false,token)

func _finish(success: bool, token: int) -> void:
    if token != serial or presenting == "":
        return
    var kind := presenting
    presenting = ""
    current.dispose()
    current = null
    _preload(kind)
    closed.emit(success)

func _process(_delta: float) -> void:
    var now := Time.get_ticks_msec()
    if presenting != "" and now >= deadline:
        _finish(earned,serial)
    if not enabled or not initialized:
        return
    for kind in loaders:
        if cached.has(kind) and now-loaded_at[kind] >= MAX_AGE_MS:
            cached[kind].dispose()
            cached.erase(kind)
            changed.emit()
        if not cached.has(kind) and kind != presenting and now >= retry_at.get(kind,0):
            loaders[kind].cancel_loading()
            _preload(kind)

func _exit_tree() -> void:
    allow_ads(false)
    if current != null:
        current.dispose()
    for loader in loaders.values():
        loader.dispose()
