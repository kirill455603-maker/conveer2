extends RefCounted
## Pure simulation; independent of the scene tree and rendering.
signal map_changed
signal network_expanded(stage: int)
signal arrival(station: String, points: int)

const HOLD_TIME := 2.4
const LevelData = preload("res://scripts/levels.gd")
const Route = preload("res://scripts/route.gd")
const STATIONS = LevelData.STATIONS
const SWITCH_IDS: Array[String] = ["J1", "J2", "J3"]
const WARNING_TIME := 1.6
const SIGNAL_WINDOW := 2.8
const COUNTER_TIME := 2.25
const CONVOY_GAP := 0.95
const MIN_GAP := 1.25
const ENDLESS_LOOKAHEAD := 12
const ENDLESS_MAX_STAGE := 8
const ENDLESS_TRAINS_PER_STAGE := 12
# Reveal each extension on the last departure of the previous network. The
# next scheduled train is then >=WARNING_TIME away; no hidden targets in queue.
const NETWORK_THRESHOLDS := [8, 16, 24, 40, 56, 72, 88, 104]
# Mechanics are introduced gradually, only after completion of their campaign lesson.
const ENDLESS_MECHANICS := {
    "express": [2,3], "cargo": [3,5], "spring": [4,7],
    "reserve": [5,11], "transfer": [6,15], "mail": [7,17]
}

# Incoming lines are keyed by origin. Outbound tracks are keyed by destination.
var positions: Dictionary
var routes: Dictionary
var tracks: Dictionary

var level_number: int = 1
var config: Dictionary = {}
var wave: Array[Dictionary] = []
var trains: Array[Dictionary] = []
var switches: Dictionary = {"J1": 0, "J2": 0, "J3": 0}
var next_spawn: int = 0
var processed: int = 0
var delivered: int = 0
var mistakes: int = 0
var score: int = 0
var combo: int = 0
var best_combo: int = 0
var elapsed: float = 0.0
var hold_timer: float = 0.0
var holds: int = 0
var lives: int = 1
var finished: bool = false
var won: bool = false
var swapped := false
var green := false
var oncoming: Array[Dictionary] = []
var signal_notice := ""
var notice_until := 0.0
var _announced := -1
var mail_count := 0
var charge_until := 0.0
var revived := false
var fatal_id := -1
var failure_reason: String = ""
var fatal_target: String = ""
# Only endless uses a rolling lookahead; live train ids remain absolute.
var _wave_offset := 0
var _network_stage := 1
var _endless_rng := RandomNumberGenerator.new()
var _endless_bag: Array[String] = []
var _endless_last_target := ""
var _endless_at := 0.0
var _endless_crossings := {}
var _visible_stations: Array[String] = []
var _visible_entries: Array[String] = []
var _visible_switches: Array[String] = []
var _visible_tracks: Array[String] = []

func _build_tracks(order: Array) -> void:
    if is_endless():
        _build_endless_tracks(order)
        return
    var layout: Array = (LevelData.SIGNAL_MAPS if config.signals else LevelData.MAPS)[config.map]
    positions = {"J1":layout[0], "J2":layout[1], "J3":layout[2]}
    positions.SPAWN = Vector2(positions.J1.x, 966)
    positions.WEST = Vector2(79, 912)
    positions.EAST = Vector2(641, 912)
    routes = {"J1": ["J2", "J3"], "J2": order.slice(0, 2), "J3": order.slice(2)}
    for i in range(order.size()):
        positions[order[i]] = Vector2(90 + i * 180, layout[3][i])
    tracks = make_paths(positions)

