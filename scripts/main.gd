extends "res://scripts/city.gd"
const RailGame = preload("res://scripts/rail_game.gd")
const LevelData = preload("res://scripts/levels.gd")
const SaveGame = preload("res://scripts/save_game.gd")
const Atlas = preload("res://scripts/atlas.gd")
const Board = preload("res://scripts/board.gd")
const Effects = preload("res://scripts/effects.gd")
const Ads = preload("res://scripts/ads.gd")
const AdPolicy = preload("res://scripts/ad_policy.gd")
const Depot = preload("res://scripts/depot.gd")
const PlayStats = preload("res://scripts/play_stats.gd")
const ChallengeProgress = preload("res://scripts/challenge_progress.gd")
const REFERENCE := Vector2(720, 1280)

var campaign_path := SaveGame.SAVE_PATH
var progress_data := SaveGame.read_progress(campaign_path)
# Screen (mode) and activity (play_mode) are distinct. A daily never becomes
# campaign shift N just because its timetable borrows that shift's rules.
var play_mode := "campaign"
var challenge_book := ChallengeProgress.new()
var challenge_seed := 0
var previous_delivered := 0
var checkpoint_delivered := 0
var checkpoint_seconds := 0.0
var week_before := 0
var lobby_day := -1
var lesson_step := 0
var lesson_time := 0.0
var lesson_wrong := false
var depot_page := 0
var level_page := 0
const DISTRICT_COLORS := [RED,BLUE,GREEN,YELLOW,PURPLE,ORANGE,TEAL,PINK]
var selected_level: int = progress_data.unlocked
var game := RailGame.new(selected_level)
var board := Board.new(game)
var atlas := Atlas.new()
var audio := Effects.new()
var depot := Depot.new()
var ads := Ads.new()
var ad_policy := AdPolicy.new()
var ad_active_ms := 0.0
var attempt_id := 0
var last_wrong_station := ""
var pending_action := ""
var ad_notice := ""
var screen_age := 0.0
var life_glow := 0.0
var stats := PlayStats.new()
var active_seconds := 0.0
var mode := "menu"
var origin := Vector2.ZERO
var spread := 0.0
var headroom := 0.0
var buttons := {}
var hover := ""
var help_from := "menu"
var clock := 0.0
var tutorial_done := false
var result_delay := 0.0
var previous_best := 0
var prior_stars := 0

func _ready() -> void:
    add_child(atlas)
    add_child(board)
    add_child(audio)
    add_child(ads)
    ads.changed.connect(queue_redraw)
    ads.closed.connect(_ad_closed)
    ads.interstitial_shown.connect(_confirm_interstitial)
    depot.changed.connect(_depot_changed)
    depot.connect_android()
    _depot_changed()
    game.arrival.connect(_arrival)
    resized.connect(_layout)
    _layout()
    _show_screen("menu")

func _layout() -> void:
    origin = ((size - REFERENCE) * 0.5).round()
    spread = clampf(origin.x, 0, 563)
    headroom = clampf(origin.y * 0.6, 0, 115)
    board.layout(spread)
    board.position = origin
    atlas.position = origin
    atlas.queue_redraw()
    queue_redraw()

func _show_screen(screen: String) -> void:
    if screen in ["paused", "result"]:
        _save_endless_record()
    if screen == "levels":
        level_page = floori((selected_level-1) / 20.0)
    mode = screen
    screen_age = 0.0
    buttons.clear()
    hover = ""
    mouse_default_cursor_shape = CURSOR_ARROW
    board.visible = mode == "playing"
    atlas.visible = mode in ["menu", "playing"]
    atlas.board = mode == "playing"
    atlas.district = LevelData.DISTRICTS.find(game.config.district)
    atlas.queue_redraw()
    queue_redraw()

func _start_level(number: int, retry := false) -> void:
    play_mode = "campaign"
    lesson_step = 0
    lesson_time = 0.0
    lesson_wrong = false
    selected_level = clampi(number, 1, progress_data.unlocked)
    game.reset(selected_level)
    board.reset()
    prior_stars = _stars()
    previous_best = int(_best(selected_level).get("score", 0))
    tutorial_done = selected_level > 2 or progress_data.completed >= selected_level
    result_delay = 0.0
    life_glow = 0.0
    ad_notice = ""
    if not retry and selected_level > 1 and (selected_level % 2 == 1 or game.config.signals) and not stats.played(selected_level):
        _show_screen("brief")
    else:
        _depart()

func _start_challenge(kind: String, seed_value: int) -> void:
    if kind not in ["daily", "endless"]:
        return
    play_mode = kind
    challenge_seed = seed_value
    if kind == "endless":
        game.reset_endless(challenge_seed, int(progress_data.completed))
        previous_delivered = challenge_book.best_delivered()
        checkpoint_delivered = 0
        checkpoint_seconds = 0.0
    else:
        game.reset_challenge(LevelData.build_challenge(kind, challenge_seed))
    board.reset()
    previous_best = challenge_book.daily_best(challenge_seed) if kind == "daily" else challenge_book.best_run_score()
    week_before = challenge_book.badges()
    tutorial_done = true
    result_delay = 0.0
    life_glow = 0.0
    ad_notice = ""
    _depart()

func _save_endless_record() -> void:
    if play_mode == "endless":
        challenge_book.record_endless(game.delivered, game.score)
        checkpoint_delivered = game.delivered
        checkpoint_seconds = game.elapsed

func _campaign_stat(event: String, seconds := 0.0) -> void:
    if play_mode == "campaign":
        stats.record(selected_level,event,seconds)

func _depart() -> void:
    attempt_id += 1
    last_wrong_station = ""
    board.skin = depot.current(_stars())
    active_seconds = 0
    _campaign_stat("starts")
    _show_screen("playing")

func _arrival(station: String, points: int) -> void:
    if points == 0:
        last_wrong_station = station
    audio.cue("bell" if points else "buzz")

func _process(delta: float) -> void:
    clock += delta
    screen_age += delta
    if mode == "brief" and selected_level == 7 and lesson_step == 1:
        lesson_time += delta
        if lesson_time >= 0.8:
            lesson_step = 2
        queue_redraw()
    if mode == "levels" or (mode == "brief" and game.config.signals):
        queue_redraw()
    if mode == "result" and screen_age < 2.5:
        queue_redraw()
    if depot.busy:
        depot.poll_timeout()
    if mode == "challenges" and int(screen_age) != int(screen_age-delta) and ChallengeProgress.today() != lobby_day:
        queue_redraw() # A lobby left open at midnight never earns a mark.
    if mode == "menu":
        atlas.time = screen_age
        atlas.queue_redraw()
        if screen_age < 0.8:
            queue_redraw()
    elif mode == "playing":
        if game.finished:
            result_delay -= delta
            if result_delay <= 0:
                _show_screen("result")
                return
        elif board.guide.is_empty():
            life_glow = maxf(0.0, life_glow-delta)
            active_seconds += minf(delta,0.15)
            ad_active_ms += minf(delta,0.15) * 1000.0
            game.advance(delta)
            if play_mode == "endless" and (game.finished or game.delivered >= checkpoint_delivered + 3 or game.elapsed >= checkpoint_seconds + 10.0):
                _save_endless_record() # Checkpoint at most every few arrivals, never per frame.
            _guide_first_switch()
            if game.finished:
                result_delay = 0.65
                if game.won:
                    if play_mode == "daily":
                        challenge_book.record_daily(challenge_seed, game.score)
                    else:
                        _campaign_stat("wins",active_seconds)
                        progress_data = SaveGame.record_result(progress_data, selected_level, game.score, game.stars(),campaign_path)
                elif game.mistakes < game.lives:
                    audio.cue("buzz")
        board.update_board(delta)
        if game.elapsed-atlas.time > 0.06 or atlas.time > game.elapsed:
            atlas.time = game.elapsed
            atlas.queue_redraw()
        queue_redraw()

