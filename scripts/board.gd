extends "res://scripts/ink.gd"
const RailGame = preload("res://scripts/rail_game.gd")
var game: RailGame
var angles := {}
var effects: Array[Dictionary] = []
var positions := {}
var paths := {}
var spread := 0.0
var clock := 0.0
var guide := ""

func _init(model: RailGame) -> void:
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    game = model
    game.arrival.connect(_arrival)
    reset()

# Map normalized progress onto a wider diagram without changing simulation time.
func layout(extra: float) -> void:
    spread = extra
    positions = game.positions.duplicate()
    for id in positions:
        positions[id].x = 360 + (positions[id].x - 360) * (1.0 + spread / 300)
    # Keep the terminal tracks diagonal at maximum width.
    for id in ["J2", "J3"]:
        positions[id].y += maxf(0, spread * 0.3 - 115)
    paths = game.make_paths(positions) if spread else game.tracks
    queue_redraw()

func reset() -> void:
    layout(spread)
    effects.clear()
    guide = ""
    for id in game.SWITCH_IDS:
        angles[id] = _direction(id)

func _direction(id: String) -> float:
    return paths[game.outbound(id)].angle(0)

func _arrival(station: String, points: int) -> void:
    effects.append({"station": station, "points": points, "age": 0.0})

func update_board(dt: float) -> void:
    clock += dt
    for id in game.SWITCH_IDS:
        angles[id] = rotate_toward(angles[id], _direction(id), dt * 13.0)
    for fx in effects:
        fx.age += dt
    while not effects.is_empty() and effects.front().age > 0.78:
        effects.pop_front()
    queue_redraw()

func _draw() -> void:
    # Each terminal retains its identity when the points change.
    for source in game.routes:
        for target in game.routes[source]:
            var active: bool = game.outbound(source) == target
            var tint: Color = TINT.get(target, INK)
            var path = paths[target]
            var base: Color = tint if active else tint.lerp(PAPER, 0.54)
            draw_polyline(path.points, base, 18 if active else 13, true)
            if not active:
                draw_line(path.at(45), path.at(67), PAPER, 18, true)
            elif source != "SPAWN":
                var a: Vector2 = path.at(68)
                var end: Vector2 = path.at(80)
                var side := (end-a).orthogonal().normalized() * 7
                stroke([a+side,end,a-side], Color.WHITE, 4)
    for station in game.STATIONS:
        var p: Vector2 = positions[station]
        shape(SYMBOL[station], p, 33, Color.WHITE, INK, 7)
        shape(SYMBOL[station], p, 19, TINT[station])
    var start: Vector2 = positions.SPAWN
    box(Rect2(start - Vector2(40,22), Vector2(80,44)), INK, 20)
    for x in [-15,0,15]:
        disk(start + Vector2(x,0), 4, PAPER)
    for i in range(3):
        var id: String = game.SWITCH_IDS[i]
        var p: Vector2 = positions[id]
        if id == guide:
            var phase := fposmod(clock, 1)
            ring(p, 45 + phase*24, Color(BLUE,1.0-phase), 6)
        disk(p + Vector2(0,5), 46, Color(INK, 0.12))
        disk(p, 43, INK)
        disk(p, 36, Color.WHITE)
        arrow(p, Vector2.from_angle(angles[id]), 19, INK, 7)
        label(str(i+1), p + Vector2(61 if id == "J3" else -61, 0), 25, MUTED, 800)
    for train in game.trains:
        _train(train)
    for fx in effects:
        var p: Vector2 = positions[fx.station]
        var color: Color = GREEN.darkened(0.25) if fx.points else RED
        var fade := clampf((0.78 - fx.age) * 3, 0, 1)
        ring(p, 42 + fx.age * 44, Color(color,fade*0.65), 4)
        label("+%d" % fx.points if fx.points else "Мимо", p - Vector2(0,59+fx.age*30), 28, Color(color,fade), 800)

func _train(train: Dictionary) -> void:
    var path: RailGame.Route = paths[train.to]
    var distance: float = path.length * train.progress
    var p := path.at(distance)
    var angle := path.angle(distance)
    var tint: Color = TINT[train.target]
    draw_set_transform(p, angle)
    if train.kind == "express":
        for y in [-9, 0, 9]:
            stroke([Vector2(-45,y),Vector2(-69 if y == 0 else -59,y)], tint, 4)
    if train.kind == "cargo":
        box(Rect2(-63,-17,27,34), INK, 6, PAPER, 3)
        for x in [-55,-48]:
            draw_line(Vector2(x,-10),Vector2(x,10),tint,4,true)
    box(Rect2(-37,-26,74,52), INK, 14, PAPER, 4)
    box(Rect2(-29,-18,58,36), tint, 8)
    box(Rect2(15,-13,8,26), INK, 4)
    # Destination glyph stays upright, even as the car takes a turn.
    var badge := p - Vector2.from_angle(angle) * 8
    draw_set_transform(Vector2.ZERO)
    shape(SYMBOL[train.target], badge, 11, Color.WHITE, INK, 3)
