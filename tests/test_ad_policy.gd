extends SceneTree
## Campaign interstitial decisions. Times are milliseconds of active foreground time.
const POLICY := "res://scripts/ad_policy.gd"
var checks := 0
var failures := 0

func check(condition: bool, label: String) -> void:
    checks += 1
    if not condition:
        failures += 1
        push_error("FAIL: " + label)

func _initialize() -> void:
    _run.call_deferred()

func _run() -> void:
    check(ResourceLoader.exists(POLICY), "Campaign ad policy exists")
    if failures > 0:
        quit(1)
        return
    var script = load(POLICY)
    var p = script.new()
    for shift in range(1, 11):
        check(not p.on_result(shift, true, shift, true, true, true, 600000), "No interstitial on tutorial shift %d" % shift)
    check(not p.on_result(11, true, 11, true, true, true, 600000), "Tutorial wins do not fill the counter")
    check(not p.on_result(12, true, 12, true, true, true, 600000), "Two post-tutorial wins are not enough")
    check(p.on_result(13, true, 13, true, true, true, 600000), "Third unique post-tutorial win may show")

    p = script.new()
    check(not p.confirm_shown(-1, 200000), "No confirmation before an offer")
    check(not p.on_result(1, true, 11, true, true, true, 0), "No startup ad on higher-level accounts")
    check(not p.on_result(2, true, 12, true, true, true, 1), "No ad on the second win")
    check(not p.on_result(3, true, 13, true, true, true, 179999), "First gap uses active session time, not just win count")
    check(not p.on_result(3, true, 13, true, true, true, 180000), "A denied result cannot be promoted on a second tap")
    check(p.on_result(4, true, 14, true, true, true, 180000), "First ad permitted exactly at 180 active seconds")
    check(not p.on_result(4, true, 14, true, true, true, 180000), "Only one decision on an offered result")
    check(not p.confirm_shown(3, 180001), "A stale SDK callback cannot consume a new offer")
    check(not p.confirm_shown(4, 179999), "A timestamp before the offer cannot confirm it")
    check(p.confirm_shown(4, 185000), "Only confirmed SDK display consumes the offer")
    check(not p.confirm_shown(4, 195000), "Duplicate confirmation does not extend cooldown")
    check(not p.on_result(5, true, 15, true, true, true, 190000), "First win after a display is insufficient")
    check(not p.on_result(6, true, 16, true, true, true, 200000), "Second win after a display is insufficient")
    check(not p.on_result(7, true, 17, true, true, true, 364999), "Three wins cannot shorten the post-display cooldown")
    check(p.on_result(8, true, 18, true, true, true, 365000), "Post-display gap includes exactly 180 active seconds")

    p = script.new()
    check(not p.on_result(1, true, 11, true, true, true, 210000), "First win counted")
    check(not p.on_result(2, true, 11, true, true, true, 210000), "A repeated shift cannot be counted under a new ID")
    check(not p.on_result(3, false, 12, true, true, true, 210000), "Daily/endless win never counts")
    check(not p.on_result(4, true, 12, false, true, true, 210000), "Loss does not count")
    check(not p.on_result(5, true, 12, true, false, true, 210000), "Pre-session replay does not count")
    check(not p.on_result(6, true, 12, true, true, true, 210000), "All those ineligible cases still leave only two wins")
    check(not p.on_result(7, true, 13, true, true, false, 210000), "Retry/menu/levels are never interstitial transitions")
    check(not p.on_result(7, true, 13, true, true, true, 210000), "A changed action on the same result is ignored")
    check(not p.on_result(8, true, 14, false, false, true, 210000), "Even with enough wins, never show on loss")
    check(not p.on_result(9, false, 21, true, true, true, 210000), "Even with enough wins, never show in side modes")
    check(not p.on_result(10, true, 13, true, false, true, 210000), "Even with enough wins, never show on replay")
    check(not p.on_result(11, true, 14, true, true, true, 210000, true), "No forced ads for ad removal")
    check(p.on_result(12, true, 15, true, true, true, 210000), "Eligible transition after a real win")
    # Simulate unavailable/failed SDK: do not call confirm_shown().
    check(p.on_result(13, true, 16, true, true, true, 211000), "Unavailable ad does not reset progress or start cooldown")
    check(not p.confirm_shown(12, 211000), "Expired offer cannot consume the next one")
    check(not p.on_result(12, true, 17, true, true, true, 211000), "Out-of-order result is ignored")
    check(p.confirm_shown(13, 211000), "A valid pending confirmation survives stale callbacks")
    check(not p.on_result(14, true, 17, true, true, true, 500000), "Enough time alone cannot buy a new ad")
    check(not p.on_result(15, true, 18, true, true, true, 500000), "Successful display restores the three-win requirement")
    check(p.on_result(16, true, 19, true, true, true, 500000), "Three new wins after actual display qualify")
    print("AD POLICY: %d checks, %d failures" % [checks, failures])
    quit(1 if failures > 0 else 0)