func _guide_first_switch() -> void:
    if tutorial_done:
        return
    for train in game.trains:
        var id := "J1" if selected_level == 1 else "J2"
        if train.id == selected_level and train.to == id and train.progress > 0.32:
            tutorial_done = true
            if game.switches[id] == 0:
                board.guide = id

func _notification(what: int) -> void:
    if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_CLOSE_REQUEST]:
        _save_endless_record()
    if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED] and mode == "playing" and not game.finished:
        _show_screen("paused")
    if what == NOTIFICATION_WM_GO_BACK_REQUEST:
        if mode == "menu":
            get_tree().quit()
        else:
            _back()

func _back() -> void:
    if pending_action != "":
        return
    match mode:
        "playing":
            if not game.finished:
                _show_screen("paused")
        "paused":
            _show_screen("playing")
        "help":
            _show_screen(help_from)
        "result":
            _act("menu")
        "fleet":
            _show_screen("depot")
        "challenges":
            play_mode = "campaign"
            _show_screen("menu")
        _:
            _show_screen("menu")

func _input(event: InputEvent) -> void:
    if event is InputEventKey and event.pressed and not event.echo:
        if event.keycode == KEY_ESCAPE:
            _back()
        elif mode == "brief" and selected_level in [7,9] and lesson_step < 2:
            if event.keycode in [KEY_ENTER, KEY_SPACE] and lesson_step == 0:
                _act("lesson_switch" if selected_level == 7 else "lesson_tunnel")
            elif selected_level == 9 and lesson_step == 1 and event.keycode in [KEY_1,KEY_2]:
                var correct: bool = _tunnel_choices()[event.keycode - KEY_1] == str(game.wave[0].target)
                _act("lesson_correct" if correct else "lesson_wrong")
        elif event.keycode == KEY_ENTER and mode in ["menu", "paused", "result", "brief"]:
            _act("primary")
        elif mode == "levels" and event.keycode in [KEY_LEFT,KEY_RIGHT]:
            _act("page_first" if event.keycode == KEY_LEFT else "page_second")
        elif mode == "playing":
            if event.keycode >= KEY_1 and event.keycode <= KEY_7:
                var index := int(event.keycode - KEY_1)
                if index < game.switch_ids().size():
                    _act(game.switch_ids()[index])
            elif event.keycode == KEY_S:
                _act("signal")
            elif event.keycode == KEY_F:
                _act("stamp_" + str(game.pending_mail()))
            elif event.keycode == KEY_SPACE:
                _act("hold")

func _gui_input(event: InputEvent) -> void:
    if not (event is InputEventMouseButton or event is InputEventMouseMotion):
        return
    if mode == "playing":
        _sync_board_buttons()
    var p: Vector2 = event.position - origin
    var hit := ""
    for key in buttons:
        if buttons[key].has_point(p):
            hit = key
            break
    if event is InputEventMouseMotion:
        if hover != hit:
            hover = hit
            mouse_default_cursor_shape = CURSOR_ARROW if hit == "" else CURSOR_POINTING_HAND
            queue_redraw()
    elif event.button_index == MOUSE_BUTTON_LEFT and event.pressed and hit != "":
        _act(hit)
        accept_event()

func _depot_changed() -> void:
    # Wait for the first receipt check. A returning buyer should never see an
    # interstitial while RuStore is resolving ownership or is offline.
    ads.allow_ads((depot.provider == null or depot.verified) and not depot.owns(Depot.REMOVE_ADS))
    queue_redraw()

func _free_learning_chance() -> bool:
    return play_mode == "campaign" and selected_level == 1 and progress_data.completed == 0 and game.can_revive()

func _can_continue() -> bool:
    return game.can_revive() and (_free_learning_chance() or depot.owns(Depot.REMOVE_ADS) or ads.available(Ads.VIDEO))

func _mistake_explanation() -> String:
    var names := {"RED":"круг", "BLUE":"квадрат", "GREEN":"ромб", "YELLOW":"треугольник"}
    if game.fatal_id < 0 or game.fatal_id >= game.wave.size() or not names.has(last_wrong_station):
        return "Ещё один шанс в этой смене"
    var target: String = game.wave[game.fatal_id].target
    return "%s вместо %s. Проверь стрелки!" % [names[last_wrong_station].capitalize(), names.get(target,"нужной станции")]

func _confirm_interstitial() -> void:
    if pending_action == "primary":
        ad_policy.confirm_shown(attempt_id, int(ad_active_ms))

func _continue_shift() -> void:
    if not game.revive():
        return
    _campaign_stat("revivals")
    board.effects.clear()
    life_glow = RailGame.HOLD_TIME
    ad_notice = ""
    _show_screen("playing")
    audio.cue("bell")

func _ad_closed(rewarded: bool) -> void:
    var action := pending_action
    pending_action = ""
    if action == "" or mode != "result":
        return
    if action == "revive":
        if rewarded:
            _campaign_stat("video_rewards")
            _continue_shift()
        else:
            ad_notice = "Просмотр не подтверждён. Жизнь не добавлена."
            queue_redraw()
    else:
        _execute(action)

func _act(action: String) -> void:
    if action.begins_with("practice_"):
        action = "lesson_" + action.trim_prefix("practice_")
    if pending_action != "":
        return
    if mode == "result":
        if action == "revive":
            if _free_learning_chance():
                _campaign_stat("training_recoveries")
                _continue_shift()
            elif depot.owns(Depot.REMOVE_ADS):
                _continue_shift()
            elif _can_continue():
                _campaign_stat("video_requests")
                pending_action = action
                if not ads.present(Ads.VIDEO):
                    _ad_closed(false)
                queue_redraw()
            return
        if not action in ["primary","retry","levels","menu"]:
            return
        if not game.won:
            _campaign_stat("losses",active_seconds)
        var advance: bool = action == "primary" and game.won and selected_level < LevelData.MAX_LEVELS
        if ad_policy.on_result(attempt_id, play_mode == "campaign", selected_level, game.won, previous_best == 0, advance, int(ad_active_ms), depot.owns(Depot.REMOVE_ADS)):
            pending_action = action
            if ads.present(Ads.BREAK):
                queue_redraw()
                return
            pending_action = ""
    _execute(action)

func _execute(action: String) -> void:
    if mode == "playing" and game.finished:
        return
    if action in game.switch_ids():
        if mode != "playing" or action not in game.active_switch_ids() or (board.guide != "" and board.guide != action):
            return
        game.toggle_switch(action)
        board.guide = ""
        audio.cue("switch")
        return
    if action == "signal":
        if mode == "playing" and game.toggle_signal():
            audio.cue("switch")
            queue_redraw()
        return
    if action.begins_with("stamp_"):
        if mode == "playing" and game.stamp_mail(action.trim_prefix("stamp_").to_int()):
            audio.cue("bell")
        return
    if action == "sound":
        audio.toggle()
        queue_redraw()
        return
    if action == "hold":
        if mode == "playing" and board.guide == "" and game.use_hold():
            audio.cue("click")
        return
    audio.cue("click")
    match action:
        "page_first", "page_second":
            if mode == "levels":
                level_page = 0 if action == "page_first" else 1
                screen_age = 0
                buttons.clear()
                hover = ""
                queue_redraw()
        "depot":
            _show_screen("depot")
        "fleet":
            depot_page = 1 if _stars() >= 24 else 0
            _show_screen("fleet")
        "fleet_prev", "fleet_next":
            if mode == "fleet":
                depot_page = 0 if action == "fleet_prev" else 1
                queue_redraw()
        "classic", "amber", "jade", "cobalt", "sunset", "comet", "polar":
            if mode in ["depot", "fleet"]:
                depot.select(action,_stars())
        "challenges":
            play_mode = "campaign"
            _show_screen("challenges")
        "endless", "daily":
            if mode == "challenges":
                _start_challenge(action, ChallengeProgress.today() if action == "daily" else randi())
        "lesson_switch", "lesson_tunnel":
            if mode == "brief" and lesson_step == 0 and ((selected_level == 7 and action == "lesson_switch") or (selected_level == 9 and action == "lesson_tunnel")):
                lesson_step = 1
                queue_redraw()
        "lesson_correct", "lesson_wrong":
            if mode == "brief" and selected_level == 9 and lesson_step == 1:
                lesson_wrong = action == "lesson_wrong"
                if not lesson_wrong:
                    lesson_step = 2
                queue_redraw()
        "restore":
            depot.restore()
        "buy":
            if mode == "depot":
                depot.buy()
        "remove_ads":
            if mode == "depot":
                depot.buy(Depot.REMOVE_ADS)
        "primary":
            if mode == "brief":
                if selected_level not in [7,9] or lesson_step == 2:
                    _depart()
            elif mode == "paused":
                _show_screen("playing")
            elif mode == "result" and game.won:
                if play_mode == "daily":
                    _show_screen("challenges")
                elif selected_level == LevelData.MAX_LEVELS:
                    _show_screen("challenges")
                else:
                    _campaign_stat("continues")
                    _start_level(selected_level + 1)
            elif mode == "result":
                _retry()
            elif mode == "menu" and int(progress_data.completed) >= LevelData.MAX_LEVELS:
                var day := ChallengeProgress.today()
                if challenge_book.daily_best(day) > 0:
                    _start_challenge("endless", randi())
                else:
                    _start_challenge("daily", day)
            else:
                _start_level(selected_level)
        "back", "back_help":
            _back()
        "menu", "levels", "paused":
            _save_endless_record()
            if mode == "result" and game.won and play_mode == "campaign":
                selected_level = progress_data.unlocked
            elif mode == "paused" and action == "menu":
                _campaign_stat("exits",active_seconds)
            if action in ["menu", "levels"]:
                play_mode = "campaign"
            _show_screen(action)
        "retry":
            _retry()
        "help":
            help_from = mode
            _show_screen("help")
        _:
            if action.is_valid_int():
                _start_level(action.to_int())