# Each pair starts as a continuous line with a fixed, invisible junction. The
# second terminal is revealed later without rebuilding or moving existing rails.
func _build_endless_tracks(order: Array) -> void:
    positions = {
        "J1": Vector2(360,805), "J2": Vector2(180,660), "J3": Vector2(540,660),
        "SPAWN": Vector2(360,966), "WEST": Vector2(79,912), "EAST": Vector2(641,912)
    }
    routes = {"J1":["J2","J3"], "J2":["J4","J5"], "J3":["J6","J7"]}
    for i in range(4):
        var pair := "J%d" % (4+i)
        positions[pair] = Vector2(90+180*i,515)
        positions[order[i]] = Vector2(60+180*i,310)
        positions[order[i+4]] = Vector2(mini(660,130+180*i),390)
        routes[pair] = [order[i],order[i+4]]
    tracks = make_paths(positions)

# Preview the existing exchange boundary, without changing simulation or
# timetable. A missed train is also processed; elapsed time is not the count.
func swap_warning_remaining() -> int:
    if is_endless() or not config.get("swap",false) or swapped or finished or processed < LevelData.SWAP_AFTER - 3:
        return -1
    return maxi(0, LevelData.SWAP_AFTER-processed)

func swap_warning_pairs() -> Array:
    if swap_warning_remaining() < 0:
        return []
    var order: Array = config.order
    return [[order[0],order[3]],[order[1],order[2]]]

func station_ids() -> Array[String]:
    var ids: Array[String] = []
    ids.assign(config.order)
    return ids

func switch_ids() -> Array[String]:
    var ids: Array[String] = []
    ids.assign(routes.keys())
    return ids

func _route_to_target(id: String, target: String) -> Array[String]:
    var result: Array[String] = []
    if id == target:
        result.append(id)
        return result
    if not routes.has(id):
        return result
    for child: String in routes[id]:
        result = _route_to_target(child,target)
        if not result.is_empty():
            result.push_front(id)
            return result
    return result

# The immediate outgoing track which leads to a station in the current network.
func child_for_target(id: String, target: String) -> String:
    if is_endless() and target not in _visible_stations:
        return ""
    var path := _route_to_target(id,target)
    return path[1] if path.size() >= 2 else ""

func edge(train: Dictionary) -> String:
    return train.from if config.entries.has(train.from) else train.to

func make_paths(nodes: Dictionary) -> Dictionary:
    var paths := {}
    if is_endless():
        # Each endpoint is fixed at the actual junction position and has a
        # shared vertical tangent, including the entrance. A hidden fork is
        # just a smooth rail until its second destination becomes available.
        for entry in config.entries:
            paths[entry] = Route.new([nodes[entry],nodes[config.entries[entry]]],0.0,true)
        for id in switch_ids():
            for target in routes[id]:
                paths[target] = Route.new([nodes[id],nodes[target]],0.0,true)
        return paths
    for entry in config.entries:
        var a: Vector2 = nodes[entry]
        var b: Vector2 = nodes[config.entries[entry]]
        if entry == "SPAWN":
            paths[entry] = Route.new([a,b])
        else:
            var inset := minf(absf(b.x-a.x),a.y-b.y)
            var diagonal := Vector2(signf(b.x-a.x),-1)*inset
            var bend := a.lerp(Vector2(a.x,b.y),0.58) if config.direct else b - diagonal
            paths[entry] = Route.new([a,bend,b],44)
    for id in switch_ids():
        var a: Vector2 = nodes[id]
        for target in routes[id]:
            var b: Vector2 = nodes[target]
            var dx := absf(b.x - a.x)
            var dy := a.y - b.y
            if dx > dy + 8:
                var diagonal := Vector2(signf(b.x - a.x), -1) * dy * 0.5
                paths[target] = Route.new([a, a + diagonal, b - diagonal, b])
            elif dy > dx + 8:
                paths[target] = Route.new([a, Vector2(b.x, a.y - dx), b])
            else:
                paths[target] = Route.new([a, b])
    return paths

func outbound(id: String) -> String:
    return routes[id][switches.get(id, 0)]

func _init(number: int = 1) -> void:
    reset(number)

func reset(number: int) -> void:
    reset_challenge(LevelData.build(number))

