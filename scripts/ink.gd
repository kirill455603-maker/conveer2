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
const TINT := {"RED": RED, "BLUE": BLUE, "YELLOW": YELLOW, "GREEN": GREEN}
const SYMBOL := {"RED": "circle", "YELLOW": "triangle", "BLUE": "square", "GREEN": "diamond"}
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
            box(Rect2(p + Vector2(-20,-23),Vector2(40,40)), c, 10)
            box(Rect2(p + Vector2(-14,-14),Vector2(28,15)), PAPER, 4)
            for x in [-10,10]:
                disk(p + Vector2(x,9), 3, PAPER)
                stroke([p + Vector2(x,15),p + Vector2(x*1.6,23)], c, 5)
            stroke([p + Vector2(-13,21),p + Vector2(13,21)],c,3)