func _retry() -> void:
    if play_mode == "daily":
        _start_challenge("daily",challenge_seed)
        return
    if play_mode == "endless":
        _save_endless_record()
        _start_challenge("endless", challenge_seed)
        return
    var action := "restarts" if mode == "paused" else ("replays" if game.won else "retries")
    _campaign_stat(action,active_seconds if mode == "paused" else 0.0)
    _start_level(selected_level,true)

func _stars() -> int:
    var total := 0
    for n in range(1,LevelData.MAX_LEVELS+1):
        total += int(_best(n).get("stars",0))
    return total

func _best(n: int) -> Dictionary:
    return progress_data.best.get(str(n), {})

func _draw() -> void:
    buttons.clear()
    draw_set_transform(origin)
    match mode:
        "menu":
            _menu()
        "levels":
            _levels()
        "brief":
            _brief()
        "depot":
            _depot()
        "fleet":
            _fleet()
        "challenges":
            _challenges()
        "playing":
            _hud()
        "help":
            _help()
        "paused", "result":
            _summary()

func _round_button(key: String, p: Vector2, symbol: String) -> void:
    buttons[key] = Rect2(p - Vector2(44,44), Vector2(88,88))
    disk(p, 36, FAINT if hover == key else PAPER)
    ring(p, 36, INK, 3)
    icon(symbol, p)

func _button(key: String, y: float, title: String, symbol: String, primary: bool = false) -> void:
    var rect := Rect2(102,y-54,516,108)
    buttons[key] = rect
    var color := PAPER if primary else INK
    if primary and mode == "menu":
        box(Rect2(rect.position+Vector2(0,8),rect.size),Color("#ae312c"),54)
        box(rect,VERMILION.lightened(0.10) if hover == key else VERMILION,54)
    elif primary:
        box(rect, INK.lightened(0.12) if hover == key else INK, 54)
    elif hover == key:
        box(rect, Color(INK,0.06), 54)
    var width := face(800).get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,35).x
    icon(symbol, Vector2(334-width/2, y), color)
    label(title,Vector2(390,y-2),35,color,800,400)

func _utility() -> void:
    _round_button("sound",Vector2(548,79),"sound" if audio.enabled else "mute")
    _round_button("help",Vector2(645,79),"help")

func _brand() -> void:
    for i in range(3):
        draw_line(Vector2(38,69+10*i), Vector2(68+6*i,69+10*i), [RED,YELLOW,BLUE][i], 6, true)
    icon("train", Vector2(112,79))

func _menu() -> void:
    buttons.depot = Rect2(36,33,195,92)
    box(Rect2(36,43,186,72),FAINT if hover == "depot" else PAPER,36,INK,3)
    icon("train",Vector2(81,79))
    label("Депо",Vector2(154,78),31,INK,800)
    _utility()
    masthead()
    var slide := 28.0*pow(1.0-minf(1.0,screen_age*2.2),3)
    draw_set_transform(origin+Vector2(0,slide))
    if int(progress_data.completed) >= LevelData.MAX_LEVELS:
        var daily_done := challenge_book.daily_best(ChallengeProgress.today()) > 0
        label("Кампания пройдена   ·   %d / %d ★" % [_stars(),LevelData.MAX_LEVELS*3],Vector2(360,923),32,INK,700,638)
        _button("primary",1044,"Без конца" if daily_done else "Сыграть смену дня","play",true)
    else:
        var district := floori((selected_level-1) / 5.0)
        var tint: Color = DISTRICT_COLORS[district]
        var shift := "Смена %02d" % selected_level
        var title := LevelData.TITLES[selected_level-1]
        var w := minf(413,face(800).get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,34).x)
        var x := 360.0-(w+190)*0.5
        box(Rect2(x,887,166,60),tint.lerp(PAPER,0.82),30)
        label(shift,Vector2(x+83,916),29,tint.darkened(0.38),800)
        label(title,Vector2(x+190,915),34,INK,800,413,HORIZONTAL_ALIGNMENT_LEFT)
        _button("primary",1044,"Начать смену","play",true)
    _split_button("levels",Rect2(56,1120,287,100),"Все смены","grid")
    _split_button("challenges",Rect2(377,1120,287,100),"Дежурства","clock")
    for key in ["primary","levels","challenges"]:
        buttons[key].position.y += slide

func _split_button(key: String, rect: Rect2, title: String, symbol: String) -> void:
    buttons[key] = rect
    box(Rect2(rect.position+Vector2(0,5),rect.size),FAINT,48)
    box(rect,FAINT if hover == key else Color.WHITE,48,FAINT,3)
    var center := rect.get_center()
    icon(symbol,Vector2(rect.position.x+54,center.y))
    label(title,center+Vector2(22,0),30,INK,800,rect.size.x - 100)

func _reward_caption(stars: int) -> String:
    var key := Depot.next_livery(stars)
    if key == "":
        return "Вся звёздная коллекция открыта"
    return "До «%s»: ещё %d ★" % [Depot.FREE[key].title, int(Depot.FREE[key].stars) - stars]

func _challenges() -> void:
    _round_button("back",Vector2(76,80),"back")
    label("Дежурства",Vector2(355,80),50,INK,800)
    var day := ChallengeProgress.today()
    lobby_day = day
    label("Диспетчерский журнал",Vector2(64,203),30,MUTED,700,590,HORIZONTAL_ALIGNMENT_LEFT)
    _challenge_card("daily",286,BLUE,"clock","Смена дня",ChallengeProgress.date_label(day) + "   ·   новая смена в 00:00 UTC",
        "Твой рекорд: %d очк." % challenge_book.daily_best(day) if challenge_book.daily_best(day) else "Поставь первый рекорд сегодня")
    _challenge_card("endless",548,GREEN,"train","Без конца","Станции и стрелки открываются по ходу.",
        "Рекорды: %d поездов   ·   %d очк." % [challenge_book.best_delivered(),challenge_book.best_run_score()] if challenge_book.best_delivered() else "Сколько поездов успеешь доставить?")
    label(_endless_unlock_hint(),Vector2(360,809),25,MUTED,700,630)
    var stamps := mini(challenge_book.week_count(day),ChallengeProgress.WEEK_GOAL)
    label("Марка недели",Vector2(68,875),40,INK,800,590,HORIZONTAL_ALIGNMENT_LEFT)
    label("Сдай смену дня в любые три дня недели.",Vector2(68,942),28,INK,700,590,HORIZONTAL_ALIGNMENT_LEFT)
    for i in range(ChallengeProgress.WEEK_GOAL):
        var pos := Vector2(102+i*94,1045)
        disk(pos,31,GREEN.darkened(0.27) if i < stamps else FAINT)
        if i < stamps:
            shape("star",pos,16,PAPER)
        else:
            ring(pos,22,PAPER,2)
    label("В коллекции: %d" % challenge_book.badges(),Vector2(654,1045),27,MUTED,700,320,HORIZONTAL_ALIGNMENT_RIGHT)
    label("Пропуски не отнимают полученные марки.",Vector2(360,1167),25,MUTED,700,635)