# Campaign and both challenge modes share one simulation, including safe timetable spacing.
func reset_challenge(layout: Dictionary) -> void:
    _wave_offset = 0
    _network_stage = 1
    _endless_bag.clear()
    _endless_last_target = ""
    _endless_at = 0.0
    _endless_crossings.clear()
    config = layout.duplicate(true)
    level_number = config.number
    _build_tracks(config["order"])
    wave = config["wave"].duplicate(true)
    if not is_endless():
        _space_arrivals()
    trains.clear()
    switches.clear()
    for id in switch_ids():
        switches[id] = 0
    if config.linked:
        switches.J3 = 1
    swapped = false
    _reset_signals()
    mail_count = 0
    charge_until = 0.0
    next_spawn = 0
    processed = 0
    delivered = 0
    mistakes = 0
    score = 0
    combo = 0
    best_combo = 0
    elapsed = 0.0
    hold_timer = 0.0
    holds = int(config["holds"])
    lives = int(config["lives"])
    finished = false
    won = false
    revived = false
    fatal_id = -1
    failure_reason = ""
    fatal_target = ""
    if is_endless():
        _endless_rng.seed = int(config.seed)
        _reveal_endless_network()
        _refill_endless()

func reset_endless(seed_value: int, completed_campaign: int = LevelData.MAX_LEVELS) -> void:
    reset_challenge(LevelData.build_endless(seed_value, completed_campaign))

func is_endless() -> bool:
    return config.get("continuous", false)

func network_stage() -> int:
    return _network_stage if is_endless() else NETWORK_THRESHOLDS.size()+1

# Recompute the revealed tree only at expansion boundaries. Views stay detached
# and a one-exit node has no switch control until its second route appears.
func _reveal_endless_network() -> void:
    var count := mini(4,_network_stage+1) + maxi(0,_network_stage-5)
    _visible_stations.assign(config.order.slice(0,count))
    _visible_entries.assign(["SPAWN"])
    if _network_stage >= 4:
        _visible_entries.append("WEST")
    if _network_stage >= 5:
        _visible_entries.append("EAST")
    _visible_tracks.assign(_visible_entries)
    for station in _visible_stations:
        var path := _route_to_target("J1",station)
        for id in path.slice(1):
            if id not in _visible_tracks:
                _visible_tracks.append(id)
    _visible_switches.clear()
    for id in switch_ids():
        var visible_children := 0
        for child in routes[id]:
            if child in _visible_tracks:
                visible_children += 1
        if visible_children >= 2:
            _visible_switches.append(id)

func active_station_ids() -> Array[String]:
    return _visible_stations.duplicate() if is_endless() else STATIONS.duplicate()

func active_entry_ids() -> Array[String]:
    if is_endless():
        return _visible_entries.duplicate()
    var result: Array[String] = []
    result.assign(config.entries.keys())
    return result

func active_switch_ids() -> Array[String]:
    return _visible_switches.duplicate() if is_endless() else SWITCH_IDS.duplicate()

func active_track_ids() -> Array[String]:
    if is_endless():
        return _visible_tracks.duplicate()
    var result: Array[String] = []
    result.assign(tracks.keys())
    return result

func preview_count() -> int:
    return wave.size() - next_spawn

func spawned_count() -> int:
    return _wave_offset + next_spawn

func _endless_stage(ordinal: int) -> int:
    @warning_ignore("integer_division")
    return mini(ENDLESS_MAX_STAGE, 1 + maxi(0, ordinal) / ENDLESS_TRAINS_PER_STAGE)

func difficulty_stage() -> int:
    return _endless_stage(spawned_count()-1) if is_endless() else 1

func _endless_mechanics_at(tier: int) -> Array[String]:
    var result: Array[String] = []
    for key: String in ENDLESS_MECHANICS:
        var rule: Array = ENDLESS_MECHANICS[key]
        if tier >= rule[0] and int(config.get("campaign_completed",0)) >= rule[1]:
            result.append(key)
    return result

func endless_mechanics() -> Array[String]:
    return _endless_mechanics_at(_endless_stage(spawned_count())) if is_endless() else []

