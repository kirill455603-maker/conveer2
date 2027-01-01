extends SceneTree
## Records real scene frames. Run in an isolated HOME/XDG_DATA_HOME.
## Staged campaign progress only makes later screens accessible for the demo.
## All visible actions are dispatched through viewport input.

const SCENE = preload("res://scenes/main.tscn")
const FPS := 30
var ui
var remembered := {}
var captions: Label
var failures := 0

func _initialize() -> void:
    _capture.call_deferred()

func _capture() -> void:
    root.content_scale_size = Vector2i(720, 1280)
    root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
    root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
    ui = SCENE.instantiate()
    root.add_child(ui)
    _make_caption()
    _caption("Первые смены")
    await _wait(1.65)

    # Deliver the first train to a wrong station on purpose: this is a real
    # failed route, not a result screen assembled by the demo.
    if not await _click("primary", "playing"):
        return
    _key(KEY_2)
    if not await _until_screen("result", 12.0, true):
        return
    if not ui.game.can_revive() or not ui._free_learning_chance():
        _fail("First failed route must offer the real free learning chance")
        return
    _caption("Первую ошибку можно исправить бесплатно")
    await _wait(2.4)
    if not await _click("revive", "playing"):
        return
    if not ui.game.revived or ui.game.finished:
        _fail("Free learning chance must restore the real shift")
        return
    await _route_for(2.75)
    if not await _menu_from_playing():
        return

    # Fixture for the tour only: open later campaign scenes and cosmetics,
    # without replaying identical introductory footage.
    ui.progress_data = {"unlocked": 10, "completed": 9, "best": {}}
    for number in range(1, 10):
        ui.progress_data.best[str(number)] = {"score": 1400, "stars": 3}
    ui.selected_level = 7
    ui.queue_redraw()
    print("CAPTURE_FIXTURE: staged 27 campaign stars, unlocked shift 10")

    _caption("Демо · более поздние смены открыты")
    await _wait(1.0)
    _caption("Смена 7 · Пробуем пружинную стрелку")
    if not await _click("levels", "levels") or not await _click("7", "brief"):
        return
    if not await _complete_lesson(7):
        return
    var order_a: Array = ui.game.config.order.duplicate()
    await _route_for(4.0)
    if not await _menu_from_playing():
        return

    _caption("Смена 9 · Станции уже на других местах")
    if not await _click("levels", "levels") or not await _click("9", "brief"):
        return
    if not await _complete_lesson(9):
        return
    print("CAPTURE_LAYOUTS: shift 7 ", order_a, " -> shift 9 ", ui.game.config.order)
    if order_a == ui.game.config.order:
        _fail("Fixtures for shifts 7 and 9 must show different station order")
        return
    await _route_for(4.5)
    if not await _menu_from_playing():
        return

    _caption("Коллекция · Награды за звёзды (демо)")
    if not await _click("depot", "depot"):
        return
    await _wait(1.0)
    if not await _click("fleet", "fleet"):
        return
    await _wait(1.0)
    # With 24+ stars, the collection opens on page two. Scroll back
    # to the unlocked trains before selecting Malachite.
    if not await _click("fleet_prev", "fleet"):
        return
    await _wait(1.2)
    if not await _click("jade", "fleet"):
        return
    if ui.depot.current(ui._stars()) != "jade":
        _fail("Earned Malachite train must be selected by the real button")
        return
    await _wait(0.7)
    if not await _click("back", "depot") or not await _click("back", "menu"):
        return

    _caption("Дежурство дня и бесконечный режим")
    if not await _click("challenges", "challenges"):
        return
    await _wait(2.75)
    if not await _click("daily", "playing"):
        return
    if ui.play_mode != "daily":
        _fail("Daily challenge must start from the Dailies menu")
        return
    _caption("Дежурство дня · Одинаковая карта для всех")
    await _route_for(5.3)
    if not await _menu_from_playing():
        return

    if not await _click("challenges", "challenges") or not await _click("endless", "playing"):
        return
    if ui.play_mode != "endless":
        _fail("Endless challenge must start from the Dailies menu")
        return
    _caption("Без конца · Непрерывный поток поездов")
    await _route_for(6.7)
    _caption("")
    await _wait(0.4)
    print("CAPTURE_OK: menu, free recovery, interactive lessons, station variation, collection, daily, endless")
    quit(failures)