func _endless_unlock_hint() -> String:
    var done := int(progress_data.completed)
    for gate in [[3,"Экспресс"],[5,"Грузовой состав"],[7,"Пружинная стрелка"],[11,"Запас времени"],[15,"Пересадка"],[17,"Почтовый рейс"]]:
        if done < int(gate[0]):
            return "«%s»: пройди смену %d" % [gate[1],gate[0]]
    return "Особые правила открыты — появятся по ходу игры."

func _challenge_card(key: String, y: int, accent: Color, glyph: String, title: String, subtitle: String, record: String) -> void:
    var rect := Rect2(52,y,616,217)
    buttons[key] = rect
    box(rect,FAINT if hover == key else PAPER,36,FAINT,4)
    disk(Vector2(111,y+64),32,accent.darkened(0.24))
    icon(glyph,Vector2(111,y+64),PAPER)
    label(title,Vector2(167,y+62),43,INK,800,388,HORIZONTAL_ALIGNMENT_LEFT)
    arrow(Vector2(609,y+63),Vector2.RIGHT,17,accent.darkened(0.25),5)
    label(subtitle,Vector2(88,y+130),27,MUTED,700,541,HORIZONTAL_ALIGNMENT_LEFT)
    label(record,Vector2(88,y+177),27,accent.darkened(0.34),800,541,HORIZONTAL_ALIGNMENT_LEFT)

func _levels() -> void:
    _round_button("back",Vector2(76,80),"back")
    label("Все смены",Vector2(151,78),49,INK,800,330,HORIZONTAL_ALIGNMENT_LEFT)
    var stars := _stars()
    shape("star",Vector2(510,80),24,YELLOW)
    label("%d / %d" % [stars,LevelData.MAX_LEVELS*3],Vector2(612,78),29)
    box(Rect2(41,159,638,88),FAINT.lerp(PAPER,0.35),44)
    for i in range(2):
        var rect := Rect2(45+315*i,163,315,80)
        var key := "page_first" if i == 0 else "page_second"
        buttons[key] = rect
        if i == level_page or key == hover:
            box(rect,INK if i == level_page else FAINT,40)
        label("Смены 1–20" if i == 0 else "Смены 21–40",rect.get_center(),29,PAPER if i == level_page else INK,800)
    for row in range(4):
        var district := row+level_page*4
        var y := 303 + row * 218
        var tint: Color = DISTRICT_COLORS[district]
        disk(Vector2(60,y),11,tint)
        label(LevelData.DISTRICTS[district],Vector2(88,y),32,INK,800,300,HORIZONTAL_ALIGNMENT_LEFT)
        var total := 0
        for col in range(5):
            total += int(_best(1+district*5+col).get("stars",0))
        shape("star",Vector2(547,y),16,YELLOW if total else FAINT)
        label("%d / 15" % total,Vector2(667,y),25,MUTED,700,100,HORIZONTAL_ALIGNMENT_RIGHT)
        var end := clampf((screen_age-row*0.07)*2.8,0,1)
        draw_line(Vector2(98,y+87),Vector2(622,y+87),FAINT,10,true)
        draw_line(Vector2(98,y+87),Vector2(98+524*end,y+87),tint,10,true)
        for col in range(5):
            var n := 1 + district*5 + col
            var p := Vector2(98+col*131,y+87)
            var key := str(n)
            var unlocked: bool = n <= progress_data.unlocked
            var active := selected_level == n or hover == key
            if selected_level == n:
                ring(p,55+2*sin(clock*4),tint,5)
            disk(p,46,INK if active else PAPER)
            ring(p,46,INK if unlocked else FAINT,5)
            if unlocked:
                buttons[key] = Rect2(p - Vector2(59,56),Vector2(118,138))
                label("%02d" % n,p,33,PAPER if active else INK,800)
                for i in range(3):
                    shape("star",p+Vector2((i-1)*29,72),12,YELLOW if i < int(_best(n).get("stars",0)) else FAINT)
            else:
                icon("lock",p,MUTED)
    var n := hover.to_int() if hover.is_valid_int() else selected_level
    if floori((n-1) / 20.0) != level_page:
        n = 1 + level_page*20
    var best := int(_best(n).get("score",0))
    var caption := "%s   ·   Рекорд %d" % [LevelData.TITLES[n-1],best] if best else "Нажми на номер, чтобы начать смену"
    if n > progress_data.unlocked:
        caption = "Пройди смену %d, чтобы открыть следующий район" % (n-1)
    label(caption, Vector2(360,1195),26,MUTED,700,630)

func _swap_warning_text() -> String:
    if mode != "playing":
        return ""
    var remaining := game.swap_warning_remaining()
    if remaining < 0:
        return ""
    if remaining == 0:
        return "Обмен станций: ждём свободные пути"
    return "До обмена станций: %d %s" % [remaining,"рейс" if remaining == 1 else "рейса"]

func _swap_warning_rect() -> Rect2:
    return Rect2(42,1080 if spread >= 350 else 1036,636,34)

func _swap_warning_hint_pos() -> Vector2:
    return Vector2(360,1134 if spread >= 350 else (1090 if not _swap_warning_text().is_empty() else 1051))

