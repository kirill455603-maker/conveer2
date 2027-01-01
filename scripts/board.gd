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
var skin := "classic"
const MAIL_POSITION := Vector2(360,435)

func _init(model: RailGame) -> void:
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    game = model
    game.arrival.connect(_arrival)
    game.map_changed.connect(_remap)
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

func _remap() -> void:
    layout(spread)
    effects.clear()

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
    for entry in game.config.entries:
        _entrance(entry)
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
            else:
                var a: Vector2 = path.at(68)
                var end: Vector2 = path.at(80)
                var side := (end-a).orthogonal().normalized() * 7
                stroke([a+side,end,a-side], Color.WHITE, 4)
    if game.config.linked:
        var a: Vector2 = positions.J2
        var b: Vector2 = positions.J3
        draw_dashed_line(a,b,BLUE,5,14,true,true)
        var mid := (a+b)/2
        disk(mid,25,BLUE)
        arrow(mid+Vector2(0,-8),Vector2.LEFT,11,PAPER,4)
        arrow(mid+Vector2(0,8),Vector2.RIGHT,11,PAPER,4)
    if game.config.spring:
        var mark: Vector2 = positions.J1 + Vector2(0,-79)
        disk(mark,25,BLUE)
        icon("retry",mark,PAPER)
    if game.config.tunnel:
        for id in ["J2","J3"]:
            var path = paths[id]
            for f in [0.26,0.74]:
                var p: Vector2 = path.at(path.length*f)
                var normal := Vector2.from_angle(path.angle(path.length*f)).orthogonal()
                stroke([p-normal*25,p+normal*25],INK,11)
                stroke([p-normal*16,p+normal*16],PAPER,4)
    for station in game.STATIONS:
        var p: Vector2 = positions[station]
        shape(SYMBOL[station], p, 33, Color.WHITE, INK, 7)
        shape(SYMBOL[station], p, 19, TINT[station])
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
    if game.pending_mail() >= 0:
        ring(MAIL_POSITION,53+4*sin(clock*7),YELLOW,5)
        disk(MAIL_POSITION,46,INK)
        envelope(MAIL_POSITION,YELLOW)
    for fx in effects:
        var p: Vector2 = positions[fx.station]
        var color: Color = GREEN.darkened(0.25) if fx.points else RED
        var fade := clampf((0.78 - fx.age) * 3, 0, 1)
        ring(p, 42 + fx.age * 44, Color(color,fade*0.65), 4)
        label("+%d" % fx.points if fx.points else "Мимо", p - Vector2(0,59+fx.age*30), 28, Color(color,fade), 800)

# The ripple, filling rim and moving arrows share the simulation clock:
# pause and stop-time freeze the departure signal as well as the trains.
func _entrance(entry: String) -> void:
    var path: RailGame.Route = paths[entry]
    var start: Vector2 = positions[entry]
    var active := entry == game.warning_entry()
    var stops := game.preview(game.next_spawn) if active else []
    var color: Color = TINT[stops[0]] if stops.size() == 1 else BLUE
    var line := INK if active else MUTED
    draw_polyline(path.points,line,16 if active else 11,true)
    if not active:
        disk(start,27,INK)
        arrow(start,Vector2.from_angle(path.angle(0)),13,PAPER,5)
        return
    var progress := 1.0 - game.next_arrival_in()/RailGame.WARNING_TIME
    var phase := fposmod(progress*3.0,1.0)
    ring(start,46+phase*18,Color(color,(1.0-phase)*0.8),6)
    disk(start,40,PAPER)
    ring(start,39,INK,5)
    draw_arc(start,45,-PI/2,-PI/2+TAU*progress,64,color,7,true)
    destination_marks(stops,start,22)
    var room := path.length-122.0
    for i in range(2):
        var distance := 62.0 + room * (i+phase)*0.5
        var p := path.at(distance)
        var dir := Vector2.from_angle(path.angle(distance))
        var side := dir.orthogonal()*7
        stroke([p+side,p+dir*9,p-side],PAPER,4)

func _train(train: Dictionary) -> void:
    var path: RailGame.Route = paths[game.edge(train)]
    var distance: float = path.length * train.progress
    var p := path.at(distance)
    var angle := path.angle(distance)
    var stops := game.destinations(train)
    var tint: Color = TINT[train.target] if stops.size() == 1 else MUTED
    draw_set_transform(p, angle)
    carriage(tint, train.kind, skin)
    var badge := p - Vector2.from_angle(angle) * 8
    draw_set_transform(Vector2.ZERO)
    destination_marks(stops,badge,11)
    if train.stamped:
        disk(p+Vector2(25,20),13,YELLOW)
        shape("star",p+Vector2(25,20),9,INK)
