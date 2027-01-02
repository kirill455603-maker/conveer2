extends RefCounted
## Human-readable local save; no account or internet required.
const SAVE_PATH := "user://rail_progress_v1.json"
const MAX_LEVELS = preload("res://scripts/levels.gd").MAX_LEVELS

static func read_progress(path: String = SAVE_PATH) -> Dictionary:
    var fallback: Dictionary = {"unlocked": 1, "best": {}, "completed": 0}
    if not FileAccess.file_exists(path):
        return fallback
    var file: FileAccess = FileAccess.open(path, FileAccess.READ)
    if file == null:
        return fallback
    var parsed: Variant = JSON.parse_string(file.get_as_text())
    if not parsed is Dictionary:
        return fallback
    var data: Dictionary = parsed
    if not data.has("best") or not data["best"] is Dictionary:
        data["best"] = {}
    for key in data.best.keys():
        var record: Variant = data.best[key]
        if not record is Dictionary:
            data.best.erase(key)
            continue
        record.score = maxi(0, int(record.get("score", 0)))
        record.stars = clampi(int(record.get("stars", 0)), 0, 3)
    data["unlocked"] = clampi(int(data.get("unlocked", 1)), 1, MAX_LEVELS)
    data["completed"] = clampi(int(data.get("completed", 0)), 0, MAX_LEVELS)
    # The old finale capped unlocked at 20 even after a win.
    data.unlocked = maxi(data.unlocked, mini(MAX_LEVELS, data.completed + 1))
    return data

static func record_result(data: Dictionary, level_number: int, score: int, stars: int, path: String = SAVE_PATH) -> Dictionary:
    if stars <= 0:
        return data
    var result: Dictionary = data.duplicate(true)
    var best: Dictionary = result.get("best", {})
    var key: String = str(level_number)
    var old: Dictionary = best.get(key, {})
    best[key] = {
        "score": maxi(int(old.get("score", 0)), score),
        "stars": maxi(int(old.get("stars", 0)), stars)
    }
    result["best"] = best
    result["unlocked"] = mini(MAX_LEVELS, maxi(int(result.get("unlocked", 1)), level_number + 1))
    result["completed"] = maxi(int(result.get("completed", 0)), level_number)
    var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
    if file != null:
        file.store_string(JSON.stringify(result))
    return result
