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
    var ui=Main.instantiate()
    root.add_child(ui)
    ui.set_process(false)
    ui.audio.enabled=false
    var prefix := "user://exchange_motion_%d" % Time.get_ticks_usec()
    ui.stats=Stats.new(prefix+"_stats.cfg")
    ui.challenge_book=Progress.new(prefix+"_challenge.cfg")
    ui.progress_data={"completed":19,"unlocked":20,"best":{}}
    var min_inter:=INF
    var min_station:=INF
    var bad_sample:=[]
    for seed_value in [0,1,2,3,4,99]:
        ui._start_challenge("endless",seed_value)
        var game=ui.game
        var memory:={}
        for tick in range(120000):
            dispatch(game,memory)
            ui._process(0.06)
            if game.finished or game.delivered>=225: break
            if game.exchange_phase=="animation":
                var pairs: Array=game.exchange_pairs()
                for pair in pairs:
                    var a: Vector2=ui.board.exchange_ghost_position(pair[0])
                    var b: Vector2=ui.board.exchange_ghost_position(pair[1])
                    min_inter=minf(min_inter,a.distance_to(b))
                    for id in game.active_station_ids():
                        if id not in pair:
                            var p: Vector2=ui.board.positions[id]
                            var d:=minf(a.distance_to(p),b.distance_to(p))
                            if d<min_station:
                                min_station=d
                                bad_sample=[seed_value,game.exchange_count,pair,id,game.exchange_seconds_left()]
        expect(game.delivered==225,"actual UI endless gameplay complete")
    expect(min_inter>=47.5,"opposite-moving tokens cannot obscure each other")
    expect(min_station>=68.5,"moving token remains clear of every unchanged station")
    for path in [ui.stats.path,ui.challenge_book.path]:
        if FileAccess.file_exists(path): DirAccess.remove_absolute(path)
    print("GHOST GEOMETRY ",min_inter," minimum pair separation; stationary separation ",min_station," sample ",bad_sample)
    ui.queue_free()
    print("INDEPENDENT GEOMETRY QA ",checks," checks, ",failures," failures")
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
