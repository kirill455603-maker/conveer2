extends RefCounted
## Pure, session-local policy; optional rewarded ads are not routed here.
const PROTECTED_SHIFTS := 10
const REQUIRED_WINS := 3
const MIN_GAP_MS := 180000

var _last_result := -1
var _counted_shifts := {}
var _wins := 0
var _last_shown_ms := 0
var _offered_id := -1
var _offered_ms := 0

## Call once on leaving a result, not when it opens. The caller supplies an
## increasing attempt ID and monotonic foreground time since this session began.
## first_win is captured against the campaign save *before* recording the win.
func on_result(result_id: int, campaign: bool, shift: int, won: bool, first_win: bool,
        advance: bool, active_ms: int, ads_removed: bool = false) -> bool:
    if result_id <= _last_result:
        return false
    _last_result = result_id
    _offered_id = -1
    if not campaign or not won or not first_win or shift <= PROTECTED_SHIFTS:
        return false
    if _counted_shifts.has(shift):
        return false
    _counted_shifts[shift] = true
    _wins = mini(_wins + 1, REQUIRED_WINS)
    if not advance or ads_removed or _wins < REQUIRED_WINS or active_ms - _last_shown_ms < MIN_GAP_MS:
        return false
    _offered_id = result_id
    _offered_ms = active_ms
    return true

## Invoke only for an SDK-confirmed display of this exact interstitial.
## An unavailable ad, failure, timeout, or reward does not consume any wins.
func confirm_shown(result_id: int, active_ms: int) -> bool:
    if _offered_id < 0 or result_id != _offered_id or active_ms < _offered_ms:
        return false
    _offered_id = -1
    _wins = 0
    _last_shown_ms = active_ms
    return true