func _transfer_pair(target: String) -> Array[String]:
    var branch := child_for_target("J1",target)
    var pair: Array[String] = []
    # The actual target is kept in stable map order with one valid alternative
    # beneath the same first fork. No internal node ever becomes a train icon.
    for candidate in _visible_stations:
        if candidate != target and child_for_target("J1",candidate) == branch:
            pair.assign([target,candidate])
            if _visible_stations.find(target) > _visible_stations.find(candidate):
                pair.reverse()
            return pair
    pair.append(target)
    return pair

# Preserve departure/decision spacing across the whole run, including at the
# station end of an edge: two trains of different speeds must not catch up.
func _append_endless() -> void:
    var ordinal := _wave_offset + wave.size()
    var stage := _endless_stage(ordinal)
    var mechanics := _endless_mechanics_at(stage)
    if _endless_bag.is_empty():
        _endless_bag = active_station_ids()
    var pick := _endless_rng.randi_range(0, _endless_bag.size()-1)
    if _endless_bag[pick] == _endless_last_target and _endless_bag.size() > 1:
        pick = (pick + 1) % _endless_bag.size()
    var target := _endless_bag.pop_at(pick) as String
    _endless_last_target = target
    var kind := "local"
    if "express" in mechanics and ordinal % (6 if stage < 5 else 4) == 2:
        kind = "express"
    elif "cargo" in mechanics and ordinal % 5 == 1:
        kind = "cargo"
    var speed := 154.0 + (stage - 1) * 7.0
    if kind == "express":
        speed += 43.0
    elif kind == "cargo":
        speed -= 25.0
    var branch := child_for_target("J1",target)
    var dual := "transfer" in mechanics and ordinal % 4 == 0
    var entry := "SPAWN"
    if not dual and ordinal % (4 if stage == 1 else 3) != 0:
        var side := "WEST" if branch == "J2" else "EAST"
        if side in _visible_entries:
            entry = side
    var travel: float = tracks[entry].length / speed
    var timings := {"entry_"+entry: 0.0}
    var path := _route_to_target(config.entries[entry],target)
    for i in range(path.size()):
        var node := path[i]
        timings[node] = travel
        if i+1 < path.size():
            travel += tracks[path[i+1]].length / speed
    var interval := 3.8 - 0.23 * (stage - 1)
    var departure := 1.1 if ordinal == 0 else _endless_at + interval
    for node in timings:
        if _endless_crossings.has(node):
            departure = maxf(departure, float(_endless_crossings[node]) + MIN_GAP - float(timings[node]))
    _endless_at = departure
    for node in timings:
        _endless_crossings[node] = departure + float(timings[node])
    wave.append({
        "at": departure, "target": target, "speed": speed, "kind": kind,
        "transfer": dual, "entry": entry, "spring": "spring" in mechanics,
        "mail": "mail" in mechanics and ordinal % 5 == 3
    })

func _refill_endless() -> void:
    # Compact consumed entries rather than accumulating play-history forever.
    # No active train relies on the wave index; endless cannot revive a dead run.
    if next_spawn > 0:
        _wave_offset += next_spawn
        wave = wave.slice(next_spawn)
        next_spawn = 0
    var previous_stage := _network_stage
    while _network_stage <= NETWORK_THRESHOLDS.size() and _wave_offset >= NETWORK_THRESHOLDS[_network_stage-1]:
        _network_stage += 1
        _endless_bag.clear()
    if _network_stage != previous_stage:
        _reveal_endless_network()
    # Do not generate any train into an unrevealed network. The previous
    # timetable can shorten near the extension; its next departure never vanishes.
    while wave.size() < ENDLESS_LOOKAHEAD:
        if _network_stage <= NETWORK_THRESHOLDS.size() and _wave_offset + wave.size() >= NETWORK_THRESHOLDS[_network_stage-1]:
            break
        _append_endless()
    if _network_stage != previous_stage:
        network_expanded.emit(_network_stage)

