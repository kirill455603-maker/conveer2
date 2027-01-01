extends Control
## All visuals are vector-drawn, resolution-independent and touch-friendly.
const RailGame = preload("res://scripts/rail_game.gd")
const LevelData = preload("res://scripts/levels.gd")
const SaveGame = preload("res://scripts/save_game.gd")

const REFERENCE := Vector2(720, 1280)
const BG := Color("#0b1725")
const INK := Color("#eff8ff")
const MUTED := Color("#9bb6c7")
const GOLD := Color("#ffce78")
const PANEL := Color("#14283a")
const SKY := Color("#69d7f0")
const STATION_NAMES := {"RED": "КРАСН.", "YELLOW": "ЖЁЛТАЯ", "BLUE": "СИНЯЯ", "GREEN": "ЗЕЛЁН."}
const SHORT_NAMES := {"RED": "К", "YELLOW": "Ж", "BLUE": "С", "GREEN": "З"}
const SWITCH_IDS: Array[String] = ["J1", "J2", "J3"]

var progress_data: Dictionary = {}
var selected_level: int = 1
var game: RefCounted
var mode: String = "menu"
var canvas_origin := Vector2.ZERO
var canvas_scale: float = 1.0
var sparkle_time: float = 0.0

func _ready() -> void:
    mouse_filter = Control.MOUSE_FILTER_STOP
    progress_data = SaveGame.read_progress()
    selected_level = clampi(int(progress_data.get("unlocked", 1)), 1, LevelData.MAX_LEVELS)
    game = RailGame.new(selected_level)
    set_process(true)
    queue_redraw()

func _process(delta: float) -> void:
    sparkle_time += delta
    if mode == "playing":
        game.advance(delta)
        if game.finished:
            if game.won:
                progress_data = SaveGame.record_result(progress_data, game.level_number, game.score, game.stars())
            mode = "result"
    queue_redraw()

func _input(event: InputEvent) -> void:
    if event is InputEventKey and event.pressed and not event.echo:
        if event.keycode == KEY_ESCAPE:
            if mode == "playing":
                mode = "paused"
            elif mode == "paused":
                mode = "playing"
            elif mode == "result":
                mode = "menu"
        elif mode == "playing" and event.keycode in [KEY_1, KEY_2, KEY_3]:
            game.toggle_switch(SWITCH_IDS[int(event.keycode) - KEY_1])
        elif mode == "playing" and event.keycode == KEY_SPACE:
            game.use_hold()
        queue_redraw()

func _gui_input(event: InputEvent) -> void:
    if not event is InputEventMouseButton:
        return
    if event.button_index != MOUSE_BUTTON_LEFT or not event.pressed:
        return
    var pos: Vector2 = (event.position - canvas_origin) / canvas_scale
    if pos.x < 0.0 or pos.y < 0.0 or pos.x > REFERENCE.x or pos.y > REFERENCE.y:
        return
    match mode:
        "menu":
            if Rect2(80, 1020, 560, 92).has_point(pos):
                _start_level(selected_level)
            elif Rect2(144, 911, 110, 82).has_point(pos):
                selected_level = maxi(selected_level - 1, 1)
                game.reset(selected_level)
            elif Rect2(466, 911, 110, 82).has_point(pos):
                selected_level = mini(selected_level + 1, int(progress_data.get("unlocked", 1)))
                game.reset(selected_level)
        "playing":
            if Rect2(610, 40, 78, 80).has_point(pos):
                mode = "paused"
            elif Rect2(34, 1094, 310, 88).has_point(pos):
                game.use_hold()
            elif Rect2(376, 1094, 310, 88).has_point(pos):
                game.reset(game.level_number)
            else:
                for id in SWITCH_IDS:
                    if pos.distance_to(RailGame.POSITIONS[id]) < 51.0:
                        game.toggle_switch(id)
                        break
        "paused":
            if Rect2(125, 643, 470, 86).has_point(pos):
                mode = "playing"
            elif Rect2(125, 752, 470, 86).has_point(pos):
                mode = "menu"
        "result":
            if Rect2(125, 652, 470, 86).has_point(pos):
                if game.won and game.level_number < LevelData.MAX_LEVELS:
                    _start_level(game.level_number + 1)
                else:
                    _start_level(game.level_number)
            elif Rect2(125, 764, 470, 86).has_point(pos):
                mode = "menu"
                selected_level = mini(int(progress_data.get("unlocked", 1)), LevelData.MAX_LEVELS)
                game.reset(selected_level)
    queue_redraw()
    accept_event()

func _start_level(number: int) -> void:
    selected_level = clampi(number, 1, LevelData.MAX_LEVELS)
    game.reset(selected_level)
    mode = "playing"

