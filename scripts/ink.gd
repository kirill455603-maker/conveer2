extends Control
## Shared vector primitives, in 720-wide design coordinates.
const PAPER := Color("#faf9f4")
const INK := Color("#20262f")
const MUTED := Color("#606971")
const FAINT := Color("#dbdedc")
const WATER := Color("#c0e4ef")
const PARK := Color("#dcebd7")
const RED := Color("#ec4245")
const BLUE := Color("#2583df")
const YELLOW := Color("#ffb51c")
const GREEN := Color("#14ac7c")
const PURPLE := Color("#884fc8")
const ORANGE := Color("#df751d")
const PINK := Color("#d65397")
const TEAL := Color("#137c91")
const TINT := {"RED": RED, "BLUE": BLUE, "YELLOW": YELLOW, "GREEN": GREEN, "PURPLE": PURPLE, "ORANGE": ORANGE, "PINK": PINK, "TEAL": TEAL}
const SYMBOL := {"RED": "circle", "YELLOW": "triangle", "BLUE": "square", "GREEN": "diamond", "PURPLE": "pentagon", "ORANGE": "hexagon", "PINK": "star", "TEAL": "cross"}
const FACE = preload("res://fonts/Manrope.ttf")
var fonts := {}

func face(weight: int) -> FontVariation:
    if not fonts.has(weight):
        var f := FontVariation.new()
        f.base_font = FACE
        f.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): weight}
        fonts[weight] = f
    return fonts[weight]

func label(content: String, p: Vector2, height: int, color: Color = INK, weight: int = 700, max_width: float = 0, align := HORIZONTAL_ALIGNMENT_CENTER) -> void:
    var font := face(weight)
    var width := font.get_string_size(content, HORIZONTAL_ALIGNMENT_LEFT, -1, height).x
    if max_width > 0 and width > max_width:
        height = floori(height * max_width / width)
        width = font.get_string_size(content, HORIZONTAL_ALIGNMENT_LEFT, -1, height).x
    if align == HORIZONTAL_ALIGNMENT_CENTER:
        p.x -= width * 0.5
    elif align == HORIZONTAL_ALIGNMENT_RIGHT:
        p.x -= width
    p.y += (font.get_ascent(height) - font.get_descent(height)) * 0.5
    draw_string(font, p.round(), content, HORIZONTAL_ALIGNMENT_LEFT, -1, height, color)

func box(rect: Rect2, color: Color, radius: int, border: Color = Color.TRANSPARENT, thickness: int = 0) -> void:
    var style := StyleBoxFlat.new()
    style.bg_color = color
    style.set_corner_radius_all(radius)
    if thickness:
        style.set_border_width_all(thickness)
        style.border_color = border
    draw_style_box(style, rect)

func disk(p: Vector2, r: float, color: Color) -> void:
    draw_circle(p, r, color, true, -1, true)

func ring(p: Vector2, r: float, color: Color, width: float = 4) -> void:
    draw_arc(p, r, 0, TAU, 64, color, width, true)

func stroke(points: PackedVector2Array, color: Color, width: float) -> void:
    for i in range(1, points.size()):
        draw_line(points[i-1], points[i], color, width, true)
    for p in points:
        disk(p, width * 0.5, color)

func shape(kind: String, p: Vector2, r: float, fill: Color, outline: Color = INK, width: float = 0) -> void:
    var points := PackedVector2Array()
    match kind:
        "circle":
            disk(p, r, fill)
            if width:
                ring(p, r, outline, width)
            return
        "square":
            for d in [Vector2(-1,-1), Vector2(1,-1), Vector2.ONE, Vector2(-1,1)]:
                points.append(p + d * r * 0.91)
        "diamond":
            for d in [Vector2.UP, Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT]:
                points.append(p + d * r * 1.24)
        "triangle":
            for d in [Vector2(0,-1.15), Vector2(1.12,0.84), Vector2(-1.12,0.84)]:
                points.append(p + d * r)
        "pentagon":
            for i in range(5):
                points.append(p + Vector2.UP.rotated(i * TAU / 5.0) * r * 1.03)
        "hexagon":
            for i in range(6):
                points.append(p + Vector2.RIGHT.rotated(i * TAU / 6.0) * r * 1.04)
        "cross":
            for d in [Vector2(-0.36,-1),Vector2(0.36,-1),Vector2(0.36,-0.36),Vector2(1,-0.36),Vector2(1,0.36),Vector2(0.36,0.36),Vector2(0.36,1),Vector2(-0.36,1),Vector2(-0.36,0.36),Vector2(-1,0.36),Vector2(-1,-0.36),Vector2(-0.36,-0.36)]:
                points.append(p + d * r)
        "star":
            for i in range(10):
                points.append(p + Vector2.UP.rotated(i * PI / 5) * r * (1 if i % 2 == 0 else 0.53))
    draw_colored_polygon(points, fill)
    points.append(points[0])
    stroke(points, outline if width else fill, width if width else 1.5)

