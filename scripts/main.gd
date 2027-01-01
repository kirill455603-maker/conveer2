extends "res://scripts/ink.gd"
const RailGame = preload("res://scripts/rail_game.gd")
const LevelData = preload("res://scripts/levels.gd")
const SaveGame = preload("res://scripts/save_game.gd")
const Atlas = preload("res://scripts/atlas.gd")
const Board = preload("res://scripts/board.gd")
const Effects = preload("res://scripts/effects.gd")
const Ads = preload("res://scripts/ads.gd")
const Depot = preload("res://scripts/depot.gd")
const PlayStats = preload("res://scripts/play_stats.gd")
const REFERENCE := Vector2(720, 1280)

var progress_data := SaveGame.read_progress()
var selected_level: int = progress_data.unlocked
var game := RailGame.new(selected_level)
var board := Board.new(game)
var atlas := Atlas.new()
var audio := Effects.new()
var depot := Depot.new()
var ads := Ads.new()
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
    selected_level = clampi(number, 1, progress_data.unlocked)
    game.reset(selected_level)
    board.reset()
    prior_stars = _stars()
    previous_best = int(_best(selected_level).get("score", 0))
    tutorial_done = selected_level > 2 or progress_data.completed >= selected_level
    result_delay = 0.0
    life_glow = 0.0
    ad_notice = ""
    if not retry and selected_level > 1 and selected_level % 2 == 1 and not stats.played(selected_level):
        _show_screen("brief")
    else:
        _depart()

func _depart() -> void:
    board.skin = depot.current(_stars())
    active_seconds = 0
    stats.record(selected_level,"starts")
    _show_screen("playing")

func _arrival(_station: String, points: int) -> void:
    audio.cue("bell" if points else "buzz")

func _process(delta: float) -> void:
    clock += delta
    screen_age += delta
    if mode == "result" and screen_age < 2.5:
        queue_redraw()
    if depot.busy:
        depot.poll_timeout()
    if mode == "menu":
        atlas.time = clock
        atlas.queue_redraw()
    elif mode == "playing":
        if game.finished:
            result_delay -= delta
            if result_delay <= 0:
                _show_screen("result")
                return
        elif board.guide.is_empty():
            life_glow = maxf(0.0, life_glow-delta)
            active_seconds += minf(delta,0.15)
            game.advance(delta)
            _guide_first_switch()
            if game.finished:
                result_delay = 0.65
                if game.won:
                    stats.record(selected_level,"wins",active_seconds)
                    progress_data = SaveGame.record_result(progress_data, selected_level, game.score, game.stars())
                elif game.mistakes < game.lives:
                    audio.cue("buzz")
        board.update_board(delta)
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
        _:
            _show_screen("menu")

func _input(event: InputEvent) -> void:
    if event is InputEventKey and event.pressed and not event.echo:
        if event.keycode == KEY_ESCAPE:
            _back()
        elif event.keycode == KEY_ENTER and mode in ["menu", "paused", "result", "brief"]:
            _act("primary")
        elif mode == "playing":
            if event.keycode in [KEY_1, KEY_2, KEY_3]:
                _act(game.SWITCH_IDS[event.keycode-KEY_1])
            elif event.keycode == KEY_F:
                _act("stamp_" + str(game.pending_mail()))
            elif event.keycode == KEY_SPACE:
                _act("hold")

func _gui_input(event: InputEvent) -> void:
    if not (event is InputEventMouseButton or event is InputEventMouseMotion):
        return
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

func _can_continue() -> bool:
    return game.can_revive() and (depot.owns(Depot.REMOVE_ADS) or ads.available(Ads.VIDEO))

func _continue_shift() -> void:
    if not game.revive():
        return
    stats.record(selected_level,"revivals")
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
            stats.record(selected_level,"video_rewards")
            _continue_shift()
        else:
            ad_notice = "Просмотр не подтверждён. Жизнь не добавлена."
            queue_redraw()
    else:
        _execute(action)

func _act(action: String) -> void:
    if pending_action != "":
        return
    if mode == "result":
        if action == "revive":
            if depot.owns(Depot.REMOVE_ADS):
                _continue_shift()
            elif _can_continue():
                stats.record(selected_level,"video_requests")
                pending_action = action
                if not ads.present(Ads.VIDEO):
                    _ad_closed(false)
                queue_redraw()
            return
        if not action in ["primary","retry","levels","menu"]:
            return
        if not game.won:
            stats.record(selected_level,"losses",active_seconds)
        pending_action = action
        if ads.present(Ads.BREAK):
            queue_redraw()
            return
        pending_action = ""
    _execute(action)

