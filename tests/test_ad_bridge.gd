extends SceneTree
const Ads = preload("res://scripts/ads.gd")
class FakeAd:
    signal ad_dismissed
    signal ad_failed_to_show(error)
    signal ad_rewarded(info)
    var result := OK
    func show() -> int: return result
    func dispose() -> void: pass
var shown := 0
var failures := 0
func _initialize() -> void: _run.call_deferred()
func check(ok: bool, label: String) -> void:
    if not ok: failures += 1
    print(("PASS: " if ok else "FAIL: ") + label)
func _run() -> void:
    var ads = Ads.new()
    root.add_child(ads)
    ads.allow_ads(true)
    if ads.has_signal("interstitial_shown"):
        ads.connect("interstitial_shown",func(): shown += 1)
    var ok_ad = FakeAd.new()
    ads._loaded(ok_ad,Ads.BREAK)
    check(ads.present(Ads.BREAK), "Interstitial request accepted")
    check(shown == 0,"Request alone does not confirm display")
    ok_ad.ad_dismissed.emit()
    ok_ad.ad_dismissed.emit()
    check(shown == 1,"Confirmed dismissal records exactly one displayed interstitial")
    var bad_ad = FakeAd.new()
    bad_ad.result = ERR_UNAVAILABLE
    ads._loaded(bad_ad,Ads.BREAK)
    ads.present(Ads.BREAK)
    check(shown == 1,"Synchronous show failure cannot confirm display")
    var video = FakeAd.new()
    ads._loaded(video,Ads.VIDEO)
    ads.present(Ads.VIDEO)
    video.ad_rewarded.emit(null)
    video.ad_dismissed.emit()
    check(shown == 1,"Optional rewarded video is not an interstitial")
    ads.free()
    print("AD BRIDGE RESULT: %d failures" % failures)
    quit(1 if failures else 0)
