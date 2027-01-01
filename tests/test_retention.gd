extends SceneTree
# Local model evidence: no campaign file, store, backend, or network is needed.
const Challenges = preload("res://scripts/challenge_progress.gd")
const Depot = preload("res://scripts/depot.gd")
var failures := 0
var checks := 0

func expect(ok: bool, message: String) -> void:
    checks += 1
    if not ok:
        failures += 1
        push_error(message)

func _initialize() -> void:
    var path := "user://test_challenges_" + str(Time.get_ticks_usec()) + ".cfg"
    var d = Challenges.new(path)
    var monday := Challenges.day_number(1704067200) # 2024-01-01 00:00 UTC
    expect(monday == Challenges.day_number(1704153599), "UTC day must stay fixed through last second")
    expect(monday + 1 == Challenges.day_number(1704153600), "next UTC day has a new seed")
    expect(Challenges.week_start(monday) == monday and Challenges.week_start(monday + 6) == monday, "one week runs Monday-Sunday")
    expect(d.daily_best(monday) == 0 and d.week_count(monday) == 0 and d.best_delivered() == 0, "fresh record")
    d.record_daily(monday, 150)
    d.record_daily(monday, 100)
    expect(d.daily_best(monday) == 150 and d.week_count(monday) == 1, "same-day replay does not farm stamps or replace high score")
    d.record_daily(monday + 3, 240)
    d.record_daily(monday + 6, 90)
    expect(d.week_count(monday) == 3 and d.badges() == 1, "three different, non-consecutive days earn one weekly badge")
    d.record_daily(monday + 6, 250)
    d.record_daily(monday + 7, 100)
    expect(d.badges() == 1 and d.week_count(monday + 7) == 1, "new week does not erase earned badge")
    # Load a real 0.5.0 save where "round" was not a count of trains.
    d.file.set_value("endless", "round", 3)
    d.file.set_value("endless", "score", 710)
    d.file.save(path)
    var legacy = Challenges.new(path)
    expect(legacy.best_delivered() == 0 and legacy.best_run_score() == 0, "legacy stage records must not count as continuous-run deliveries or scores")
    expect(legacy.best_round() == 3 and legacy.legacy_endless_score() == 710, "old achievements remain accessible")
    legacy.record_endless(24, 5100)
    legacy.record_endless(19, 5700)
    legacy.record_endless(12, 1000)
    var reload = Challenges.new(path)
    expect(reload.daily_best(monday + 6) == 250 and reload.best_delivered() == 24 and reload.best_run_score() == 5700, "separate best continuous score and train count survive restart")
    expect(reload.best_round() == 3 and reload.legacy_endless_score() == 710 and reload.badges() == 1, "legacy, daily and continuous records all preserve their own meaning")
    var depot = Depot.new("user://test_retention_no_depot_" + str(Time.get_ticks_usec()) + ".cfg")
    for item in Depot.FREE:
        var goal: int = Depot.FREE[item].stars
        expect(depot.available(item, goal), "free livery missing at threshold: " + item)
        if goal:
            expect(not depot.available(item, goal-1), "free livery unlocked prematurely: " + item)
            expect(Depot.next_livery(goal-1) == item, "nearest tangible reward before " + item)
    expect(Depot.next_livery(60) == "" and not depot.available("polar",60), "all campaign rewards acquired; no paid rights fabricated")
    DirAccess.remove_absolute(path)
    print("Retention model: %d checks, %d failures" % [checks, failures])
    quit(1 if failures else 0)
