extends "res://scripts/ink.gd"
const RailGame = preload("res://scripts/rail_game.gd")
var game: RailGame
var angles := {}
var last_route := {}
var ripples := {}
var swap_age := 2.0
var effects: Array[Dictionary] = []
var positions := {}
var paths := {}
var spread := 0.0
var clock := 0.0
var guide := ""
var skin := "classic"
## The map has its own camera. HUD, menus and simulation stay at scale 1.
const CAMERA_PIVOT := Vector2(360,650)
const ZOOM_STEP := 0.015
var camera_target := 1.0
var reveal_age := 10.0
var reveal_nodes: Array[String] = []
var prior_nodes: Array[String] = []
const MAIL_POSITION := Vector2(360,435)
var mechanics_seen: Array[String] = []
var mechanic_hint := ""
var mechanic_age := 10.0
const MECHANIC_HINTS := {"express":"Экспресс: быстрее обычного поезда.","cargo":"Грузовой состав: движется медленнее.","spring":"Стрелка 1 возвращается влево после проезда новых поездов.","reserve":"Серия из 5 рейсов возвращает стоп-время.","transfer":"Два знака: один останется после первой стрелки.","mail":"Почтовый рейс: нажми на конверт."}

func _init(model: RailGame) -> void:
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    pivot_offset = CAMERA_PIVOT
    game = model
    game.arrival.connect(_arrival)
    game.map_changed.connect(_remap)
    game.network_expanded.connect(_on_network_expanded)
    reset()

# Map normalized progress onto a wider diagram without changing simulation time.
func layout(extra: float) -> void:
    spread = extra
    positions = game.positions.duplicate()
    for id in positions:
        positions[id].x = 360 + (positions[id].x - 360) * (1.0 + spread / (420.0 if game.is_endless() else 300.0))
    # Keep the terminal tracks diagonal at maximum width.
    if not game.is_endless():
        for id in ["J2", "J3"]:
            positions[id].y += maxf(0, spread * 0.3 - 115)
    paths = game.make_paths(positions) if spread else game.tracks
    queue_redraw()

func _remap() -> void:
    swap_age = 0.0
    layout(spread)
    effects.clear()

func reset() -> void:
    camera_target = 1.0
    scale = Vector2.ONE
    reveal_age = 10.0
    reveal_nodes.clear()
    prior_nodes = _active_nodes()
    layout(spread)
    effects.clear()
    guide = ""
    swap_age = 2.0
    angles.clear()
    last_route.clear()
    ripples.clear()
    mechanics_seen.clear()
    if game.is_endless():
        mechanics_seen.assign(game.endless_mechanics())
    mechanic_hint = ""
    mechanic_age = 10.0
    for id in game.switch_ids():
        angles[id] = _direction(id)
        last_route[id] = game.outbound(id)
        ripples[id] = 1.0

func visible_station_ids() -> Array[String]:
    return game.active_station_ids()

func visible_entry_ids() -> Array[String]:
    return game.active_entry_ids()

func visible_switch_ids() -> Array[String]:
    return game.active_switch_ids()

func visible_track_ids() -> Array[String]:
    return game.active_track_ids()

# Visible paint runs follow routing decisions, not the precomputed graph's
# internal vertices. An unopened fork inherits its single terminal's color
# along both segments; only a real two-way switch splits them into separate
# tracks. The inactive single branch stays continuous and distinguishable by
# its narrower stroke and absence of the selected-route chevron.
func visible_track_runs() -> Array[Dictionary]:
    var runs: Array[Dictionary] = []
    var active_tracks := visible_track_ids()
    var active_switches := visible_switch_ids()
    for source in game.routes:
        # A fixed junction reached by a previous outbound path is already
        # included in that path's run. The first entry, SPAWN, has its own paint.
        if source not in active_switches and source in active_tracks:
            continue
        for target in game.routes[source]:
            if target not in active_tracks:
                continue
            var segments: Array[String] = [target]
            var points: PackedVector2Array = paths[target].points.duplicate()
            var end: String = target
            while end in game.routes and end not in active_switches:
                var exits: Array = game.routes[end].filter(func(id): return id in active_tracks)
                if exits.size() != 1:
                    break
                end = exits[0]
                segments.append(end)
                points.append_array(paths[end].points.slice(1))
            var continuous := segments.size() > 1
            var active: bool = game.outbound(source) == target
            var tint: Color = TINT.get(end, INK)
            runs.append({"source": source, "segments": segments, "points": points,
                "active": active, "tint": tint,
                "color": tint if active or continuous else tint.lerp(PAPER, 0.54),
                "width": 18 if active else 13, "gap": not active and not continuous})
    return runs

func _active_nodes() -> Array[String]:
    var nodes := visible_station_ids()
    nodes.append_array(visible_entry_ids())
    nodes.append_array(visible_switch_ids())
    return nodes