func _make_caption() -> void:
    var layer := CanvasLayer.new()
    layer.layer = 5
    root.add_child(layer)
    captions = Label.new()
    captions.position = Vector2(18, 1235)
    captions.size = Vector2(684, 39)
    captions.mouse_filter = Control.MOUSE_FILTER_IGNORE
    captions.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    captions.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    captions.add_theme_font_override("font", preload("res://fonts/Manrope.ttf"))
    captions.add_theme_font_size_override("font_size", 22)
    captions.add_theme_color_override("font_color", Color.WHITE)
    var panel := StyleBoxFlat.new()
    panel.bg_color = Color("#202833")
    panel.set_corner_radius_all(13)
    captions.add_theme_stylebox_override("normal", panel)
    layer.add_child(captions)

func _caption(value: String) -> void:
    captions.text = value
    captions.visible = not value.is_empty()

func _wait(seconds: float) -> void:
    for frame in range(ceili(seconds * FPS)):
        await process_frame

func _until_screen(expected: String, seconds: float = 1.5, follow_guide := false) -> bool:
    for frame in range(ceili(seconds * FPS)):
        if ui.mode == expected:
            return true
        # The introductory guide intentionally freezes the simulation while
        # the player is taught J1. Honor the real highlighted switch input
        # instead of bypassing or mutating the tutorial state.
        if follow_guide and ui.mode == "playing" and not ui.board.guide.is_empty():
            var highlight: int = ui.game.SWITCH_IDS.find(ui.board.guide)
            if highlight < 0:
                _fail("Unrecognized first-shift tutorial guide")
                return false
            _key(KEY_1 + highlight)
        await process_frame
    _fail("Expected screen %s, got %s" % [expected, ui.mode])
    return false

func _click(action: String, expected: String) -> bool:
    await _wait(0.15)
    if not ui.buttons.has(action):
        _fail("Missing button %s on %s" % [action, ui.mode])
        return false
    var bounds: Rect2 = ui.buttons[action]
    var position: Vector2 = ui.origin + bounds.get_center()
    for pressed in [true, false]:
        var event := InputEventMouseButton.new()
        event.button_index = MOUSE_BUTTON_LEFT
        event.position = position
        event.global_position = position
        event.pressed = pressed
        root.push_input(event, true)
    return await _until_screen(expected)

func _key(code: Key) -> void:
    for pressed in [true, false]:
        var event := InputEventKey.new()
        event.keycode = code
        event.physical_keycode = code
        event.pressed = pressed
        root.push_input(event, true)

func _complete_lesson(number: int) -> bool:
    await _wait(1.25)
    if number == 7:
        if not await _click("lesson_switch", "brief"):
            return false
        await _wait(1.0)
    elif number == 9:
        if not await _click("lesson_tunnel", "brief"):
            return false
        await _wait(0.85)
        if not await _click("lesson_correct", "brief"):
            return false
        await _wait(0.95)
    if not ui.buttons.has("primary"):
        _fail("Lesson %d has not unlocked its start button" % number)
        return false
    return await _click("primary", "playing")

func _menu_from_playing() -> bool:
    # After a leg, result may legitimately arrive before the following
    # frame; use its actual menu button rather than forcing a screen.
    if ui.mode == "result":
        return await _click("menu", "menu")
    _key(KEY_ESCAPE)
    if not await _until_screen("paused"):
        return false
    return await _click("menu", "menu")

func _route_for(seconds: float) -> void:
    remembered.clear()
    for frame in range(ceili(seconds * FPS)):
        if ui.mode != "playing":
            _fail("Gameplay ended unexpectedly in %s, screen %s" % [ui.play_mode, ui.mode])
            return
        if frame % 4 == 0:
            _route_once()
        await process_frame

func _route_once() -> void:
    var game = ui.game
    if not ui.board.guide.is_empty():
        _key(KEY_1 + game.SWITCH_IDS.find(ui.board.guide))
        return
    var busy := {}
    for train: Dictionary in game.trains:
        var visible: Array = game.destinations(train)
        if visible.size() == 1:
            remembered[train.id] = visible[0]
        if not game.SWITCH_IDS.has(train.to) or busy.has(train.to) or not remembered.has(train.id):
            continue
        busy[train.to] = true
        var target: String = remembered[train.id]
        var desired: int = 0 if game.routes.J2.has(target) else 1
        if train.to != "J1":
            desired = game.routes[train.to].find(target)
        if desired >= 0 and game.switches[train.to] != desired:
            _key(KEY_1 + game.SWITCH_IDS.find(train.to))

func _fail(reason: String) -> void:
    failures += 1
    push_error("CAPTURE_FAIL: " + reason)
    quit(1)