func _hud() -> void:
    draw_set_transform(origin - Vector2(0,headroom))
    _round_button("paused",Vector2(638+spread,80),"pause")
    buttons.paused.position.y -= headroom
    var header := "Смена %02d   /   %s" % [selected_level,game.config.district]
    if play_mode == "daily":
        header = "Дежурство %s   /   %s" % [ChallengeProgress.date_label(challenge_seed),game.config.district]
    elif play_mode == "endless":
        var pace := game.difficulty_stage()
        header = "Темп: %s   ·   %s" % ["спокойный" if pace <= 2 else ("нарастающий" if pace <= 5 else "пиковый"),_duration()]
    label(header,Vector2(44-spread,48),24,MUTED,700,510,HORIZONTAL_ALIGNMENT_LEFT)
    label("Без конца" if play_mode == "endless" else game.config.title,Vector2(42-spread,98),46,INK,800,522,HORIZONTAL_ALIGNMENT_LEFT)
    icon("train", Vector2(65-spread,178))
    label(str(game.delivered) if play_mode == "endless" else "%d / %d" % [game.delivered,game.wave.size()],Vector2(111-spread,177),30,INK,800,144,HORIZONTAL_ALIGNMENT_LEFT)
    label("%d очк." % game.score,Vector2(360,177),30,INK,800,238 if play_mode == "endless" else 0)
    for i in range(game.lives):
        var p := Vector2(652+spread-43*i,178)
        if i < game.lives - game.mistakes:
            var beat := 1.0
            if life_glow > 0:
                beat += 0.26*pow(sin(life_glow*6),2)
                ring(p,23+5*cos(life_glow*6),Color(RED,0.44),3)
            heart(p,16*beat,RED)
        else:
            heart(p,15,FAINT)
    if play_mode == "endless":
        draw_line(Vector2(44-spread,221),Vector2(676+spread,221),FAINT,2)
        label("Личный рекорд: %d очк." % maxi(game.score,challenge_book.best_run_score()),Vector2(360,244),25,MUTED,700,630)
    else:
        var step := (632.0 + spread * 2) / game.wave.size()
        for i in range(game.wave.size()):
            box(Rect2(44-spread+i*step,222,step-4,10), GREEN if i < game.processed else (BLUE if i < game.next_spawn else FAINT), 4)
    _sync_board_buttons()
    var mail := game.pending_mail()
    var hint: String = game.config.intro
    if game.finished and not game.won:
        hint = game.failure_reason
    elif board.guide != "":
        hint = "Нажми на стрелку %s, чтобы повернуть вправо" % board.guide.right(1)
    elif life_glow > 0:
        hint = "Ещё одна жизнь! Проверь стрелки."
    elif game.hold_timer > 0:
        hint = "Время остановлено. Переводи стрелки!"
    elif game.signal_entry() != "":
        hint = _signal_hint()
    elif game.notice_until > game.elapsed:
        hint = game.signal_notice
    elif game.swapped and game.next_spawn == LevelData.SWAP_AFTER:
        hint = "Пути изменились! Проверь станции."
    elif board.expansion_hint() != "":
        hint = board.expansion_hint()
    elif mail >= 0:
        hint = "Нажми на конверт за +150 очков!" if DisplayServer.is_touchscreen_available() else "Конверт или F  ·  +150 очков"
    elif game.charge_until > game.elapsed:
        hint = "За серию получено стоп-время!"
    elif game.config.direct and not game.config.signals and not game.is_endless() and game.processed == 0:
        hint = "Боковые пути идут сразу к стрелкам 2 и 3."
    elif play_mode == "campaign" and selected_level in [3,5] and game.processed == 0:
        hint = "Из входа с кольцом скоро выйдет поезд."
    elif play_mode == "campaign" and selected_level == 1 and game.next_spawn <= 1:
        hint = "Первый поезд едет к кругу. Путь уже открыт."
        if game.switches.J1 != 0 or game.switches.J2 != 0:
            hint = "К кругу ведут стрелки 1 и 2 влево."
    elif play_mode == "campaign" and selected_level == 1 and game.processed == 0:
        hint = "К квадрату поверни стрелку 1 вправо."
    elif play_mode == "campaign" and selected_level == 2 and game.processed < 3:
        hint = game.config.intro
    elif game.processed > 0:
        if game.combo == 0:
            hint = "Не та станция! Проверь маршрут."
        elif game.combo > 1:
            hint = "Серия без ошибок   × %d" % game.combo
        else:
            hint = "Верный маршрут!"
    draw_set_transform(origin + Vector2(0, headroom))
    var wide := spread >= 350
    var warning_text := _swap_warning_text()
    if not warning_text.is_empty():
        var warning_rect := _swap_warning_rect()
        var center := warning_rect.get_center()
        var tint := PURPLE.darkened(0.13)
        box(warning_rect,tint.lerp(PAPER,0.90),15,tint,2)
        arrow(Vector2(68,center.y-5),Vector2.RIGHT,10,tint,3)
        arrow(Vector2(68,center.y+5),Vector2.LEFT,10,tint,3)
        label(warning_text,Vector2(373,center.y),27,INK,800,575)
    var hint_pos := _swap_warning_hint_pos()
    var hint_color := INK
    if game.signal_entry() != "":
        hint_color = RED.darkened(0.23) if game.green and not game.oncoming.is_empty() else INK
    label(hint,hint_pos,29,hint_color,800,650)
    if wide and not DisplayServer.is_touchscreen_available():
        var keys := "1–%d  —  стрелки      Пробел  —  стоп-время" % game.switch_ids().size()
        if game.config.signals:
            keys = "1–3  Стрелки     S  Светофор     Пробел  Стоп-время"
        label(keys,Vector2(360,1195),24,MUTED)
    draw_set_transform(origin + Vector2(-spread,headroom))
    _queue()
    draw_set_transform(origin + Vector2(spread,headroom))
    var available := game.holds > 0 and board.guide == "" and game.hold_timer <= 0
    var frozen := game.hold_timer > 0
    var rect := Rect2(360,1110,320,109)
    if available:
        buttons.hold = Rect2(rect.position+Vector2(spread,headroom),rect.size)
    var color := PAPER if available or frozen else MUTED
    box(rect,BLUE if frozen else (INK if available else FAINT),54)
    icon("clock",Vector2(410,1164),color)
    if frozen:
        draw_arc(Vector2(410,1164),27,-PI/2,-PI/2 + TAU*game.hold_timer/RailGame.HOLD_TIME,64,PAPER,4,true)
    label("Стоп  %.1f с" % game.hold_timer if frozen else "Стоп-время  ×%d" % game.holds,Vector2(546,1163),28,color,800,212)

func _signal_hint() -> String:
    if not game.oncoming.is_empty():
        if game.green:
            return "Встречный! Включи красный до старта!"
        return "Держи красный  ·  Встречных на пути: %d" % game.oncoming.size()
    if game.green:
        return "Зелёный! Проверь стрелки."
    var action := "Нажми на светофор" if DisplayServer.is_touchscreen_available() else "Светофор или S"
    if game.config.bonus and game.signal_time_left() >= RailGame.SIGNAL_WINDOW-1.0:
        return "%s  ·  Зелёный за +100" % action
    return "%s  ·  Дай зелёный!" % action

func _sync_board_buttons() -> void:
    # Click geometry follows the eased camera every frame, including a tap
    # between game updates. Fixed junctions and locked paths have no hotspot.
    for key in buttons.keys():
        if str(key).begins_with("J") or str(key).begins_with("stamp_"):
            buttons.erase(key)
    buttons.erase("signal")
    var entry := game.signal_entry()
    if entry != "":
        buttons.signal = board.hit_rect(board.light_position(entry),58)
    for id in board.visible_switch_ids():
        if board.guide == "" or board.guide == id:
            buttons[id] = board.hit_rect(board.positions[id])
    var mail := game.pending_mail()
    if mail >= 0:
        buttons["stamp_" + str(mail)] = board.hit_rect(board.mail_position())

func _queue() -> void:
    var upcoming := game.next_target()
    if upcoming == "":
        label("Новые поезда скоро" if game.is_endless() else "Все в пути",Vector2(174,1164),28,MUTED,700,315)
        return
    var side: String = LevelData.ENTRY_NAMES[game.wave[game.next_spawn].entry]
    var eta := game.next_arrival_in()
    var caption := "%s   ·   %.1f с" % [side,eta]
    if game.signal_entry() != "" and eta <= 0:
        caption = "Путь занят" if not game.oncoming.is_empty() else "Старт за %.1f с" % game.signal_time_left()
    label(caption,Vector2(49,1130),26,INK if game.warning_entry() != "" else MUTED,700,278,HORIZONTAL_ALIGNMENT_LEFT)
    for i in range(mini(3, game.preview_count())):
        var train: Dictionary = game.wave[game.next_spawn+i]
        var p := Vector2(73+85*i,1196)
        destination_marks(game.preview(game.next_spawn+i),p,21 if i == 0 else 16)
        if train.kind == "express":
            stroke([p+Vector2(29,2),p+Vector2(36,-6),p+Vector2(43,2)],INK,4)
        elif train.kind == "cargo":
            box(Rect2(p+Vector2(29,-7),Vector2(12,14)), INK, 2)