func _notification(what: int) -> void:
    if what == NOTIFICATION_APPLICATION_FOCUS_OUT and mode == "playing":
        mode = "paused"

func _draw() -> void:
    canvas_scale = minf(size.x / REFERENCE.x, size.y / REFERENCE.y)
    if canvas_scale <= 0.0:
        return
    canvas_origin = (size - REFERENCE * canvas_scale) * 0.5
    _set_transform()
    _draw_background()
    match mode:
        "menu":
            _draw_menu()
        "playing":
            _draw_playing()
        "paused":
            _draw_playing()
            _draw_pause_overlay()
        "result":
            _draw_playing()
            _draw_result_overlay()
    draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _set_transform(at: Vector2 = Vector2.ZERO, angle: float = 0.0) -> void:
    draw_set_transform(canvas_origin + at * canvas_scale, angle, Vector2.ONE * canvas_scale)

func _panel(rect: Rect2, fill: Color, radius: int = 20, outline: Color = Color.TRANSPARENT, line: int = 0) -> void:
    var style := StyleBoxFlat.new()
    style.bg_color = fill
    style.set_corner_radius_all(radius)
    if line > 0:
        style.border_color = outline
        style.set_border_width_all(line)
    draw_style_box(style, rect)

func _text(content: String, x: float, y: float, font_size: int, color: Color = INK, center: bool = false, width: float = 0.0) -> void:
    var align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_CENTER if center else HORIZONTAL_ALIGNMENT_LEFT
    draw_string(ThemeDB.fallback_font, Vector2(x, y), content, align, width if center else -1.0, font_size, color)

func _draw_background() -> void:
    draw_rect(Rect2(Vector2.ZERO, REFERENCE), BG)
    draw_circle(Vector2(640, 115), 174.0, Color("#10273a"))
    draw_circle(Vector2(42, 1015), 208.0, Color("#102033"))
    for i in range(28):
        var x: float = float((i * 193 + 61) % 720)
        var y: float = float((i * 307 + 95) % 1280)
        var twinkle: float = 0.5 + 0.5 * sin(sparkle_time * 0.9 + float(i))
        draw_circle(Vector2(x, y), 1.2 + twinkle * 1.2, Color("#568099", 0.18 + 0.21 * twinkle))

func _draw_menu() -> void:
    _text("АРКАДНАЯ ГОЛОВОЛОМКА", 75, 110, 21, SKY)
    _text("НЕ ТОТ", 66, 207, 78, INK)
    _text("ПОЕЗД!", 66, 288, 83, GOLD)
    _panel(Rect2(28, 328, 664, 550), PANEL, 30, Color("#2a5263"), 3)
    _text("ПЕРЕВОДИ СТРЕЛКИ — СПАСАЙ РЕЙСЫ", 68, 362, 19, MUTED)
    _draw_tracks(true)
    var illustration: Dictionary = {"target": "RED", "from": "SPAWN", "to": "J1", "progress": 0.51, "kind": "local"}
    _draw_train(illustration)
    _panel(Rect2(124, 903, 472, 99), Color("#1b3548"), 23)
    _text("‹", 151, 972, 51, GOLD)
    _text("УРОВЕНЬ %02d" % selected_level, 234, 959, 31, INK, true, 250)
    _text("›", 533, 972, 51, GOLD)
    var best: Dictionary = progress_data.get("best", {}).get(str(selected_level), {})
    var star_count: int = int(best.get("stars", 0))
    for j in range(3):
        _star(Vector2(322 + j * 38, 982), 12, GOLD if j < star_count else Color("#4b6577"))
    _button(Rect2(80, 1020, 560, 92), "НАЧАТЬ СМЕНУ", GOLD, BG, 33)
    _text("Один палец. Три стрелки. Никаких аварий.", 56, 1172, 22, MUTED, true, 608)
    _text("20 УРОВНЕЙ  •  БЕЗ ИНТЕРНЕТА", 40, 1236, 18, SKY, true, 640)

