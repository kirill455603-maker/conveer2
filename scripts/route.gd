extends RefCounted
## Rounded schematic polyline. Motion and drawing use the same distance scale.
var points := PackedVector2Array()
var lengths := PackedFloat32Array()
var length: float = 0.0
# Monotone cubic with vertical control handles, used only by the continuous
# network. The curve matches the upward tangent at every prebuilt junction.
const SMOOTH_HANDLE := 0.70
var _curve_delta := Vector2.ZERO
var _curve_samples: int = 0

func _init(corners: PackedVector2Array, radius: float = 32.0, smooth_endpoints: bool = false) -> void:
    if smooth_endpoints:
        _append_smooth(corners[0],corners[-1])
        return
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

# x follows smoothstep; y follows cubic Bézier controls [0,h,1-h,1].
# For 0<h<1 the vertical derivative is always positive. This produces a
# single forward-running S curve, with identical vertical entry/exit tangent
# and without remapping a fixed junction when a later branch is revealed.
func _append_smooth(a: Vector2,b: Vector2) -> void:
    _curve_delta = b-a
    var ratio := absf(_curve_delta.x) / maxf(1.0,absf(_curve_delta.y))
    _curve_samples = maxi(64,ceili(ratio*100.0))
    _append(a)
    for i in range(1,_curve_samples):
        var t := float(i)/_curve_samples
        var u := 1.0-t
        var x := t*t*(3.0-2.0*t)
        var y := 3.0*SMOOTH_HANDLE*u*u*t + 3.0*(1.0-SMOOTH_HANDLE)*u*t*t + t*t*t
        _append(a+Vector2(_curve_delta.x*x,_curve_delta.y*y))
    _append(b)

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
    if _curve_samples > 0:
        if distance <= 0.0 or distance >= length:
            return Vector2(0,_curve_delta.y).angle()
        # Same sampled arc-length map used by at(). Analytic derivative avoids
        # a discrete heading snap when a train crosses a fixed seam.
        var i := clampi(lengths.bsearch(distance),1,points.size()-1)
        var fraction := inverse_lerp(lengths[i-1],lengths[i],distance)
        var t := clampf((i-1+fraction)/_curve_samples,0.0,1.0)
        var u := 1.0-t
        var dx := 6.0*t*u*_curve_delta.x
        var dy := 3.0*(SMOOTH_HANDLE*(u*u+t*t)+2.0*(1.0-2.0*SMOOTH_HANDLE)*u*t)*_curve_delta.y
        return Vector2(dx,dy).angle()
    return (at(distance + 14) - at(distance - 14)).angle()
