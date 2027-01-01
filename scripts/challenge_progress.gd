extends RefCounted
## Offline records for optional modes. Kept apart from campaign/unlock and
## purchase data; visiting the game, losing or replaying never grants a stamp.
const PATH := "user://rail_challenges_v1.cfg"
const DAYS_IN_LOG := 35
const WEEK_GOAL := 3
var file := ConfigFile.new()
var path: String

func _init(location := PATH) -> void:
    path = location
    if file.load(path) != OK:
        file.clear()

static func day_number(unix_time: int) -> int:
    return floori(unix_time / 86400.0)

static func today() -> int:
    return day_number(int(Time.get_unix_time_from_system()))

static func week_start(day: int) -> int:
    return day - posmod(day + 3, 7) # 1970-01-01 was Thursday.

static func date_label(day: int) -> String:
    var date := Time.get_date_dict_from_unix_time(day * 86400)
    return "%02d.%02d" % [date.day, date.month]

func daily_best(day: int) -> int:
    return maxi(0, int(file.get_value("days", str(day), 0)))

func week_count(day: int) -> int:
    var count := 0
    var first := week_start(day)
    for offset in range(7):
        if file.has_section_key("days", str(first + offset)):
            count += 1
    return count

func badges() -> int:
    return file.get_section_keys("badges").size() if file.has_section("badges") else 0

func record_daily(day: int, score: int) -> void:
    file.set_value("days", str(day), maxi(daily_best(day), score))
    if week_count(day) >= WEEK_GOAL:
        file.set_value("badges", str(week_start(day)), true)
    var keys := file.get_section_keys("days")
    if keys.size() > DAYS_IN_LOG:
        var dates: Array[int] = []
        for key in keys:
            dates.append(int(key))
        dates.sort()
        for i in range(dates.size() - DAYS_IN_LOG):
            file.erase_section_key("days", str(dates[i]))
    file.save(path)

# 0.5.0 grouped the endless activity into rounds. Those achievements stay
# intact in the old section, but cumulative scores across resets cannot be a
# continuous-run record and a round is not the number of delivered trains.
func best_round() -> int:
    return maxi(0, int(file.get_value("endless", "round", 0)))

func legacy_endless_score() -> int:
    return maxi(0, int(file.get_value("endless", "score", 0)))

func best_delivered() -> int:
    return maxi(0, int(file.get_value("endless_continuous", "delivered", 0)))

func best_run_score() -> int:
    return maxi(0, int(file.get_value("endless_continuous", "score", 0)))

func record_endless(delivered: int, score: int) -> void:
    var count := maxi(best_delivered(), delivered)
    var points := maxi(best_run_score(), score)
    if count == best_delivered() and points == best_run_score():
        return
    file.set_value("endless_continuous", "delivered", count)
    file.set_value("endless_continuous", "score", points)
    file.save(path)