func arrow(p: Vector2, direction: Vector2, r: float, color: Color, width: float = 5) -> void:
    var side := direction.orthogonal()
    var end := p + direction * r
    stroke([p - direction * r, end], color, width)
    stroke([p + side * r * 0.86, end, p - side * r * 0.86], color, width)

func icon(kind: String, p: Vector2, c: Color = INK) -> void:
    match kind:
        "play":
            draw_colored_polygon([p + Vector2(-11,-17), p + Vector2(16,0), p + Vector2(-11,17)], c)
        "back":
            arrow(p, Vector2.LEFT, 17, c)
        "pause":
            for x in [-8, 8]:
                box(Rect2(p + Vector2(x - 4,-16), Vector2(8,32)), c, 3)
        "help":
            label("?", p - Vector2(0,1), 43, c, 800)
        "grid":
            for d in [Vector2(-1,-1), Vector2(1,-1), Vector2.ONE, Vector2(-1,1)]:
                box(Rect2(p + d * 10 - Vector2(8,8), Vector2(16,16)), c, 4)
        "sound", "mute":
            draw_colored_polygon([p + Vector2(-20,-8), p + Vector2(-12,-8), p + Vector2(-2,-17),
                p + Vector2(-2,17), p + Vector2(-12,8), p + Vector2(-20,8)], c)
            if kind == "sound":
                for r in [13,21]:
                    draw_arc(p + Vector2(-3,0), r, -0.85, 0.85, 18, c, 4, true)
            else:
                for s in [-7,7]:
                    stroke([p + Vector2(6,s), p + Vector2(20,-s)], c, 4)
        "retry":
            draw_arc(p, 17, -PI * 0.72, PI * 0.94, 40, c, 5, true)
            stroke([p + Vector2(-11,-23),p + Vector2(-12,-10),p + Vector2(1,-10)], c, 5)
        "clock":
            ring(p, 18, c)
            stroke([p + Vector2(0,-10), p, p + Vector2(7,4)], c, 4)
        "lock":
            draw_arc(p + Vector2(0,-3), 9, PI, TAU, 20, c, 4, true)
            box(Rect2(p + Vector2(-14,-4),Vector2(28,21)),c,5)
        "train":
            var window := INK if c == PAPER else PAPER
            box(Rect2(p + Vector2(-20,-23),Vector2(40,40)), c, 10)
            box(Rect2(p + Vector2(-14,-14),Vector2(28,15)), window, 4)
            for x in [-10,10]:
                disk(p + Vector2(x,9), 3, window)
                stroke([p + Vector2(x,15),p + Vector2(x*1.6,23)], c, 5)
            stroke([p + Vector2(-13,21),p + Vector2(13,21)],c,3)

