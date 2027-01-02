extends "res://scripts/city.gd"
## Illustrated menu. The map extends past the phone edges on wide screens.
const Route = preload("res://scripts/route.gd")
var tributary: Route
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
    tributary = Route.new([Vector2(-2000,520),Vector2(-590,520),Vector2(-395,325),
        Vector2(-180,325),Vector2(-55,450),Vector2(230,450),Vector2(360,580),
        Vector2(565,580),Vector2(780,365),Vector2(965,365),Vector2(1130,530),Vector2(2070,530)])

func _draw() -> void:
    if board:
        _landscape()
    else:
        panorama(time,550+time*76)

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
    var pale := WATER.lerp(PAPER, 0.36)
    var half := get_viewport_rect().size.x*0.5
    var block: Color = [Color("#f1efe7"), Color("#f3ecdf"),Color("#ebefe7"),Color("#eceef2")][district%4]
    var span := ceili(half/146.0)+1
    for i in range(-span,span):
        for j in range(6):
            if posmod(i*7+j*3+district,5) < 2:
                continue
            var p := Vector2(360+i*146+10,270+j*123)
            box(Rect2(p,Vector2(124,103)),block,18)
            box(Rect2(p+Vector2(18,20),Vector2(47,60)),PAPER.lerp(block,0.54),8)
    if district % 2:
        draw_set_transform(Vector2(720,0), 0, Vector2(-1,1))
    draw_polyline(river.points, pale, 94, true)
    if district >= 1:
        _parks()
    if district in [1,3,6]:
        draw_polyline(tributary.points, pale, 42, true)

    for i in range(12):
        var d := fposmod(i*113+time*11,1260)
        var p := river.at(2280+d)
        if p.y > 995 or p.y < 285:
            continue
        var dir := Vector2.from_angle(river.angle(2280+d))
        p += dir.orthogonal()*(i%3-1)*20
        stroke([p-dir*12,p+dir*12],Color(Color.WHITE,0.63),4)
    if district in [4,7]:
        for x in range(-span,span):
            var p := Vector2(360+x*178,849)
            draw_arc(p,89,PI,TAU,24,Color("#e6dacf"),12,true)
            draw_line(p+Vector2(89,-92),p+Vector2(89,16),Color("#e6dacf"),18)
        draw_line(Vector2(360-half,756),Vector2(360+half,756),Color("#e6dacf"),13)