func _help() -> void:
    _round_button("back",Vector2(76,80),"back")
    label("Как играть",Vector2(360,80),50,INK,800)
    for i in range(4):
        var key: String = game.STATIONS[i]
        var p := Vector2(138 + 148*i,231)
        draw_line(p,p+Vector2(0,90),TINT[key],14,true)
        shape(SYMBOL[key],p,32,Color.WHITE,INK,7)
        shape(SYMBOL[key],p,17,TINT[key])
        box(Rect2(p + Vector2(-24,74),Vector2(48,64)),TINT[key],10,INK,5)
        shape(SYMBOL[key],p + Vector2(0,107),12,Color.WHITE,INK,3)
    label("Сверяй фигуры",Vector2(360,414),40,INK,800)
    label("Веди поезд к станции с тем же знаком.",Vector2(360,476),28,INK,700,630)
    label("Кольцо и бегущие стрелки показывают,",Vector2(360,529),28,INK,700,630)
    label("откуда выйдет следующий поезд.",Vector2(360,570),28,INK,700,630)
    for i in range(3):
        var p := Vector2(89,694+i*154)
        if i == 0:
            ring(p,33,INK,6)
            arrow(p,Vector2(1,-1).normalized(),17,INK,6)
        elif i == 1:
            disk(p,35,INK)
            icon("clock",p,PAPER)
        else:
            heart(p,19,RED)
        var lines: Array = [
            ["Коснись стрелки, чтобы сменить", "путь до прибытия поезда."],
            ["Стоп-время даёт 2,4 секунды", "на перевод стрелок."],
            ["Ошибка стоит одной жизни.", "Столкновение завершает смену."]
        ][i]
        for j in range(2):
            label(lines[j],Vector2(156,p.y-22+44*j),28,INK,700,528,HORIZONTAL_ALIGNMENT_LEFT)
    _button("back_help",1160,"Понятно","back",true)

func _duration() -> String:
    var seconds := int(game.elapsed)
    return "%02d:%02d" % [floori(seconds / 60.0),seconds % 60]

func _summary() -> void:
    var paused := mode == "paused"
    if game.won:
        _confetti()
    _brand()
    if paused:
        _utility()
    var heading := "Смена %02d   ·   %s" % [selected_level,game.config.title]
    if play_mode == "daily":
        heading = "Смена дня   ·   %s" % ChallengeProgress.date_label(challenge_seed)
    elif play_mode == "endless":
        heading = "Без конца   ·   " + _duration()
    label(heading,Vector2(360,210),31,MUTED,700,628)
    var victory := "Все смены пройдены!" if selected_level == LevelData.MAX_LEVELS else "Смена пройдена!"
    if play_mode == "daily":
        victory = "Дежурство сдано!"
    var title := "Пауза" if paused else (victory if game.won else "Рейс сорван")
    if play_mode == "endless" and not paused:
        title = "Смена завершена"
    label(title,Vector2(360,307),72,INK,800,650)
    if game.won:
        for i in range(3):
            var p := Vector2(240+i*120,425)
            var t := clampf((screen_age-i*0.14)/0.42,0,1)
            shape("star",p,47,FAINT)
            if i < game.stars() and t > 0.0:
                var bounce := 1+2.7*pow(t-1,3)+1.7*pow(t-1,2)
                shape("star",p,47*bounce,YELLOW)
                if t < 1:
                    ring(p,38+42*t,Color(YELLOW,1-t),4)
                    for j in range(5):
                        glint(p+Vector2.UP.rotated(j*TAU/5)*(41+29*t),1+10*sin(t*PI),Color(YELLOW,1-t))
    elif not paused and _can_continue():
        var beat := 1.0+0.12*pow(sin(minf(screen_age,2.4)*PI/0.8),6)
        heart(Vector2(360,417),50*beat,RED)
        label("+1",Vector2(360,412),34,PAPER,800)
        label(_mistake_explanation() if _free_learning_chance() else "Ещё один шанс в этой смене",Vector2(360,504),26,INK,700,630)
    elif paused:
        var lines: PackedStringArray = game.config.lesson.split("\n")
        if play_mode == "endless":
            lines = PackedStringArray(["Веди поезда к своим станциям.", "Движение постепенно ускоряется."])
        for i in range(lines.size()):
            label(lines[i],Vector2(360,402+i*45),28,MUTED,700,640)
    else:
        label(game.failure_reason,Vector2(360,429),30,RED.darkened(0.15),700,635)
        if play_mode == "endless" and (game.delivered > previous_delivered or game.score > previous_best):
            label("Новый личный рекорд!",Vector2(360,504),28,GREEN.darkened(0.29),800,620)
    var rows := ["Доставлено", "Лучшая серия", "Очки"]
    var values := ["%d / %d" % [game.delivered,game.wave.size()], str(game.best_combo), str(game.score)]
    if play_mode == "endless":
        values[0] = str(game.delivered)
    if game.won:
        var time := clampf(screen_age/0.85,0,1)
        values[2] = str(roundi(game.score*(1.0-pow(1-time,3))))
    for i in range(3):
        var y := 566+i*80
        label(rows[i],Vector2(103,y),31,INK,700,335,HORIZONTAL_ALIGNMENT_LEFT)
        label(values[i],Vector2(617,y),34,INK,800,170,HORIZONTAL_ALIGNMENT_RIGHT)
        draw_line(Vector2(103,y+41),Vector2(617,y+41),FAINT,2)
    if game.won:
        var reward := ""
        if play_mode == "daily":
            if challenge_book.badges() > week_before:
                reward = "Открыт значок недели!"
            else:
                reward = "До марки недели: %d / %d дежурств" % [mini(challenge_book.week_count(challenge_seed),ChallengeProgress.WEEK_GOAL),ChallengeProgress.WEEK_GOAL]
        else:
            var next_before := Depot.next_livery(prior_stars)
            if next_before != "" and depot.available(next_before, _stars()):
                reward = "В депо открыт «%s»!" % Depot.FREE[next_before].title
            elif Depot.next_livery(_stars()) != "":
                reward = _reward_caption(_stars())
            elif game.mail_count:
                reward = "Почта  ·  +%d очков" % (game.mail_count*150)
        label(reward,Vector2(360,504),24,INK,800,600)
    if play_mode == "endless":
        label("Рекорды: %d поездов   ·   %d очк." % [challenge_book.best_delivered(),challenge_book.best_run_score()],Vector2(360,816),28,GREEN.darkened(0.29),800,620)
    elif game.won and play_mode == "daily":
        var caption := "Новый рекорд дня!" if game.score > previous_best else "Рекорд дня   ·   %d" % challenge_book.daily_best(challenge_seed)
        label(caption,Vector2(360,816),28,GREEN.darkened(0.29),800,620)
    elif game.won and selected_level % 2 == 0 and selected_level < LevelData.MAX_LEVELS:
        label("Дальше  ·  " + LevelData.TITLES[selected_level],Vector2(360,816),28,BLUE.darkened(0.18),800,620)
    elif game.won and game.score > previous_best:
        label("Новый рекорд!",Vector2(360,816),28,GREEN.darkened(0.29),800)
    elif not game.won and not paused:
        label(ad_notice if ad_notice else game.config.intro,Vector2(360,816),26,MUTED,700,635)
    elif previous_best:
        label("Рекорд   ·   %d" % previous_best,Vector2(360,816),28,MUTED)
    if pending_action != "":
        label("Ждём ответ рекламной сети…",Vector2(360,1010),29,MUTED)
        return
    # Keep retry in the same place if a video loads while the player is tapping.
    if not paused and game.can_revive() and (ads.units.has(Ads.VIDEO) or _can_continue()):
        if _can_continue():
            var title_life := "Бесплатный шанс" if _free_learning_chance() else ("Получить жизнь" if depot.owns(Depot.REMOVE_ADS) else "+1 жизнь за видео")
            _button("revive",933,title_life,"play",true)
        else:
            label("Видео пока недоступно",Vector2(360,933),27,MUTED)
        _button("primary",1052,"Ещё раз","retry",not _can_continue())
        _button("menu",1167,"В меню","back")
        return
    var next := "Дальше" if selected_level < LevelData.MAX_LEVELS else "К дежурствам"
    if play_mode == "daily":
        next = "К дежурствам"
    _button("primary",933,"Продолжить" if paused else (next if game.won else "Ещё раз"),"play",true)
    if paused or game.won:
        _button("retry",1052,"Повторить смену" if play_mode == "daily" else "Заново","retry")
    elif not game.won and play_mode == "campaign":
        _button("levels",1052,"Все смены","grid")
    _button("menu",1167,"В меню","back")