func _execute(action: String) -> void:
    if mode == "playing" and game.finished:
        return
    if action in game.SWITCH_IDS:
        if mode != "playing" or (board.guide != "" and board.guide != action):
            return
        game.toggle_switch(action)
        board.guide = ""
        audio.cue("switch")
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
        "depot":
            _show_screen("depot")
        "classic", "amber", "polar":
            if mode == "depot":
                depot.select(action,_stars())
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
                _depart()
            elif mode == "paused":
                _show_screen("playing")
            elif mode == "result" and game.won:
                if selected_level == LevelData.MAX_LEVELS:
                    _show_screen("levels")
                else:
                    stats.record(selected_level,"continues")
                    _start_level(selected_level + 1)
            elif mode == "result":
                _retry()
            else:
                _start_level(selected_level)
        "back", "back_help":
            _back()
        "menu", "levels", "paused":
            if mode == "result" and game.won:
                selected_level = progress_data.unlocked
            elif mode == "paused" and action == "menu":
                stats.record(selected_level,"exits",active_seconds)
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
    var action := "restarts" if mode == "paused" else ("replays" if game.won else "retries")
    stats.record(selected_level,action,active_seconds if mode == "paused" else 0.0)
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
    if primary:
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
    var title := "Не тот поезд"
    var w := face(800).get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,94).x
    label(title, Vector2(345,205),94,INK,800)
    label("!", Vector2(359+w/2,205),94,RED,800)
    label("Смена %02d   ·   %s" % [selected_level, LevelData.TITLES[selected_level-1]], Vector2(360,923), 32, INK, 700, 638)
    _button("primary",1044,"Начать смену","play",true)
    _button("levels",1172,"Все смены","grid")

func _levels() -> void:
    _round_button("back",Vector2(76,80),"back")
    label("Все смены",Vector2(151,78),49,INK,800,330,HORIZONTAL_ALIGNMENT_LEFT)
    var stars := _stars()
    shape("star",Vector2(538,80),23,YELLOW)
    label("%d / 60" % stars,Vector2(620,78),29)
    for row in range(4):
        var y := 205 + row * 244
        var tint: Color = [RED,BLUE,GREEN,YELLOW][row]
        disk(Vector2(60,y),11,tint)
        label(LevelData.DISTRICTS[row],Vector2(88,y),32,INK,800,300,HORIZONTAL_ALIGNMENT_LEFT)
        draw_line(Vector2(98,y+102),Vector2(622,y+102),tint,10,true)
        for col in range(5):
            var n := 1 + row*5 + col
            var p := Vector2(98+col*131,y+102)
            var key := str(n)
            var unlocked: bool = n <= progress_data.unlocked
            var active := selected_level == n or hover == key
            disk(p,47, INK if active else PAPER)
            ring(p,47,INK if unlocked else FAINT,5)
            if unlocked:
                buttons[key] = Rect2(p - Vector2(59,59),Vector2(118,140))
                label("%02d" % n,p,33,PAPER if active else INK,800)
                for i in range(3):
                    shape("star",p+Vector2((i-1)*29,74),12,YELLOW if i < int(_best(n).get("stars",0)) else FAINT)
            else:
                icon("lock",p, MUTED)
    var n := hover.to_int() if hover.is_valid_int() else selected_level
    var best := int(_best(n).get("score",0))
    var caption := "%s   ·   Рекорд %d" % [LevelData.TITLES[n-1],best] if best else "Нажми на номер, чтобы начать смену"
    label(caption, Vector2(360,1195),26,MUTED,700,630)

