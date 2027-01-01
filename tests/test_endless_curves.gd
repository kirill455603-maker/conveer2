extends SceneTree

# Geometry applies to the actual model tracks and the board's wider-layout
# rebuild, not a second approximation used only by the renderer.
const Game = preload("res://scripts/rail_game.gd")
var checks := 0
var failures := 0

func _initialize() -> void:
    run.call_deferred()

func expect(ok: bool, message: String) -> void:
    checks += 1
    if not ok:
        failures += 1
        if failures <= 12:
            push_error(message)

func run() -> void:
    var game := Game.new()
    for seed_value in [0,1,123,128]:
        game.reset_endless(seed_value,20)
        for stretch in [1.0,1.35,2.4]:
            var nodes: Dictionary = game.positions.duplicate(true)
            if stretch != 1.0:
                for id in nodes:
                    nodes[id].x = 360 + (nodes[id].x-360)*stretch
            var tracks: Dictionary = game.tracks if stretch == 1.0 else game.make_paths(nodes)
            verify_geometry(game,nodes,tracks)
    print("ENDLESS CURVES: %d checks, %d failures" % [checks,failures])
    quit(1 if failures else 0)

func verify_geometry(game: Game, nodes: Dictionary, tracks: Dictionary) -> void:
    var edges := []
    for entry: String in game.config.entries:
        edges.append({"key":entry,"source":entry,"target":game.config.entries[entry]})
    for source: String in game.routes:
        for target: String in game.routes[source]:
            edges.append({"key":target,"source":source,"target":target})
    for e in edges:
        var path = tracks[e.key]
        var points: PackedVector2Array = path.points
        expect(points[0] == nodes[e.source] and points[-1] == nodes[e.target],"exact shared endpoints for %s" % e.key)
        expect(path.length > 0 and points.size() >= 2,"positive length %s" % e.key)
        var monotone := true
        var max_turn := 0.0
        for i in range(1,points.size()):
            monotone = monotone and points[i].y < points[i-1].y
            if i+1 < points.size():
                max_turn = maxf(max_turn,absf((points[i]-points[i-1]).angle_to(points[i+1]-points[i])))
        expect(monotone,"every endless edge runs monotonically forward (%s)" % e.key)
        expect(max_turn <= deg_to_rad(7.0),"no sharp sampled bend in %s (%.2f°)" % [e.key,rad_to_deg(max_turn)])
        var analytic_turn := 0.0
        var prev: Vector2 = Vector2.from_angle(path.angle(0.0))
        for i in range(1,65):
            var direction: Vector2 = Vector2.from_angle(path.angle(path.length*i/64.0))
            analytic_turn = maxf(analytic_turn,absf(direction.angle_to(prev)))
            prev = direction
        expect(analytic_turn < deg_to_rad(15.0),"smooth train heading along actual edge %s (%.2f°)" % [e.key,rad_to_deg(analytic_turn)])
        # Nonincident nodes must have unobstructed switch/station glyphs.
        for id: String in nodes:
            if id == e.source or id == e.target:
                continue
            var separation := INF
            for i in range(1,points.size()):
                var nearest: Vector2 = Geometry2D.get_closest_point_to_segment(nodes[id],points[i-1],points[i])
                separation = minf(separation,nearest.distance_to(nodes[id]))
            expect(separation >= (71.0 if id in game.switch_ids() else 44.0),"%s clears unrelated node %s by %.1f" % [e.key,id,separation])
    for e in edges:
        var incoming = tracks[e.key]
        if e.target not in game.routes:
            continue
        for child: String in game.routes[e.target]:
            var outgoing = tracks[child]
            expect(incoming.points[-1] == outgoing.points[0],"%s to %s shares exact centerline seam" % [e.key,child])
            var a: Vector2 = incoming.points[-1]-incoming.points[-2]
            var b: Vector2 = outgoing.points[1]-outgoing.points[0]
            expect(absf(a.angle_to(b)) <= deg_to_rad(7.0),"%s to %s is smooth even before future fork appears" % [e.key,child])
            var heading_a := Vector2.from_angle(incoming.angle(incoming.length))
            var heading_b := Vector2.from_angle(outgoing.angle(0.0))
            expect(absf(heading_a.angle_to(heading_b)) < deg_to_rad(1.0),"%s to %s train heading is continuous at exact boundary" % [e.key,child])
    for i in range(edges.size()):
        for j in range(i+1,edges.size()):
            var a: Dictionary = edges[i]
            var b: Dictionary = edges[j]
            var node := ""
            for id in [a.source,a.target]:
                if id in [b.source,b.target]:
                    node = str(id)
            expect(not _intersects(tracks[a.key].points,tracks[b.key].points, nodes[node] if node != "" else Vector2(INF,INF)),"%s and %s do not cross except at a shared node" % [a.key,b.key])

# For strictly monotone-y polylines, the x difference is piecewise linear.
# Checking every overlapping y-breakpoint detects actual centerline crossings.
func _intersects(a: PackedVector2Array, b: PackedVector2Array, shared: Vector2) -> bool:
    var low := maxf(a[-1].y,b[-1].y)
    var high := minf(a[0].y,b[0].y)
    if low > high:
        return false
    var levels: Array[float] = [low,high]
    for points in [a,b]:
        for point: Vector2 in points:
            if low <= point.y and point.y <= high:
                levels.append(point.y)
    levels.sort()
    var side := 0.0
    for y in levels:
        if is_finite(shared.y) and absf(y-shared.y)<0.00001:
            continue
        var difference := _x_at_y(a,y)-_x_at_y(b,y)
        if absf(difference)<0.000001:
            return true
        if side != 0.0 and signf(difference) != side:
            return true
        side = signf(difference)
    return false

func _x_at_y(points: PackedVector2Array, y: float) -> float:
    var lo := 0
    var hi := points.size()-1
    while hi-lo>1:
        var mid := (lo+hi)>>1
        if points[mid].y>=y:
            lo=mid
        else:
            hi=mid
    var p := points[lo]
    var q := points[hi]
    return lerpf(p.x,q.x,inverse_lerp(p.y,q.y,y))