func _brief() -> void:
    _round_button("back",Vector2(76,80),"back")
    label("Смена %02d   /   %s" % [selected_level,game.config.district],Vector2(360,80),29,MUTED)
    label("Сочетание правил" if selected_level >= 35 or selected_level % 2 == 0 else "Новое правило",Vector2(360,229),29,BLUE.darkened(0.15),800)
    label(game.config.title,Vector2(360,312),60,INK,800,651)
    var center := Vector2(360,566)
    box(Rect2(68,418,584,296),WATER.lerp(PAPER,0.52),50)
    if game.config.signals:
        _signal_diagram(center)
    elif selected_level in [7,9]:
        _practice_lesson(center)
    else:
        _diagram(center)
    var lines: PackedStringArray = game.config.lesson.split("\n")
    for i in range(lines.size()):
        label(lines[i],Vector2(360,814+i*54),32,INK,700,650)
    if game.config.signals:
        var start := "зелёный" if game.config.auto else "красный"
        label("Начальный сигнал — " + start,Vector2(360,965),27,GREEN.darkened(0.3) if game.config.auto else RED.darkened(0.2),800)
    elif selected_level == 3:
        label("Станции сменили места. Смотри на фигуры.",Vector2(360,941),26,MUTED,700,650)
    elif selected_level == 5:
        label("Следи за кольцом у входа на линию.",Vector2(360,941),26,MUTED,700,650)
    if selected_level not in [7,9] or lesson_step == 2:
        _button("primary",1070,"Поехали","play",true)
    elif selected_level == 7 and lesson_step == 0:
        _button("lesson_switch",1070,"Перевести стрелку","play",true)
    elif selected_level == 9 and lesson_step == 0:
        _button("lesson_tunnel",1070,"В тоннель","play",true)

func _signal_diagram(p: Vector2) -> void:
    var t := fposmod(screen_age,4.5)
    if game.config.flip and not game.config.auto:
        var q := p+Vector2(0,24)
        for side in [-1,1]:
            stroke([q,q+Vector2(side*154,-113)],INK,14)
        stroke([q,q+Vector2(0,100)],INK,14)
        var angle := lerpf(-PI*0.75,-PI*0.25,smoothstep(1.0,1.3,t)-smoothstep(3.25,3.55,t))
        disk(q,52,INK)
        disk(q,44,PAPER)
        ring(q,39,ORANGE,6)
        arrow(q,Vector2.from_angle(angle),22,INK,8)
        var f := fposmod(t,2.25)
        var pos := q+Vector2(0,85*(1-f)) if f<1 else q+Vector2(-154 if t<2.25 else 154,-113)*minf(f-1,1.0)
        draw_set_transform(origin+pos,-PI/2 if f<1 else (-2.51 if t<2.25 else -0.63))
        carriage(BLUE,"local","classic")
        draw_set_transform(origin)
        return
    var y := p.y+35
    var clear := 0.9 if selected_level <= 22 else 2.55
    var green: bool = t >= clear or (game.config.auto and t<0.45)
    stroke([Vector2(130,y),Vector2(590,y)],INK,14)
    stroke([Vector2(225,y),Vector2(225,p.y-32)],INK,8)
    traffic_light(Vector2(225,p.y-59),green,fposmod(t*2,1))
    if selected_level > 22:
        var convoy: bool = game.config.convoy
        for i in range(2 if convoy else 1):
            var f := (t-i*0.64)/(1.85 if convoy else 2.5)
            if f >= 0 and f <= 1.0:
                draw_set_transform(origin+Vector2(590-f*366,y),PI)
                counter_car()
                draw_set_transform(origin)
    draw_set_transform(origin+Vector2(136+445*smoothstep(clear,clear+1.75,t),y))
    carriage(BLUE,"local","classic")
    draw_set_transform(origin)
    if game.config.bonus and t >= clear:
        label("+100",p+Vector2(85,-55),38,GREEN.darkened(0.25),800)

func _practice_lesson(p: Vector2) -> void:
    if selected_level == 7:
        var open_right := lesson_step == 1 and lesson_time < 0.48
        var left := p+Vector2(-150,-78)
        var right := p+Vector2(150,-78)
        stroke([p+Vector2(0,100),p,left],MUTED if open_right else INK,10)
        stroke([p,right],INK if open_right else MUTED,10)
        disk(p,36,PAPER)
        ring(p,36,BLUE,5)
        arrow(p,Vector2(1 if open_right else -1,-1).normalized(),17,INK,6)
        var t := clampf(lesson_time/0.8,0.0,1.0)
        var car := p+Vector2(0,82)
        if lesson_step == 1:
            car = car.lerp(p,t/0.5) if t < 0.5 else p.lerp(right,(t-0.5)/0.5)
        elif lesson_step == 2:
            car = right
        disk(car,20,BLUE)
        shape("square",car,9,PAPER)
        if lesson_step == 0:
            buttons.practice_switch = Rect2(p-Vector2(60,60),Vector2(120,120))
        elif lesson_step == 2:
            label("Стрелка сама вернулась влево.",Vector2(360,941),28,GREEN.darkened(0.35),800,630)
        return
    var target: String = game.wave[0].target
    if lesson_step == 0:
        stroke([p+Vector2(-196,10),p+Vector2(155,10)],INK,10)
        disk(p-Vector2(105,0),64,INK)
        destination_marks([target],p-Vector2(105,0),33)
        box(Rect2(p+Vector2(48,-45),Vector2(126,100)),MUTED,38)
        label("?",p+Vector2(112,3),52,PAPER,800)
        buttons.practice_tunnel = Rect2(90,434,540,267)
    elif lesson_step == 1:
        label("Какой знак у поезда?",p-Vector2(0,75),32,INK,800)
        var places := _tunnel_choices()
        for j in range(2):
            var q := p+Vector2(-104+208*j,28)
            disk(q,55,PAPER)
            ring(q,54,INK,3)
            destination_marks([places[j]],q,31)
            if not DisplayServer.is_touchscreen_available():
                label(str(j+1),q+Vector2(68,45),21,MUTED,700)
            buttons["lesson_correct" if places[j] == target else "lesson_wrong"] = Rect2(q-Vector2(70,68),Vector2(140,136))
        if lesson_wrong:
            label("Другой знак. Попробуй ещё раз.",Vector2(360,941),27,MUTED,700,650)
    else:
        disk(p,59,PAPER)
        destination_marks([target],p,35)
        label("Верно! В тоннеле держи знак в памяти.",Vector2(360,941),28,GREEN.darkened(0.35),800,630)

func _tunnel_choices() -> Array[String]:
    var target: String = game.wave[0].target
    var other := "RED" if target != "RED" else "GREEN"
    var both: Array[String] = [target, other]
    if game.STATIONS.find(target) % 2 == 0:
        both.reverse()
    return both

func _transfer_lesson_marks() -> Array:
    return game.preview(0)

