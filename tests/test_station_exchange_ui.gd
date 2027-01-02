extends SceneTree
const Main = preload("res://scenes/main.tscn")
const Game = preload("res://scripts/rail_game.gd")
const Stats = preload("res://scripts/play_stats.gd")
const Progress = preload("res://scripts/challenge_progress.gd")
var checks := 0
var failures := 0
func _initialize():
    run.call_deferred()
func expect(ok: bool, message: String):
    checks += 1
    if not ok:
        failures += 1
        if failures < 20: push_error(message)
func run():
    var ui = Main.instantiate()
    root.add_child(ui)
    ui.set_process(false)
    ui.audio.enabled = false
    var prefix := "user://exchange_ui_%d" % Time.get_ticks_usec()
    ui.stats = Stats.new(prefix+"_stats.cfg")
    ui.challenge_book = Progress.new(prefix+"_challenge.cfg")
    ui.campaign_path = prefix+"_campaign.json"
    ui.progress_data={"completed":18,"unlocked":19,"best":{}}
    ui._start_level(19)
    expect(ui.mode=="brief" and ui.lesson_step==0,"fresh level 19 requires lesson")
    ui._act("primary")
    expect(ui.mode=="brief" and ui.game.elapsed==0,"primary before lesson blocked")
    ui._act("practice_swap")
    expect(ui.lesson_step==1,"visual practice card begins lesson")
    ui._act("lesson_swap_right")
    expect(ui.lesson_step==1,"guess before animation blocked")
    ui._process(1.1)
    expect(ui.lesson_step==2,"animation leads to quiz")
    ui._act("lesson_swap_left")
    expect(ui.lesson_wrong and ui.lesson_step==2 and ui.game.elapsed==0 and ui.game.mistakes==0,"wrong answer no progress or penalty")
    ui._act("lesson_swap_again")
    expect(ui.lesson_step==0,"replay lesson")
    ui._back()
    expect(ui.mode=="menu" and not ui.stats.played(19),"back before completion does not mark learned")
    ui._start_level(19)
    expect(ui.mode=="brief" and ui.lesson_step==0,"lesson still required after back")
    ui._act("lesson_swap")
    ui._process(1.1)
    ui._act("lesson_swap_right")
    expect(ui.lesson_step==3 and ui.mode=="brief","correct answer enables voluntary depart")
    ui._act("primary")
    expect(ui.mode=="playing" and ui.stats.played(19),"game starts after lesson")
    var game = ui.game
    var memory := {}
    var timeline := []
    game.exchange_changed.connect(func(phase): timeline.append(phase))
    var paused := false
    var animation := false
    var old_pair := {}
    for tick in range(15000):
        dispatch(game,memory)
        ui._process(0.02)
        if game.exchange_phase=="warning" and not paused:
            paused=true
            var words: Array[String] = ui._exchange_banner_text()
            expect(words.size()==2 and words[0].contains("Скоро обмен") and words[1].contains("До паузы"),"visible warning text names exchange and cutoff")
            expect(ui.board.exchange_highlight_ids().size()==4,"both campaign pairs visibly highlighted")
            var snapshot: Array = state(game)
            var eta:float=game.exchange_seconds_left()
            ui._back()
            ui._process(5.0)
            expect(ui.mode=="paused" and snapshot==state(game) and eta==game.exchange_seconds_left(),"pause freezes warning and game")
            ui._back()
            old_pair.clear()
            for pair in game.exchange_pairs():
                for id in pair: old_pair[id]=ui.board.positions[id]
            ui._act("hold")
            expect(game.hold_timer>0.0,"hold remains available in warning")
            ui._process(0.15)
            expect(eta==game.exchange_seconds_left(),"hold freezes warning ETA")
        if game.exchange_phase=="animation" and not animation:
            animation=true
            expect(ui._exchange_banner_text()[0].contains("меняются местами"),"exchange animation banner")
            ui._sync_board_buttons()
            expect(not ui.buttons.has("J1") and not ui.buttons.has("hold"),"animation disables touch controls")
            expect(game.trains.is_empty() and game.preview_count()==0 and game.warning_entry()=="","drained board and absent hidden previews")
            for id in old_pair:
                expect(ui.board.exchange_ghost_position(id).distance_to(old_pair[id])<1.0,"ghost originates at prior station "+str(id))
                expect(ui.board.exchange_from.has(id),"every exchanged station has ghost record")
            var snapshot: Array = state(game)
            var eta:float=game.exchange_seconds_left()
            ui._act("J1")
            ui._act("hold")
            expect(snapshot==state(game),"animation blocks switch and hold")
            ui._back()
            ui._process(5.0)
            expect(snapshot==state(game) and eta==game.exchange_seconds_left(),"pause freezes exchange animation")
            ui._back()
            for i in range(4): ui._process(0.15)
            for pair in game.exchange_pairs():
                var a: Vector2=ui.board.exchange_ghost_position(pair[0])
                var b: Vector2=ui.board.exchange_ghost_position(pair[1])
                expect(a.distance_to(b)>46,"pair motion separates station tokens")
        if game.finished: break
    expect(animation and paused and timeline==["warning","draining","animation","idle"],"warning→drain→animation→idle once")
    expect(game.won and game.mistakes==0 and game.exchange_count==1,"actual main interaction completed level19 after exchange")
    for path in [ui.stats.path,ui.challenge_book.path,ui.campaign_path]:
        if FileAccess.file_exists(path):
            DirAccess.remove_absolute(path)
    ui.queue_free()
    print("INDEPENDENT UI QA ",checks," checks, ",failures," failures")
    quit(1 if failures else 0)
func state(game):
    return [game.elapsed,game.score,game.lives,game.holds,game.spawned_count(),game.switches.duplicate(),game.hold_timer]
func dispatch(game,memory: Dictionary):
    var reserved := []
    for train in game.trains:
        var stops: Array = game.destinations(train)
        if stops.size()==1: memory[train.id]=stops[0]
        var fork: String=train.to
        if fork not in game.active_switch_ids() or fork in reserved: continue
        reserved.append(fork)
        var desired := -1
        if fork=="J1" and not stops.is_empty():
            desired=game.routes[fork].find(game.child_for_target(fork,stops[0]))
        elif fork!="J1" and memory.has(train.id):
            if game.config.linked: reserved.append_array(["J2","J3"])
            desired=game.routes[fork].find(game.child_for_target(fork,memory[train.id]))
        if desired>=0 and game.switches[fork]!=desired: game.toggle_switch(fork)
    var mail:int=game.pending_mail()
    if mail>=0: game.stamp_mail(mail)