# Protect decision time at each physical fork, accounting for the actual
# approach, speed, bypasses, linked points and second-half platform swap.
func _space_arrivals() -> void:
    var last := {}
    var delay := 0.0
    for i in range(wave.size()):
        var spec := wave[i]
        var left: bool = spec.target in routes.J2
        if config.swap and i >= LevelData.SWAP_AFTER:
            left = not left
        var branch := "J2" if left else "J3"
        var travel: float = tracks[spec.entry].length / spec.speed
        var crossings := {}
        if config.entries[spec.entry] == "J1":
            crossings.J1 = travel
            travel += tracks[branch].length / spec.speed
        crossings["pair" if config.linked else branch] = travel
        for id in crossings:
            if last.has(id):
                delay = maxf(delay, last[id] + MIN_GAP - spec.at - crossings[id])
        if spec.get("counter",0) > 0:
            # Keep the entrance clear before a train starts out in reverse.
            var fork: String = config.entries[spec.entry]
            if last.has(fork):
                delay = maxf(delay, last[fork] + 0.65 + WARNING_TIME - spec.at)
        spec.at += delay
        for id in crossings:
            last[id] = spec.at + crossings[id]
        last[branch] = spec.at + travel

func warning_entry() -> String:
    if next_spawn == wave.size() or next_arrival_in() > WARNING_TIME:
        return ""
    return wave[next_spawn].entry

func _reset_signals() -> void:
    _announced = -1
    green = false
    oncoming.clear()
    signal_notice = ""
    notice_until = 0.0

func signal_entry() -> String:
    if next_spawn >= wave.size() or not wave[next_spawn].get("gated",false):
        return ""
    return warning_entry()

func toggle_signal() -> bool:
    if finished or signal_entry().is_empty():
        return false
    green = not green
    return true

func clear_at() -> float:
    var spec := wave[next_spawn]
    var count: int = spec.counter
    return spec.at if count == 0 else spec.at - WARNING_TIME + COUNTER_TIME + (count-1)*CONVOY_GAP

func signal_time_left() -> float:
    return maxf(0, clear_at() + SIGNAL_WINDOW - elapsed) if signal_entry() != "" else 0.0

func _update_signals() -> void:
    var entry := signal_entry()
    if entry != "" and _announced != next_spawn:
        _announced = next_spawn
        green = config.auto
        var spec := wave[next_spawn]
        for i in range(spec.counter):
            oncoming.append({"entry":entry, "at":spec.at - WARNING_TIME + i*CONVOY_GAP, "progress":1.0})
    for other in oncoming:
        other.progress = 1.0 - (elapsed - other.at) / COUNTER_TIME
    while not oncoming.is_empty() and oncoming.front().progress <= 0.0:
        oncoming.pop_front()

# Only future departures slide with a held signal. Trains already on the
# board keep moving. A missed slot counts once, like a wrong destination.
func _dispatch_signal(spec: Dictionary) -> bool:
    if not green and signal_time_left() > 0:
        return false
    var delay: float = elapsed - spec.at
    if not green:
        processed += 1
        _miss(next_spawn, spec.target, spec.entry, "Истекло время на светофоре.")
        signal_notice = "Рейс пропущен. Дай зелёный вовремя!"
        notice_until = elapsed + 1.6
        next_spawn += 1
    else:
        spec.fast_signal = config.bonus and elapsed - clear_at() <= 1.0
    for i in range(next_spawn,wave.size()):
        wave[i].at += delay
    return green

func _miss(id: int, target: String, station: String, reason: String) -> void:
    mistakes += 1
    arrival.emit(station,0)
    combo = 0
    if mistakes >= lives:
        fatal_id = id
        fatal_target = target
        _fail(reason)

func toggle_switch(id: String) -> void:
    if finished or not switches.has(id) or (is_endless() and id not in active_switch_ids()):
        return
    switches[id] = 1 - int(switches[id])
    if config.linked and id != "J1":
        var other := "J2" if id == "J3" else "J3"
        switches[other] = 1 - switches[id]

