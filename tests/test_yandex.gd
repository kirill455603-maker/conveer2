extends SceneTree
## Exercise the official GDScript wrappers with a local substitute for the Android singleton.
const Ads = preload("res://scripts/ads.gd")
class Bridge:
    extends Object
    signal initialization_completed
    signal fullscreen_event(loader_id,ad_id,event,data)
    var requests := {}
    var shown := []
    var destroyed := []

    func set_location_tracking(_enabled): pass
    func set_user_consent(_consent): pass
    func is_initialized(): return true
    func initialize():
        initialization_completed.emit()
        return OK

    func fullscreen_create_loader(kind):
        return 1 if kind == "rewarded" else 2

    func fullscreen_load(id,request_id,data):
        requests[id] = data.ad_unit_id
        fullscreen_event.emit(id,id*100+request_id,"loaded",{"request_id":request_id})
        return OK

    func fullscreen_show(id):
        shown.append(id)
        return OK

    func fullscreen_destroy_ad(id): destroyed.append(id)
    func fullscreen_destroy_loader(_id): pass
    func fullscreen_cancel_loading(_id): pass

var results := []
func _initialize():
    _run.call_deferred()

func _run():
    if not ResourceLoader.exists(Ads.API+"yandex_ads.gd"):
        push_error("Install the Yandex addon before running this integration test")
        quit(1)
        return
    var bridge := Bridge.new()
    Engine.register_singleton("YandexMobileAds",bridge)
    var ads := Ads.new()
    root.add_child(ads)
    ads.closed.connect(func(value): results.append(value))
    ads.allow_ads(true)
    assert(bridge.requests == {1:"demo-rewarded-yandex",2:"demo-interstitial-yandex"})
    assert(ads.present(Ads.VIDEO))
    bridge.fullscreen_event.emit(1,101,"dismissed",{})
    bridge.fullscreen_event.emit(1,101,"rewarded",{"amount":1,"type":"life"})
    assert(ads.available(Ads.VIDEO))
    assert(ads.present(Ads.BREAK))
    bridge.fullscreen_event.emit(2,201,"dismissed",{})
    assert(bridge.shown == [101,201] and results == [true,false])
    assert(bridge.destroyed.has(101) and bridge.destroyed.has(201))
    ads.free()
    Engine.unregister_singleton("YandexMobileAds")
    bridge.free()
    await process_frame
    print("PASS: Yandex Mobile Ads wrappers")
    quit()