func _hud() -> void:
    draw_set_transform(origin - Vector2(0,headroom))
    _round_button("paused",Vector2(638+spread,80),"pause")
    buttons.paused.position.y -= headroom
    label("Смена %02d   /   %s" % [selected_level,game.config.district],Vector2(44-spread,48),24,MUTED,700,510,HORIZONTAL_ALIGNMENT_LEFT)
    label(game.config.title,Vector2(42-spread,98),46,INK,800,522,HORIZONTAL_ALIGNMENT_LEFT)
    icon("train", Vector2(65-spread,178))
    label("%d / %d" % [game.delivered,game.wave.size()],Vector2(111-spread,177),30,INK,800,144,HORIZONTAL_ALIGNMENT_LEFT)
    label("%d очк." % game.score,Vector2(360,177),30,INK,800)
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
    var step := (632.0 + spread * 2) / game.wave.size()
    for i in range(game.wave.size()):
        box(Rect2(44-spread+i*step,222,step-4,9), INK if i < game.processed else FAINT, 4)
    for id in game.SWITCH_IDS:
        if board.guide == "" or board.guide == id:
            buttons[id] = Rect2(board.positions[id]-Vector2(62,62),Vector2(124,124))
    var mail := game.pending_mail()
    if mail >= 0:
        buttons["stamp_" + str(mail)] = Rect2(Board.MAIL_POSITION-Vector2(62,62),Vector2(124,124))
    var hint: String = game.config.intro
    if game.finished and not game.won:
        hint = game.failure_reason
    elif board.guide != "":
        hint = "Нажми на стрелку %s, чтобы повернуть вправо" % board.guide.right(1)
    elif life_glow > 0:
        hint = "Ещё одна жизнь! Проверь стрелки."
    elif game.hold_timer > 0:
        hint = "Время остановлено. Переводи стрелки!"
    elif game.swapped and game.next_spawn == LevelData.SWAP_AFTER:
        hint = "Пути изменились! Проверь станции."
    elif mail >= 0:
        hint = "Нажми на конверт за +150 очков!" if DisplayServer.is_touchscreen_available() else "Конверт или F  ·  +150 очков"
    elif game.charge_until > game.elapsed:
        hint = "За серию получено стоп-время!"
    elif game.config.direct and game.processed == 0:
        hint = "Боковые пути идут сразу к стрелкам 2 и 3."
    elif selected_level in [3,5] and game.processed == 0:
        hint = "Из входа с кольцом скоро выйдет поезд."
    elif selected_level == 1 and game.next_spawn <= 1:
        hint = "Первый поезд едет к кругу. Путь уже открыт."
        if game.switches.J1 != 0 or game.switches.J2 != 0:
            hint = "К кругу ведут стрелки 1 и 2 влево."
    elif selected_level == 1 and game.processed == 0:
        hint = "К квадрату поверни стрелку 1 вправо."
    elif selected_level == 2 and game.processed < 3:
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
    label(hint,Vector2(360,1134 if wide else 1051),29,INK,700,650)
    if wide and not DisplayServer.is_touchscreen_available():
        label("1, 2, 3  —  стрелки      Пробел  —  стоп-время", Vector2(360,1195), 24, MUTED)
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

func _queue() -> void:
    var upcoming := game.next_target()
    if upcoming == "":
        label("Все в пути",Vector2(174,1164),28,MUTED)
        return
    var side: String = LevelData.ENTRY_NAMES[game.wave[game.next_spawn].entry]
    label("%s   ·   %.1f с" % [side,game.next_arrival_in()],Vector2(49,1130),26,INK if game.warning_entry() != "" else MUTED,700,278,HORIZONTAL_ALIGNMENT_LEFT)
    for i in range(mini(3, game.wave.size() - game.next_spawn)):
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