func in_tunnel(train: Dictionary) -> bool:
    return config.tunnel and train.from == "J1"

func destinations(train: Dictionary) -> Array:
    if in_tunnel(train):
        return []
    if train.to == "J1" and train.get("transfer", false):
        if is_endless():
            return _transfer_pair(train.target)
        return routes.J2 if train.target in routes.J2 else routes.J3
    return [train.target]

func preview(index: int) -> Array:
    var spec := wave[index]
    if not spec.transfer:
        return [spec.target]
    if is_endless():
        return _transfer_pair(spec.target)
    var pair: Array = routes.J2 if spec.target in routes.J2 else routes.J3
    if config.swap and not swapped and index >= LevelData.SWAP_AFTER:
        pair = pair.duplicate()
        pair.reverse()
    return pair

func pending_mail() -> int:
    for train in trains:
        if train.get("mail", false) and not train.stamped and train.to != "J1":
            return train.id
    return -1

func stamp_mail(id: int) -> bool:
    if finished or id < 0 or id != pending_mail():
        return false
    for train in trains:
        if train.id == id:
            train.stamped = true
            return true
    return false

func use_hold() -> bool:
    if finished or holds <= 0 or hold_timer > 0.0:
        return false
    holds -= 1
    hold_timer = HOLD_TIME
    return true

func can_revive() -> bool:
    return not is_endless() and finished and not won and not revived and fatal_id >= 0 and mistakes == lives

func revive() -> bool:
    if not can_revive():
        return false
    revived = true
    lives += 1
    finished = false
    failure_reason = ""
    hold_timer = HOLD_TIME
    # If the last arrival was fatal, retry it instead of winning on payment.
    if processed == wave.size():
        processed -= 1
        next_spawn -= 1
        wave[next_spawn] = wave[fatal_id].duplicate()
        wave[next_spawn].at = elapsed + WARNING_TIME
        _reset_signals()
    elif _has_stranded_train():
        # A second wrong turn may already be irreversible. Reissue only the
        # trains still on the map, preserving their gaps and the next departures.
        var pending: Array[Dictionary] = []
        for train in trains:
            var spec := wave[train.id].duplicate()
            spec.stamped = train.stamped
            pending.append(spec)
        var delay: float = elapsed + WARNING_TIME - pending[0].at
        next_spawn = processed
        for i in range(pending.size()):
            wave[next_spawn+i] = pending[i]
        for i in range(next_spawn,wave.size()):
            wave[i].at += delay
        trains.clear()
        _reset_signals()
    if config.signals:
        _update_signals()
    return true

func _has_stranded_train() -> bool:
    for train in trains:
        if train.to == "J1":
            continue
        if train.to in STATIONS:
            if train.to != train.target:
                return true
        elif not train.target in routes[train.to]:
            return true
    return false

func advance(delta: float) -> void:
    if finished:
        return
    var dt: float = clampf(delta, 0.0, 0.15)
    if hold_timer > 0.0:
        var frozen := minf(hold_timer, dt)
        hold_timer -= frozen
        dt -= frozen
        if dt <= 0.0:
            return
    elapsed += dt
    if config.signals:
        _update_signals()
    while next_spawn < wave.size() and float(wave[next_spawn]["at"]) <= elapsed:
        var spec: Dictionary = wave[next_spawn]
        if spec.get("gated",false) and not _dispatch_signal(spec):
            if finished:
                return
            break
        trains.append({
            "id": spawned_count(),
            "at": float(spec.at),
            "from": spec.entry,
            "to": config.entries[spec.entry],
            "progress": 0.0,
            "target": str(spec["target"]),
            "fast_signal": spec.get("fast_signal", false),
            "speed": float(spec["speed"]),
            "kind": str(spec["kind"]),
            "transfer": spec.transfer, "spring": spec.get("spring",false),
            "mail": spec.mail, "stamped": spec.get("stamped",false)
        })
        next_spawn += 1
    if is_endless() and next_spawn > 0:
        _refill_endless()
    var remaining_trains: Array[Dictionary] = []
    for i in range(trains.size()):
        var train := trains[i]
        var since_spawn := elapsed - float(train.get("at", 0.0))
        if _move_train(train, minf(dt, since_spawn)):
            remaining_trains.append(train)
        if finished:
            remaining_trains.append_array(trains.slice(i+1))
            break
    trains = remaining_trains
    if not finished:
        _check_collisions()
        if config.swap and not swapped and processed == LevelData.SWAP_AFTER and trains.is_empty():
            swapped = true
            var order: Array = config.order.duplicate()
            order.reverse()
            _build_tracks(order)
            map_changed.emit()
    if not is_endless() and not finished and next_spawn == wave.size() and trains.is_empty():
        finished = true
        won = mistakes < lives