func _draw_playing() -> void:
    _text("НЕ ТОТ ПОЕЗД!", 39, 82, 43, INK)
    _panel(Rect2(607, 42, 80, 76), Color("#28475a"), 22)
    draw_rect(Rect2(635, 63, 8, 33), GOLD)
    draw_rect(Rect2(650, 63, 8, 33), GOLD)
    _text("УРОВЕНЬ %02d · %s" % [game.level_number, str(game.config["title"])], 41, 126, 23, MUTED)
    _small_stat(Rect2(33, 155, 204, 102), "ДОСТАВЛЕНО", "%d / %d" % [game.delivered, game.wave.size()], SKY)
    _small_stat(Rect2(257, 155, 204, 102), "ОШИБКИ", "%d / %d" % [game.mistakes, game.lives], Color("#ff8994"))
    _small_stat(Rect2(481, 155, 204, 102), "ОЧКИ", str(game.score), GOLD)
    _panel(Rect2(28, 287, 664, 586), PANEL, 30, Color("#2b4d60"), 3)
    _draw_tracks(false)
    for train in game.trains:
        _draw_train(train)
    _panel(Rect2(48, 813, 626, 43), Color("#223b4c"), 13)
    _text(game.message, 57, 843, 18, INK, true, 607)
    _panel(Rect2(32, 902, 656, 163), Color("#172c40"), 25, Color("#345367"), 2)
    _text("СЛЕДУЮЩИЙ ПОЕЗД", 59, 949, 19, MUTED)
    var upcoming: String = game.next_target()
    if upcoming.is_empty():
        _text("ВСЕ СОСТАВЫ НА ПУТИ", 59, 1008, 28, INK)
    else:
        _panel(Rect2(55, 973, 52, 48), RailGame.COLORS[upcoming], 13)
        _text(str(SHORT_NAMES[upcoming]), 57, 1006, 24, BG, true, 49)
        _text(str(STATION_NAMES[upcoming]), 124, 1009, 28, INK)
        _text("ЧЕРЕЗ %.1f с" % game.next_arrival_in(), 469, 1008, 23, SKY)
    _button(Rect2(34, 1094, 310, 88), "ПАУЗА ВРЕМЕНИ ×%d" % game.holds, SKY if game.holds > 0 else Color("#486779"), BG, 21)
    _button(Rect2(376, 1094, 310, 88), "ЗАНОВО", Color("#324d61"), INK, 26)
    _text("КАСАЙСЯ ЖЁЛТЫХ СТРЕЛОК, ЧТОБЫ МЕНЯТЬ ПУТЬ", 40, 1230, 18, MUTED, true, 640)
    if game.hold_timer > 0.0:
        _panel(Rect2(180, 277, 360, 48), GOLD, 15)
        _text("ВРЕМЯ ЗАМЕРЛО: %.1f" % game.hold_timer, 199, 311, 23, BG, true, 322)

func _small_stat(rect: Rect2, heading: String, value: String, tint: Color) -> void:
    _panel(rect, Color("#1b3245"), 20)
    _text(heading, rect.position.x + 14, rect.position.y + 32, 17, MUTED)
    _text(value, rect.position.x + 14, rect.position.y + 76, 33, tint)

func _draw_tracks(illustration: bool) -> void:
    # Render rail ties first, then steel, then glowing selected routes.
    for source in RailGame.ROUTES.keys():
        var options: Array = RailGame.ROUTES[source]
        for target in options:
            var a: Vector2 = RailGame.POSITIONS[source]
            var b: Vector2 = RailGame.POSITIONS[target]
            var tangent: Vector2 = (b - a).normalized()
            var normal: Vector2 = Vector2(-tangent.y, tangent.x)
            for k in range(1, 8):
                var p: Vector2 = a.lerp(b, float(k) / 8.0)
                draw_line(p - normal * 11.0, p + normal * 11.0, Color("#426176"), 4.0, true)
            draw_line(a, b, Color("#080f1c"), 17.0, true)
            draw_line(a, b, Color("#7799a8"), 8.0, true)
            draw_line(a, b, Color("#d0e3db"), 2.0, true)
    for id in SWITCH_IDS:
        var options: Array = RailGame.ROUTES[id]
        var active: String = str(options[int(game.switches.get(id, 0))])
        draw_line(RailGame.POSITIONS[id], RailGame.POSITIONS[active], Color("#ffcc73", 0.75), 7.0, true)
    _draw_stations()
    for i in range(SWITCH_IDS.size()):
        var id: String = SWITCH_IDS[i]
        var p: Vector2 = RailGame.POSITIONS[id]
        draw_circle(p, 32.0, Color("#f2c56e", 0.28))
        draw_circle(p, 26.0, GOLD)
        draw_circle(p, 20.0, Color("#26394a"))
        _text(str(i + 1), p.x - 20.0, p.y + 9.0, 24, INK, true, 40)
        draw_circle(p + Vector2(24, -23), 5.0, SKY)
    if illustration:
        _text("↖", 285, 518, 34, GOLD)
        _text("↘", 285, 637, 34, GOLD)

func _draw_stations() -> void:
    for dest in LevelData.STATIONS:
        var pos: Vector2 = RailGame.POSITIONS[dest]
        var tint: Color = RailGame.COLORS[dest]
        _panel(Rect2(pos.x - 46.0, pos.y - 30.0, 88, 59), Color("#1b3345"), 15, tint, 3)
        _text(str(STATION_NAMES[dest]), pos.x - 44.0, pos.y + 6.0, 15, tint, true, 84)
        draw_circle(pos + Vector2(-40, -25), 6.0, tint)

