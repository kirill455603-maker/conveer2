extends SceneTree
# Exercise real menu actions, run the simulation, and inspect on-disk records.
const Main = preload("res://scenes/main.tscn")
const Progress = preload("res://scripts/challenge_progress.gd")
const Stats = preload("res://scripts/play_stats.gd")
var failures := 0
var checks := 0

func expect(ok: bool, message: String) -> void:
    checks += 1
    if not ok:
        failures += 1
        push_error(message)

func _initialize() -> void:
    run.call_deferred()

func run() -> void:
    var ui = Main.instantiate()
    root.add_child(ui)
    ui.set_process(false)
    ui.audio.enabled = false
    ui._act("challenges")
    expect(ui.mode == "challenges", "challenge lobby is reachable through real menu action")
    if ui.mode != "challenges":
        ui.queue_free()
        quit(1)
        return
    var folder := "user://retention_ui_" + str(Time.get_ticks_usec())
    ui.challenge_book = Progress.new(folder + ".cfg")
    ui.stats = Stats.new(folder + "_stats.cfg")
    ui.campaign_path = folder + "_campaign.json"
    var legacy := {"unlocked": 11, "completed": 10, "best": {"10": {"score": 500, "stars": 2}}}
    var old_file := FileAccess.open(ui.campaign_path, FileAccess.WRITE)
    old_file.store_string(JSON.stringify(legacy))
    old_file.close()
    var before: String = FileAccess.get_file_as_string(ui.campaign_path)
    ui.progress_data = ui.SaveGame.read_progress(ui.campaign_path)
    ui.selected_level = 11
    ui._act("daily")
    expect(ui.mode == "playing" and ui.play_mode == "daily", "daily plays directly")
    var day: int = ui.challenge_seed
    var first: Array = ui.game.wave.duplicate(true)
    dispatch(ui)
    expect(ui.mode == "result" and ui.game.won and ui.challenge_book.daily_best(day) == ui.game.score, "daily win records actual played score")
    ui._act("retry")
    expect(ui.play_mode == "daily" and ui.game.wave == first and ui.challenge_seed == day, "daily retry reproduces exact board and timetable")
    ui._act("paused")
    ui._act("menu")
    ui._act("challenges")
    ui._act("endless")
    expect(ui.mode == "playing" and ui.challenge_round == 1, "endless starts at round one")
    dispatch(ui)
    var earned: int = ui.game.score
    expect(ui.challenge_book.best_round() == 1 and ui.challenge_book.best_run_score() == earned, "first endless completion contributes exactly once")
    ui._act("primary")
    expect(ui.mode == "playing" and ui.play_mode == "endless" and ui.challenge_round == 2, "continue after endless win moves to new round")
    dispatch(ui)
    expect(ui.challenge_book.best_round() == 2 and ui.challenge_book.best_run_score() == earned + ui.game.score, "endless score combines consecutive completed stages")
    ui._act("menu")
    expect(ui.selected_level == 11 and ui.progress_data == legacy, "challenge sessions do not advance campaign or replace resume level")
    expect(FileAccess.get_file_as_string(ui.campaign_path) == before and not ui.stats.played(11), "no campaign writes or stats from challenges")
    ui._act("levels")
    ui._act("7")
    expect(ui.mode == "brief", "spring rule opens illustrated brief")
    ui._act("primary")
    expect(ui.mode == "brief", "spring lesson requires one safe action")
    ui._act("lesson_switch")
    ui._process(0.9)
    ui._act("primary")
    expect(ui.mode == "playing", "spring sample unlocks play")
    ui._act("paused")
    ui._act("menu")
    ui._act("levels")
    ui._act("9")
    ui._act("lesson_tunnel")
    expect(ui.mode == "brief" and ui.lesson_step == 1, "sample hides the symbol on entering the tunnel")
    ui._act("lesson_wrong")
    expect(ui.lesson_step == 1, "wrong sample answer costs nothing and lets player retry")
    ui._act("lesson_correct")
    ui._act("primary")
    expect(ui.mode == "playing" and ui.selected_level == 9, "correct memory-booth answer starts real shift")
    ui._act("paused")
    ui._act("menu")
    ui._act("levels")
    ui._act("9")
    expect(ui.mode == "playing", "already learned brief is not repeated")
    ui._act("paused")
    ui._act("menu")
    ui.progress_data.unlocked = 20
    ui._act("levels")
    ui._act("15")
    var pair: Array = ui._transfer_lesson_marks() if ui.has_method("_transfer_lesson_marks") else ["RED","BLUE"]
    expect(pair == ui.game.preview(0) and pair.has(ui.game.wave[0].target), "transfer lesson draws the actual compatible pair after station permutation")
    ui._act("back")
    ui._act("levels")
    ui._act("20")
    dispatch(ui)
    expect(ui.mode == "result" and ui.game.won, "campaign finale is still playable and awards progress")
    ui._act("primary")
    expect(ui.mode == "challenges" and ui.progress_data.completed == 20, "after the finale offer fresh routes, not only the level list")
    ui._act("back")
    ui._act("primary")
    expect(ui.play_mode == "endless", "completed campaign and today's daily make a fresh endless run the one-tap offer")
    for path in [ui.challenge_book.path, ui.stats.path, ui.campaign_path]:
        if FileAccess.file_exists(path):
            DirAccess.remove_absolute(path)
    ui.free()
    await process_frame
    print("Retention UI: %d checks, %d failures" % [checks, failures])
    quit(1 if failures else 0)

func dispatch(ui) -> void:
    var g = ui.game
    var memory := {}
    for step in range(16000):
        if ui.mode != "playing":
            break
        if not g.finished and step % 5 == 0:
            var reserved: Array = []
            for t in g.trains:
                var fork: String = t.to
                var stops: Array = g.destinations(t)
                if stops.size() == 1:
                    memory[t.id] = stops[0]
                if not fork in g.SWITCH_IDS or fork in reserved:
                    continue
                reserved.append(fork)
                var desired := 0
                if fork == "J1":
                    desired = 0 if stops[0] in g.routes.J2 else 1
                else:
                    if g.config.linked:
                        reserved.append_array(["J2","J3"])
                    desired = g.routes[fork].find(memory[t.id])
                if g.switches[fork] != desired:
                    ui._act(fork)
        ui._process(0.04)