func _diagram(p: Vector2) -> void:
    match selected_level:
        3, 5:
            draw_line(p-Vector2(230,0),p+Vector2(230,0),INK,12,true)
            draw_set_transform(origin+p,0,Vector2.ONE*2.6)
            carriage(BLUE,"express" if selected_level == 3 else "cargo","classic")
            destination_marks(["BLUE"],Vector2(-8,0),11)
            draw_set_transform(origin)
        7, 13:
            draw_dashed_line(p-Vector2(154,0),p+Vector2(154,0),BLUE,6,16)
            disk(p,36,BLUE)
            if selected_level == 7:
                icon("retry",p,PAPER)
            else:
                arrow(p+Vector2(0,-10),Vector2.LEFT,14,PAPER,5)
                arrow(p+Vector2(0,10),Vector2.RIGHT,14,PAPER,5)
            for i in [-1,1]:
                var q := p+Vector2(154*i,0)
                disk(q,55,PAPER)
                ring(q,55,INK,7)
                arrow(q,Vector2(-i,-1).normalized(),26,INK,9)
        9, 15, 19:
            for i in [-1,1]:
                var q := p+Vector2(158*i,0)
                disk(q,79,INK)
                if selected_level == 19:
                    destination_marks(["RED" if i < 0 else "GREEN"],q,38)
                elif selected_level == 9 and i > 0:
                    label("?",q,78,PAPER,800)
                elif selected_level == 15 and i < 0:
                    var pair := _transfer_lesson_marks()
                    destination_marks([pair[0]],q-Vector2(31,0),24)
                    destination_marks([pair[1]],q+Vector2(31,0),24)
                elif selected_level == 15:
                    destination_marks([game.wave[0].target],q,35)
                else:
                    destination_marks(["BLUE"],q,35)
            arrow(p,Vector2.RIGHT,27,BLUE,9)
            if selected_level == 19:
                arrow(p+Vector2(0,51),Vector2.LEFT,27,BLUE,9)
        11, 17:
            if selected_level == 11:
                for i in range(5):
                    disk(p+Vector2(-213+i*38,0),14,GREEN)
            else:
                draw_set_transform(origin+p-Vector2(133,0),0,Vector2.ONE*2.5)
                envelope(Vector2.ZERO,INK)
                draw_set_transform(origin)
            arrow(p,Vector2.RIGHT,22,BLUE,8)
            disk(p+Vector2(143,0),75,INK)
            if selected_level == 11:
                icon("clock",p+Vector2(143,-22),PAPER)
            label("+1" if selected_level == 11 else "+150",p+Vector2(143,24 if selected_level == 11 else 0),40,YELLOW,800)

func _depot() -> void:
    _round_button("back",Vector2(76,80),"back")
    label("Депо",Vector2(360,80),50,INK,800)
    var stars := _stars()
    var store := depot.provider != null
    label("Выбери оформление поездов",Vector2(360,180 if store else 212),34,INK,800,630)
    label("Скорость и очки не изменятся",Vector2(360,227 if store else 265),26,MUTED)
    var active := depot.current(stars)
    var title: String = "Полярный" if active == "polar" else Depot.FREE[active].title
    var shelf_y := 373 if store else 483
    var shelf := Rect2(54,shelf_y-109,612,218)
    buttons.fleet = shelf
    box(shelf,WATER.lerp(PAPER,0.52),36,BLUE,4)
    draw_set_transform(origin+Vector2(160,shelf_y-17),0,Vector2.ONE*1.72)
    carriage(RED,"local",active)
    destination_marks(["RED"],Vector2(-8,0),11)
    draw_set_transform(origin)
    label("Коллекция поездов",Vector2(269,shelf_y-62),35,INK,800,345,HORIZONTAL_ALIGNMENT_LEFT)
    label("Выбран: " + title,Vector2(269,shelf_y-5),26,MUTED,700,347,HORIZONTAL_ALIGNMENT_LEFT)
    label(_reward_caption(stars),Vector2(360,shelf_y+65),27,INK,800,548)
    arrow(Vector2(620,shelf_y-4),Vector2.RIGHT,15,BLUE.darkened(0.2),5)
    if depot.provider != null:
        var y := 645
        var availability := depot.available("polar",stars)
        var skin_rect := Rect2(54,y-88,612,176)
        var skin_caption := "Выбрано" if active == "polar" else "Выбрать"
        if availability:
            buttons.polar = skin_rect
        elif depot.price(Depot.PRODUCT) != "" and not depot.busy:
            skin_caption = "Купить за " + depot.price(Depot.PRODUCT)
            buttons.buy = skin_rect
        else:
            skin_caption = "RuStore"
        box(skin_rect,WATER.lerp(PAPER,0.52) if active == "polar" else PAPER,36,BLUE if active == "polar" else FAINT,4)
        draw_set_transform(origin+Vector2(172,y),0,Vector2.ONE*1.78)
        carriage(RED,"local","polar")
        destination_marks(["RED"],Vector2(-8,0),11)
        draw_set_transform(origin)
        label("Полярный",Vector2(284,y-29),34,INK,800,346,HORIZONTAL_ALIGNMENT_LEFT)
        label(skin_caption,Vector2(284,y+30),26,MUTED,700,352,HORIZONTAL_ALIGNMENT_LEFT)
        if not ads.units.is_empty() or depot.owns(Depot.REMOVE_ADS):
            var rect := Rect2(54,836,612,168)
            var bought := depot.owns(Depot.REMOVE_ADS)
            var price := depot.price(Depot.REMOVE_ADS)
            var caption := "Куплено" if bought else "RuStore"
            if not bought and not depot.busy and price != "":
                caption = "Купить за " + price
                buttons.remove_ads = rect
            box(rect,INK,36)
            label("Без рекламы",Vector2(88,888),32,PAPER,800,268,HORIZONTAL_ALIGNMENT_LEFT)
            label(caption,Vector2(634,888),27,YELLOW,800,255,HORIZONTAL_ALIGNMENT_RIGHT)
            label("Одна доп. жизнь за смену без видео",Vector2(360,950),26,PAPER,700,556)
        label(depot.status,Vector2(360,1050),26,MUTED,700,646)
        if not depot.busy:
            _button("restore",1140,"Проверить покупки","retry")
    else:
        _button("levels",1010,"Все смены","grid",true)

func _fleet() -> void:
    var stars := _stars()
    _round_button("back",Vector2(76,80),"back")
    label("Коллекция поездов",Vector2(388,80),44,INK,800,475)
    label(_reward_caption(stars),Vector2(360,200),34,INK,800,623)
    shape("star",Vector2(245,268),18,YELLOW)
    label("%d из %d звёзд" % [stars, LevelData.MAX_LEVELS*3],Vector2(392,268),28,MUTED,700,284)
    var keys := Depot.FREE.keys()
    for i in range(3):
        var key: String = keys[depot_page * 3 + i]
        var item: Dictionary = Depot.FREE[key]
        var active := key == depot.current(stars)
        var available := depot.available(key,stars)
        var y := 425 + i*199
        var rect := Rect2(54,y-84,612,167)
        if available:
            buttons[key] = rect
        box(rect,WATER.lerp(PAPER,0.52) if active else PAPER,35,BLUE if active else FAINT,4)
        draw_set_transform(origin+Vector2(162,y),0,Vector2.ONE*1.65)
        carriage(RED,"local",key)
        destination_marks(["RED"],Vector2(-8,0),11)
        draw_set_transform(origin)
        label(item.title,Vector2(278,y-27),36,INK,800,355,HORIZONTAL_ALIGNMENT_LEFT)
        var caption := ("Выбрано" if active else "Выбрать") if available else "Откроется за %d ★" % item.stars
        label(caption,Vector2(278,y+31),27,MUTED,700,355,HORIZONTAL_ALIGNMENT_LEFT)
    _split_button("fleet_next" if depot_page == 0 else "fleet_prev",Rect2(131,1002,458,101),
        "Далее  ·  2 / 2" if depot_page == 0 else "Назад  ·  1 / 2","grid")
    label("Оформления не меняют скорость и очки.",Vector2(360,1180),26,MUTED,700,640)

# Two small fountains at the platform edges, clear of the result and controls.
func _confetti() -> void:
    if screen_age >= 2.3:
        return
    for i in range(52):
        var time := screen_age - (i%7)*0.043
        if time <= 0 or time >= 1.9:
            continue
        var side := -1 if i%2 else 1
        var speed := 470.0 + (i*37)%360
        var drift := 48.0 + (i*93)%240
        var p := Vector2(360+side*(388-drift*time),462-speed*time+460*time*time)
        if p.y > 485 or (absf(p.x-360) < 280 and p.y > 155):
            continue
        if (p.x < 148 and p.y < 125) or (absf(p.y-307) < 53 and absf(p.x-360) < 338):
            continue
        var tint: Color = [RED,BLUE,YELLOW,GREEN][i%4]
        var dir := Vector2.from_angle(i+time*(4+i%6))
        var d := dir*(3+6*absf(sin(i+time*5)))
        stroke([p-d,p+d],Color(tint,clampf((1.9-time)*2,0,1)),6)