func _draw_train(train: Dictionary) -> void:
    var center: Vector2 = game.train_position(train) if train.has("speed") else RailGame.POSITIONS["SPAWN"].lerp(RailGame.POSITIONS["J1"], float(train["progress"]))
    var angle: float = game.train_rotation(train) if train.has("speed") else 0.0
    var tint: Color = RailGame.COLORS[str(train["target"])]
    _set_transform(center, angle)
    draw_circle(Vector2(-18, -21), 9, Color("#101b28"))
    draw_circle(Vector2(18, -21), 9, Color("#101b28"))
    draw_circle(Vector2(-18, 21), 9, Color("#101b28"))
    draw_circle(Vector2(18, 21), 9, Color("#101b28"))
    _panel(Rect2(-31, -20, 62, 40), tint, 12, Color("#ffffff", 0.65), 2)
    draw_rect(Rect2(10, -11, 12, 22), Color("#15364c"))
    draw_circle(Vector2(26, 0), 4, Color.WHITE)
    _text(str(SHORT_NAMES[str(train["target"])]), -23, 9, 26, BG, true, 29)
    if str(train.get("kind", "local")) == "express":
        draw_line(Vector2(-26, -13), Vector2(0, -13), Color.WHITE, 3)
    if str(train.get("kind", "local")) == "cargo":
        draw_circle(Vector2(-31, 0), 5, Color("#d9e3ea"))
    _set_transform()

func _draw_pause_overlay() -> void:
    draw_rect(Rect2(Vector2.ZERO, REFERENCE), Color(0.01, 0.05, 0.09, 0.80))
    _panel(Rect2(65, 367, 590, 532), Color("#1a3348"), 31, Color("#50758a"), 3)
    _text("ПАУЗА", 110, 481, 63, GOLD, true, 500)
    _text("Поезда ждут решения диспетчера.", 91, 557, 24, MUTED, true, 540)
    _button(Rect2(125, 643, 470, 86), "ПРОДОЛЖИТЬ", GOLD, BG, 31)
    _button(Rect2(125, 752, 470, 86), "ГЛАВНОЕ МЕНЮ", Color("#324f62"), INK, 26)

func _draw_result_overlay() -> void:
    draw_rect(Rect2(Vector2.ZERO, REFERENCE), Color(0.01, 0.05, 0.09, 0.86))
    _panel(Rect2(65, 339, 590, 564), Color("#1a3348"), 31, Color("#50758a"), 3)
    var won: bool = game.won
    _text("СМЕНА ГОТОВА!" if won else "РЕЙС СОРВАН", 91, 438, 49 if won else 47, GOLD if won else Color("#ff8994"), true, 540)
    if won:
        for i in range(3):
            _star(Vector2(282 + i * 78, 520), 31, GOLD if i < game.stars() else Color("#4b6070"))
        _text("ДОСТАВЛЕНО: %d / %d" % [game.delivered, game.wave.size()], 110, 595, 25, INK, true, 500)
        _text("ОЧКИ: %d   ·   СЕРИЯ: %d" % [game.score, game.best_combo], 110, 632, 23, MUTED, true, 500)
    else:
        _text(game.failure_reason if not game.failure_reason.is_empty() else game.message, 92, 520, 20, Color("#ffc2c4"), true, 535)
        _text("УСПЕШНО: %d / %d" % [game.delivered, game.wave.size()], 110, 596, 26, INK, true, 500)
    var next_text: String = "СЛЕДУЮЩИЙ УРОВЕНЬ" if won and game.level_number < LevelData.MAX_LEVELS else "ПОПРОБОВАТЬ ЕЩЁ"
    _button(Rect2(125, 652, 470, 86), next_text, GOLD, BG, 26)
    _button(Rect2(125, 764, 470, 86), "В МЕНЮ", Color("#324f62"), INK, 28)

func _button(rect: Rect2, content: String, background: Color, foreground: Color, font_size: int) -> void:
    _panel(rect, background, 23)
    _text(content, rect.position.x + 8, rect.position.y + rect.size.y * 0.64, font_size, foreground, true, rect.size.x - 16)

func _star(center: Vector2, radius: float, color: Color) -> void:
    var vertices := PackedVector2Array()
    for i in range(10):
        var r: float = radius if i % 2 == 0 else radius * 0.45
        var theta: float = -PI * 0.5 + float(i) * PI / 5.0
        vertices.append(center + Vector2(cos(theta), sin(theta)) * r)
    draw_colored_polygon(vertices, color)