func _on_network_expanded(stage: int) -> void:
    if not game.is_endless():
        return
    var nodes := _active_nodes()
    reveal_nodes.clear()
    for id in nodes:
        if id not in prior_nodes:
            reveal_nodes.append(id)
    prior_nodes = nodes
    reveal_age = 0.0
    # Retain legibility at 320px and room for entrance warning rings.
    # Start at the campaign's safe scale and ease out up to 12% as the map fills.
    camera_target = 1.0 - clampi(stage - 1,0,8) * ZOOM_STEP
    queue_redraw()

func project_point(local_point: Vector2) -> Vector2:
    # Main's button coordinates omit its shared layout origin (board.position).
    # Read the actual CanvasItem transform; never duplicate camera mathematics.
    return get_transform() * local_point - position

func mail_position() -> Vector2:
    return Vector2(360,675) if game.is_endless() else MAIL_POSITION

func hit_rect(center: Vector2, radius: float = 62.0) -> Rect2:
    var projected := project_point(center)
    var half := Vector2.ONE * radius * scale.x
    return Rect2(projected - half, 2.0 * half)

func expansion_hint() -> String:
    if not game.is_endless():
        return ""
    if reveal_age < 2.8 and (reveal_age < 1.4 or mechanic_age >= 4.0):
        if "WEST" in reveal_nodes:
            return "Открыт новый вход слева!"
        if "EAST" in reveal_nodes:
            return "Открыт новый вход справа!"
        return "Открыта новая станция. Сверяй фигуры!"
    return mechanic_hint if mechanic_age < 4.0 else ""

func _direction(id: String) -> float:
    return paths[game.outbound(id)].angle(0)

func _arrival(station: String, points: int) -> void:
    effects.append({"station": station, "points": points, "age": 0.0})

func update_board(dt: float) -> void:
    clock += dt
    swap_age += dt
    reveal_age += dt
    mechanic_age += dt
    if game.is_endless():
        var current: Array[String] = game.endless_mechanics()
        for key in current:
            if key not in mechanics_seen:
                mechanic_hint = MECHANIC_HINTS.get(key, "")
                mechanic_age = 0.0
                break
        mechanics_seen.assign(current)
    if game.is_endless() and not is_equal_approx(scale.x,camera_target):
        var zoom := lerpf(scale.x,camera_target,1.0-exp(-dt*5.0))
        scale = Vector2.ONE * (camera_target if absf(zoom-camera_target) < 0.0001 else zoom)
    for id in game.switch_ids():
        if last_route[id] != game.outbound(id):
            last_route[id] = game.outbound(id)
            ripples[id] = 0.0
        ripples[id] = minf(1.0,ripples[id]+dt*1.9)
        angles[id] = rotate_toward(angles[id], _direction(id), dt * 13.0)
    for fx in effects:
        fx.age += dt
    while not effects.is_empty() and effects.front().age > 0.78:
        effects.pop_front()
    queue_redraw()