func _move_train(train: Dictionary, dt: float) -> bool:
    var distance_left: float = float(train["speed"]) * dt
    for _iteration in range(8):
        if distance_left <= 0.0:
            return true
        var length: float = tracks[edge(train)].length
        var remaining: float = length * (1.0 - float(train["progress"]))
        if distance_left < remaining:
            train["progress"] = float(train["progress"]) + distance_left / length
            return true
        distance_left -= remaining
        var arrived: String = str(train["to"])
        if not routes.has(arrived):
            processed += 1
            if arrived == str(train["target"]):
                delivered += 1
                combo += 1
                best_combo = maxi(best_combo, combo)
                var earned := 100 + mini(combo * 20, 200)
                if train.get("fast_signal", false):
                    earned += 100
                if train.get("stamped", false):
                    earned += 150
                    mail_count += 1
                var reserve: bool = "reserve" in endless_mechanics() if is_endless() else config.reserve
                if reserve and combo % 5 == 0 and holds < 2:
                    holds += 1
                    charge_until = elapsed + 1.5
                score += earned
                arrival.emit(arrived, earned)
            else:
                _miss(train.id, train.target, arrived, "Поезд прибыл не на свою станцию.")
            return false
        train["from"] = arrived
        train["to"] = outbound(arrived)
        # An already-departed train keeps its original rule at an endless
        # unlock; only new eligible trains restore J1 *after* taking their path.
        var spring: bool = train.get("spring",false) if is_endless() else config.spring
        if spring and arrived == "J1":
            switches.J1 = 0
        if config.flip and arrived in ["J2","J3"]:
            toggle_switch(arrived)
        train["progress"] = 0.0
    return true

func _check_collisions() -> void:
    for other in oncoming:
        if other.progress > 1.0:
            continue
        for train in trains:
            if train.from == other.entry and (other.progress-train.progress)*tracks[other.entry].length < 60:
                _fail("Столкновение! Пропусти встречный на красный.")
                return
    for i in range(trains.size()):
        for j in range(i + 1, trains.size()):
            var a: Dictionary = trains[i]
            var b: Dictionary = trains[j]
            # Also catch a rear-end collision spanning a junction.
            if a.to == b.to or a.to == b.from or b.to == a.from:
                if train_position(a).distance_to(train_position(b)) < 60.0:
                    _fail("Столкновение! Следи за скоростью составов.")
                    return

func _fail(reason: String) -> void:
    finished = true
    won = false
    failure_reason = reason

func train_position(train: Dictionary) -> Vector2:
    var path: Route = tracks[edge(train)]
    return path.at(path.length * train.progress)

func next_target() -> String:
    if next_spawn >= wave.size():
        return ""
    return str(wave[next_spawn]["target"])

func next_arrival_in() -> float:
    if next_spawn >= wave.size():
        return 0.0
    return maxf(0.0, float(wave[next_spawn]["at"]) - elapsed)

func stars() -> int:
    if not won:
        return 0
    if mistakes == 0:
        return 3
    if mistakes == 1:
        return 2
    return 1
