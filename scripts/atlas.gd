extends "res://scripts/ink.gd"
## Illustrated menu. The map extends past the phone edges on wide screens.
const Route = preload("res://scripts/route.gd")
var lines: Array = []
var river: Route
var time := 0.0
var board := false
var district := 0

func _init() -> void:
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    z_index = -1
    river = Route.new([Vector2(-2200,860), Vector2(-820,860), Vector2(-550,1130),
        Vector2(-320,1130),Vector2(-30,840),Vector2(190,840),Vector2(445,585),
        Vector2(445,450),Vector2(765,130),Vector2(765,-65),Vector2(1080,-430)], 100)
    _line(RED, [[-2000,520],[-590,520],[-395,325],[-180,325],[-55,450],[230,450],
        [360,580],[565,580],[780,365],[965,365],[1130,530],[2070,530]], 70, 0.0)
    _line(BLUE, [[110,313],[110,615],[250,755],[512,755],[687,580],[980,580],
        [1170,770],[1400,770],[1580,590],[2200,590]], -64, 10.0)
    _line(GREEN, [[-1800,275],[-665,275],[-490,450],[-490,610],[-385,715],[125,715],
        [520,320],[925,320],[1110,135],[2200,135]], 52, 200.0)
    _line(YELLOW, [[405,830],[405,705],[570,540],[570,415],[810,175],[930,175],
        [1150,395],[1530,395],[1780,645],[2200,645]], 62, 215.0)
    _line(YELLOW, [[-2000,800],[-950,800],[-750,600],[-325,600],[-160,435],[-160,190]], -55, 0.0)
    _line(BLUE, [[-1860,150],[-950,150],[-815,285],[-815,745],[-620,940],[-435,940],[-210,715],[-210,560]], 55, 150.0)

func _line(tint: Color, coords: Array, speed: float, phase: float) -> void:
    var points := PackedVector2Array()
    for c in coords:
        points.append(Vector2(c[0], c[1]))
    lines.append({"path": Route.new(points), "tint": tint, "speed": speed, "phase": phase})

func _draw() -> void:
    if board:
        _landscape()
        return
    draw_polyline(river.points, WATER, 78, true)
    _parks()
    for line in lines:
        draw_polyline(line.path.points, line.tint, 19, true)
    for line in lines:
        var path: Route = line.path
        var distance := fposmod(time * line.speed + line.phase, 565)
        while distance < path.length:
            if distance > 57 and path.length - distance > 57:
                _car(path, distance - 23, line.tint)
                _car(path, distance + 23, line.tint)
            distance += 565
    draw_set_transform(Vector2.ZERO)
    for stop in [[110,313,"square"],[110,450],[110,575],[168,673],[295,755,"circle"],
            [405,755],[580,687,"square"],[300,520,"circle",32],[420,400,"square"],
            [530,580],[570,456,"circle"],[405,830,"triangle"],[665,320,"triangle"],
            [643,502,"circle"],[32,715,"square"],[462,648,"circle"],
            [-160,345],[-490,600,"diamond"],[-510,430],[-210,715],[-210,560,"square"],[-160,190,"circle"],
            [-285,325,"triangle"],[-402,332],[-610,520],[-630,310,"square"],[-435,938,"triangle"],
            [-815,520,"triangle"],[-815,350],[-950,800],[-750,600],[-280,715],[-75,715],
            [810,175,"square"],[815,320],[930,175],[1075,320],[892,580,"triangle"],
            [860,365,"diamond"],[1150,395],[1025,425],[1158,758],[1305,770,"square"],
            [1260,530],[1430,395],[1015,615],[1240,135,"triangle"]]:
        var kind: String = stop[2] if stop.size() > 2 else "circle"
        var r: float = stop[3] if stop.size() > 3 else 21
        shape(kind, Vector2(stop[0],stop[1]), r, Color.WHITE, INK, 8)
    disk(Vector2(300,520), 11, INK)

func _car(path: Route, distance: float, tint: Color) -> void:
    var p := path.at(distance)
    if absf(p.x - 360) > get_viewport_rect().size.x * 0.5 + 60:
        return
    draw_set_transform(p, path.angle(distance))
    box(Rect2(-21,-15,42,30), tint.darkened(0.13), 6, PAPER, 3)
    for x in [-12, -3, 6]:
        box(Rect2(x,-7,6,14), Color.WHITE, 2)

func _parks() -> void:
    for patch in [[15,336,47],[558,762,54],[662,725,28],[212,380,25],
            [-345,512,55],[-128,832,37],[-676,695,72],[-542,195,43],
            [826,742,82],[959,735,33],[1200,255,41],[1115,922,57]]:
        var p := Vector2(patch[0], patch[1])
        var r: float = patch[2]
        disk(p, r, PARK)
        disk(p + Vector2(0.8,-0.36)*r, r*0.68, PARK)
        disk(p + Vector2(-0.2,0.68)*r, r*0.58, PARK)
        for t in [Vector2(-0.4,-0.1),Vector2(0.4,-0.5),Vector2(0.2,0.5)]:
            disk(p + t*r, r*0.15, Color("#bad8b9"))

func _landscape() -> void:
    var pale := WATER.lerp(PAPER, 0.28)
    if district % 2:
        draw_set_transform(Vector2(720,0), 0, Vector2(-1,1))
    draw_polyline(river.points, pale, 94, true)
    if district >= 2:
        _parks()
    if district == 1 or district == 3:
        draw_polyline(lines[0].path.points, pale, 42, true)