func _draw() -> void:
    if game.hold_timer > 0:
        _time_field()
    for entry in visible_entry_ids():
        _entrance(entry)
    # Each terminal retains its identity when the points change.
    for run in visible_track_runs():
        var source: String = run.source
        var path = paths[run.segments[0]]
        draw_polyline(run.points, run.color, run.width, true)
        if run.gap:
            draw_line(path.at(45), path.at(67), PAPER, 18, true)
        elif run.active:
            var a: Vector2 = path.at(68)
            var end: Vector2 = path.at(80)
            var side := (end-a).orthogonal().normalized() * 7
            stroke([a+side,end,a-side], Color.WHITE, 4)
            var t: float = ripples[source]
            if t < 1:
                var spark: Vector2 = path.at(44+(path.length-86)*t)
                disk(spark,14,Color(PAPER,0.28))
                glint(spark,12,PAPER)
    if game.config.linked:
        var a: Vector2 = positions.J2
        var b: Vector2 = positions.J3
        draw_dashed_line(a,b,BLUE,5,14,true,true)
        var mid := (a+b)/2
        disk(mid,25,BLUE)
        arrow(mid+Vector2(0,-8),Vector2.LEFT,11,PAPER,4)
        arrow(mid+Vector2(0,8),Vector2.RIGHT,11,PAPER,4)
    var spring_visible := bool(game.config.spring)
    var spring_active := spring_visible
    if game.is_endless():
        spring_visible = "spring" in game.endless_mechanics()
        spring_active = false
        var leading := -1.0
        for train in game.trains:
            if train.to == "J1" and float(train.progress)>leading:
                leading = float(train.progress)
                spring_active = bool(train.get("spring",false))
    if spring_visible:
        var mark: Vector2 = positions.J1 + (Vector2(84,0) if game.is_endless() else Vector2(0,-79))
        disk(mark,25,BLUE if spring_active else FAINT)
        icon("retry",mark,PAPER if spring_active else MUTED)
    if game.config.tunnel:
        for id in ["J2","J3"]:
            var path = paths[id]
            for f in [0.26,0.74]:
                var p: Vector2 = path.at(path.length*f)
                var normal := Vector2.from_angle(path.angle(path.length*f)).orthogonal()
                stroke([p-normal*25,p+normal*25],INK,11)
                stroke([p-normal*16,p+normal*16],PAPER,4)
    for station in visible_station_ids():
        var p: Vector2 = positions[station]
        var scale_factor := 1.0
        for fx in effects:
            if fx.station == station:
                if fx.points:
                    scale_factor += sin(minf(fx.age*3.4,1.0)*PI)*0.18
                else:
                    p.x += sin(fx.age*49)*maxf(0,1.0-fx.age*3)*11
        if swap_age < 0.8:
            var u := clampf((swap_age-p.x*0.00025)/0.55,0,1)
            p.y += 38*(1-u)*cos(u*PI*2)
            ring(p,41+u*39,Color(TINT[station],1-u),4)
        shape(SYMBOL[station], p, 33*scale_factor, Color.WHITE, INK, 7)
        shape(SYMBOL[station], p, 19*scale_factor, TINT[station])
    # A vertex without a routing choice is ordinary rail, with no dot or
    # other switch marker. Numbering remains stable when new forks appear.
    for id in visible_switch_ids():
        var i: int = game.switch_ids().find(id)
        var p: Vector2 = positions[id]
        if ripples[id] < 1:
            var t: float = ripples[id]
            ring(p,44+30*t,Color(BLUE,1-t),6-4*t)
        if id == guide:
            var phase := fposmod(clock, 1)
            ring(p, 45 + phase*24, Color(BLUE,1.0-phase), 6)
        disk(p + Vector2(0,5), 46, Color(INK, 0.12))
        disk(p, 43, INK)
        disk(p, 36, Color.WHITE)
        arrow(p, Vector2.from_angle(angles[id]), 19, INK, 7)
        var label_x := 61 if id in ["J3","J4","J6"] else -61
        label(str(i+1), p + Vector2(label_x, 0), 25, MUTED, 800)
    if reveal_age < 1.3:
        var t := clampf(reveal_age/1.3,0.0,1.0)
        for id in reveal_nodes:
            var p: Vector2 = positions[id]
            var radius := 43.0 if id in game.station_ids() else 49.0
            ring(p,radius+16.0*t,Color(BLUE,0.65*(1.0-t)),4)
    for train in game.trains:
        _train(train)
    if game.pending_mail() >= 0:
        var mail_pos := mail_position()
        ring(mail_pos,53+4*sin(clock*7),YELLOW,5)
        disk(mail_pos,46,INK)
        envelope(mail_pos,YELLOW)
    for fx in effects:
        var p: Vector2 = positions[fx.station]
        var color: Color = GREEN.darkened(0.25) if fx.points else RED
        var fade := clampf((0.78 - fx.age) * 3, 0, 1)
        ring(p, 42 + fx.age * 44, Color(color,fade*0.65), 4)
        if fx.points:
            for i in range(10):
                var u := minf(1,fx.age*1.5)
                var dir := Vector2.RIGHT.rotated((i+0.25)*TAU/10)
                var radius := 43+(1-pow(1-u,3))*(34+i%3*13)
                var particle := p + dir*radius + Vector2.DOWN*48*u*u
                var tint: Color = TINT[fx.station] if i%2 else YELLOW
                glint(particle,(1-u)*12+1,Color(tint,1-u))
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
    if train.kind == "express":
        for i in range(8):
            var behind := distance-40-i*10
            if behind < 0:
                break
            disk(path.at(behind),14-i,Color(tint,0.36-i*0.04))
    disk(p+Vector2(1,6),30,Color(INK,0.11))
    draw_set_transform(p, angle)
    draw_colored_polygon([Vector2(26,-10),Vector2(69,-21),Vector2(69,21),Vector2(26,10)],Color(YELLOW,0.17))
    carriage(tint, train.kind, skin)
    var badge := p - Vector2.from_angle(angle) * 8
    draw_set_transform(Vector2.ZERO)
    destination_marks(stops,badge,11)
    if train.stamped:
        disk(p+Vector2(25,20),13,YELLOW)
        shape("star",p+Vector2(25,20),9,INK)

func _time_field() -> void:
    var elapsed := RailGame.HOLD_TIME-game.hold_timer
    var intensity := minf(1.0, minf(elapsed*6,game.hold_timer*4))
    var center: Vector2 = positions.J1
    disk(center,690+spread,Color(BLUE,0.09*intensity))
    for i in range(3):
        var t := fposmod(elapsed*0.52+i/3.0,1.0)
        ring(center,50+t*500,Color(BLUE,0.28*(1-t)*intensity),5-3*t)
    for i in range(24):
        var p := Vector2(30+fposmod(i*173,660),285+fposmod(i*79-elapsed*39,700))
        glint(p,5+4*sin(clock*4+i),Color(BLUE,0.55*intensity))