# Shared by the map, the lesson diagrams and the depot preview.
func carriage(tint: Color, kind: String, skin: String) -> void:
    var trim := PAPER
    var shell := INK
    if skin == "amber":
        trim = Color("#ffc44d")
        shell = Color("#663916")
    elif skin == "polar":
        trim = Color("#51efd7")
        shell = Color("#292353")
    elif skin == "jade":
        trim = Color("#abe4b7")
        shell = Color("#184c3a")
    elif skin == "cobalt":
        trim = Color("#cce8ff")
        shell = Color("#163f78")
    elif skin == "sunset":
        trim = Color("#ffd5a1")
        shell = Color("#713452")
    elif skin == "comet":
        trim = Color("#ffdf77")
        shell = Color("#302244")
    if kind == "express":
        for y in [-9, 0, 9]:
            stroke([Vector2(-45,y),Vector2(-69 if y == 0 else -59,y)], tint, 4)
    if kind == "cargo":
        box(Rect2(-63,-17,27,34), shell, 6, trim, 3)
        for x in [-55,-48]:
            draw_line(Vector2(x,-10),Vector2(x,10),tint,4,true)
    box(Rect2(-37,-26,74,52), shell, 14, trim, 4)
    box(Rect2(-29,-18,58,36), tint, 8)
    box(Rect2(15,-13,8,26), shell, 4)
    if skin == "polar":
        for y in [-10,10]:
            disk(Vector2(28,y),3,trim)
        for x in [-30,-25]:
            stroke([Vector2(x,12),Vector2(x+4,0),Vector2(x,-12)],trim,2)
    elif skin == "amber":
        for y in [-14,14]:
            stroke([Vector2(-22,y),Vector2(13,y)],trim,3)

    elif skin == "jade":
        # Art stays on the boiler's rim, away from the destination sign.
        for x in [-23, 1, 21]:
            shape("diamond",Vector2(x,-17),5,trim)
            shape("diamond",Vector2(x,17),5,trim)
    elif skin == "cobalt":
        for x in [-26, -16, 5, 15]:
            stroke([Vector2(x,-18), Vector2(x+7,-12)],trim,4)
            stroke([Vector2(x,18), Vector2(x+7,12)],trim,4)
    elif skin == "sunset":
        for y in [-16,16]:
            stroke([Vector2(-28,y),Vector2(-13,y*0.68),Vector2(3,y),Vector2(19,y*0.68)],trim,3.5)
    elif skin == "comet":
        for y in [-16,16]:
            stroke([Vector2(-31,y),Vector2(-9,y)],trim,3)
            shape("star",Vector2(9,y),7,trim)

func destination_marks(stops: Array, p: Vector2, radius: float) -> void:
    if stops.is_empty():
        label("?",p,29,PAPER,800)
    elif stops.size() == 1:
        var key: String = stops[0]
        shape(SYMBOL[key],p,radius,PAPER if radius <= 11 else TINT[key],INK,3)
    else:
        for i in range(2):
            var key: String = stops[i]
            var at := p + Vector2((i*2-1)*13,0)
            shape(SYMBOL[key],at,10,TINT[key],PAPER,3)
            shape(SYMBOL[key],at,11,Color.TRANSPARENT,INK,2)

func envelope(p: Vector2, c: Color) -> void:
    box(Rect2(p-Vector2(22,16),Vector2(44,32)),Color.TRANSPARENT,5,c,4)
    stroke([p+Vector2(-20,-13),p+Vector2(0,2),p+Vector2(20,-13)],c,4)

func glint(p: Vector2, radius: float, color: Color) -> void:
    var points := PackedVector2Array()
    for i in range(8):
        points.append(p + Vector2.UP.rotated(i*PI/4) * radius * (1.0 if i%2 == 0 else 0.26))
    draw_colored_polygon(points,color)

func heart(p: Vector2, r: float, color: Color) -> void:
    for side in [-1,1]:
        disk(p+Vector2(side*0.43,-0.26)*r,0.57*r,color)
    draw_colored_polygon([p+Vector2(-0.88,0.07)*r,p+Vector2(0,-0.38)*r,
        p+Vector2(0.88,0.07)*r,p+Vector2(0,0.99)*r],color)

# The stop bar and arrow distinguish the two aspects independently of hue.
func traffic_light(p: Vector2, green: bool, phase: float) -> void:
    var active := GREEN if green else RED
    var lamp := p + Vector2(0,22 if green else -22)
    disk(lamp,34+8*phase,Color(active,0.32*(1-phase)))
    box(Rect2(p-Vector2(32,53),Vector2(64,106)),INK,30,PAPER,4)
    for sign in [-1,1]:
        var center := p + Vector2(0,22*sign)
        disk(center,19,active if center == lamp else Color("#475365"))
    if green:
        arrow(lamp,Vector2.UP,10,Color.WHITE,4)
    else:
        stroke([lamp-Vector2(10,0),lamp+Vector2(10,0)],Color.WHITE,5)

func counter_car() -> void:
    carriage(YELLOW,"local","classic")
    for x in [-17,-4]:
        stroke([Vector2(x-3,-9),Vector2(x+5,0),Vector2(x-3,9)],INK,5)
