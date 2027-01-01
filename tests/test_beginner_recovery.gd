extends SceneTree
const Scene = preload("res://scenes/main.tscn")
const PlayStats = preload("res://scripts/play_stats.gd")
var failures := 0
func _initialize() -> void:
    _run.call_deferred()
func check(ok: bool, label: String) -> void:
    if not ok:
        failures += 1
    print(("PASS: " if ok else "FAIL: ") + label)
func _run() -> void:
    var ui = Scene.instantiate()
    root.add_child(ui)
    ui.audio.enabled = false
    ui.stats = PlayStats.new("user://beginner_policy_test.cfg")
    ui.progress_data = {"unlocked": 1, "best": {}, "completed": 0}
    ui._start_level(1)
    # Deliberately send first train to the wrong station.
    ui._act("J2")
    for i in range(120):
        ui._process(0.1)
        if not ui.board.guide.is_empty(): ui._act(ui.board.guide)
        if ui.mode == "result":
            break
    check(ui.mode == "result" and ui.game.can_revive(), "First wrong route reaches a recoverable result")
    check(ui._can_continue(), "Brand-new player receives a free retry opportunity without ad network")
    ui._act("revive")
    check(ui.mode == "playing" and ui.game.revived and not ui.game.finished, "Free chance restores one life and resumes real scene")
    check(not ui.game.can_revive() and ui.pending_action == "", "Recovery is one time and does not request ads")
    ui._start_level(1)
    ui._act("J2")
    for i in range(120):
        ui._process(0.1)
        if not ui.board.guide.is_empty(): ui._act(ui.board.guide)
        if ui.mode == "result": break
    check(ui.mode == "result", "Fresh attempt remains recoverable")
    ui.progress_data.completed = 1
    check(not ui._can_continue(), "Replaying completed lesson does not grant another free learning chance")
    ui.free()
    DirAccess.remove_absolute(ProjectSettings.globalize_path("user://beginner_policy_test.cfg"))
    print("BEGINNER POLICY RESULT: %d failures" % failures)
    quit(1 if failures else 0)
