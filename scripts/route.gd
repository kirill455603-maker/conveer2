extends RefCounted
## Rounded schematic polyline. Motion and drawing use the same distance scale.
var points := PackedVector2Array()
var lengths := PackedFloat32Array()
var length: float = 0.0

func _init(corners: PackedVector2Array, radius: float = 32.0) -> void:
    _append(corners[0])
    for i in range(1, corners.size() - 1):
        var p := corners[i]
        var inset := minf(radius, minf(p.distance_to(corners[i-1]), p.distance_to(corners[i+1])) * 0.48)
        var a := p.move_toward(corners[i-1], inset)
        var b := p.move_toward(corners[i+1], inset)
        for j in range(13):
            var t := j / 12.0
            _append(a.lerp(p, t).lerp(p.lerp(b, t), t))
    _append(corners[-1])

func _append(point: Vector2) -> void:
    if not points.is_empty():
        length += points[-1].distance_to(point)
    points.append(point)
    lengths.append(length)

func at(distance: float) -> Vector2:
    var d := clampf(distance, 0, length)
    var i := clampi(lengths.bsearch(d), 1, points.size() - 1)
    return points[i-1].lerp(points[i], inverse_lerp(lengths[i-1], lengths[i], d))

func angle(distance: float) -> float:
    return (at(distance + 14) - at(distance - 14)).angle()