func _summary() -> void:
    var paused := mode == "paused"
    if game.won:
        _confetti()
    _brand()
    if paused:
        _utility()
    label("Смена %02d   ·   %s" % [selected_level,game.config.title],Vector2(360,210),31,MUTED,700,628)
    var victory := "Все смены пройдены!" if selected_level == LevelData.MAX_LEVELS else "Смена пройдена!"
    var title := "Пауза" if paused else (victory if game.won else "Рейс сорван")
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
        label("Ещё один шанс в этой смене",Vector2(360,504),26,INK,700,630)
    elif paused:
        var lines: PackedStringArray = game.config.lesson.split("\n")
        for i in range(lines.size()):
            label(lines[i],Vector2(360,402+i*45),28,MUTED,700,640)
    else:
        label(game.failure_reason,Vector2(360,429),30,RED.darkened(0.15),700,635)
    var rows := ["Доставлено", "Лучшая серия", "Очки"]
    var values := ["%d / %d" % [game.delivered,game.wave.size()], str(game.best_combo), str(game.score)]
    if game.won:
        var time := clampf(screen_age/0.85,0,1)
        values[2] = str(roundi(game.score*(1.0-pow(1-time,3))))
    for i in range(3):
        var y := 566+i*80
        label(rows[i],Vector2(103,y),31,INK,700,335,HORIZONTAL_ALIGNMENT_LEFT)
        label(values[i],Vector2(617,y),34,INK,800,170,HORIZONTAL_ALIGNMENT_RIGHT)
        draw_line(Vector2(103,y+41),Vector2(617,y+41),FAINT,2)
    if game.won and prior_stars < Depot.GOAL:
        var stars := _stars()
        var reward := "В депо открыт «Янтарь»!" if stars >= Depot.GOAL else "«Янтарь» в депо  ·  %d из %d звёзд" % [stars,Depot.GOAL]
        label(reward,Vector2(360,504),24,INK,800,600)
    elif game.won and game.mail_count:
        label("Почта  ·  +%d очков" % (game.mail_count*150),Vector2(360,504),24,INK,800)
    if game.won and selected_level % 2 == 0 and selected_level < LevelData.MAX_LEVELS:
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
            var title_life := "Получить жизнь" if depot.owns(Depot.REMOVE_ADS) else "+1 жизнь за видео"
            _button("revive",933,title_life,"play",true)
        else:
            label("Видео пока недоступно",Vector2(360,933),27,MUTED)
        _button("primary",1052,"Ещё раз","retry",not _can_continue())
        _button("menu",1167,"В меню","back")
        return
    var next := "Дальше" if selected_level < LevelData.MAX_LEVELS else "Все смены"
    _button("primary",933,"Продолжить" if paused else (next if game.won else "Ещё раз"),"play",true)
    if paused or game.won:
        _button("retry",1052,"Заново","retry")
    else:
        _button("levels",1052,"Все смены","grid")
    _button("menu",1167,"В меню","back")

func _brief() -> void:
    _round_button("back",Vector2(76,80),"back")
    label("Смена %02d   /   %s" % [selected_level,game.config.district],Vector2(360,80),29,MUTED)
    label("Новое правило",Vector2(360,229),29,BLUE.darkened(0.15),800)
    label(game.config.title,Vector2(360,312),60,INK,800,651)
    var center := Vector2(360,566)
    box(Rect2(68,418,584,296),WATER.lerp(PAPER,0.52),50)
    _diagram(center)
    var lines: PackedStringArray = game.config.lesson.split("\n")
    for i in range(lines.size()):
        label(lines[i],Vector2(360,814+i*54),32,INK,700,650)
    if selected_level in [3,5]:
        label("Следи за кольцом у входа на линию.",Vector2(360,941),26,MUTED,700,650)
    _button("primary",1070,"Поехали","play",true)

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
                    destination_marks(["RED"],q-Vector2(31,0),24)
                    destination_marks(["BLUE"],q+Vector2(31,0),24)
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
    var keys := ["classic","amber"]
    if depot.provider != null:
        keys.append("polar")
    for i in range(keys.size()):
        var key: String = keys[i]
        var active := key == depot.current(stars)
        var y := 352+i*188 if store else 433+i*218
        var rect := Rect2(54,y-88,612,176)
        var can_select := depot.available(key,stars)
        var caption := "Выбрано" if active else "Выбрать"
        if can_select:
            buttons[key] = rect
        elif key == "amber":
            caption = "Собери звёзды  %d / %d" % [stars,Depot.GOAL]
        elif depot.price(Depot.PRODUCT) != "" and not depot.busy:
            caption = "Купить за " + depot.price(Depot.PRODUCT)
            buttons.buy = rect
        else:
            caption = "RuStore"
        box(rect,WATER.lerp(PAPER,0.52) if active else PAPER,36,BLUE if active else FAINT,4)
        draw_set_transform(origin+Vector2(172,y),0,Vector2.ONE*1.78)
        carriage(RED,"local",key)
        destination_marks(["RED"],Vector2(-8,0),11)
        draw_set_transform(origin)
        label(["Классика","Янтарь","Полярный"][i],Vector2(284,y-29),34,INK,800,346,HORIZONTAL_ALIGNMENT_LEFT)
        label(caption,Vector2(284,y+30),26,MUTED,700,352,HORIZONTAL_ALIGNMENT_LEFT)
    if depot.provider != null:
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
