extends RefCounted

## How a fight between the heroes and the monster reads to a watcher (README
## "Fight Identity"): does anybody step out and come back, or do both sides
## stand and swing until one drops? tools/sim_match.gd feeds it and puts
## result() into its JSON as "fight". It only reads: the trace stays
## byte-identical.
##
## A fighter is one hero or the monster. Distances are hero to monster, from
## the edge of an evolved monster (EntityBase.range_to). "In the fight" means
## within NEAR_PX of a living enemy fighter.

## A fighter this close to an enemy fighter is part of the fight.
const NEAR_PX: float = 450.0
## In-and-out: a fighter was inside IN_PX, got past OUT_PX and came back in.
const IN_PX: float = 130.0
const OUT_PX: float = 210.0
## Slower than this over one sample stands still.
const STILL_SPEED: float = 15.0
## Two clashes are apart when no hero-monster hit landed for this long.
const CLASH_GAP_S: float = 4.0
## A comeback: below LOW_HP (fraction of the maximum), later back above BACK_HP.
const LOW_HP: float = 0.35
const BACK_HP: float = 0.55
## The lead (the heroes' share of their HP less the monster's share of its)
## changes hands when it crosses zero by this much.
const LEAD_MARGIN: float = 0.05

## Game seconds of every hit between the two sides.
var _hits: Array[float] = []
## Fighter name -> its running numbers (_fighter).
var _fighters: Dictionary = {}
var _lead: int = 0
var _lead_changes: int = 0


func hit(t: float) -> void:
	_hits.append(t)


## One sample of one living fighter: its position, the distance to the nearest
## enemy fighter, its HP fraction and the seconds since the last sample.
func sample(fighter: String, pos: Vector2, distance: float, hp: float, span: float) -> void:
	if _hits.is_empty() or span <= 0.0:
		return
	var f: Dictionary = _fighters.get_or_add(fighter, _fighter())
	var last: Vector2 = f["pos"]
	f["pos"] = pos
	if hp < LOW_HP:
		f["low"] = true
	elif hp >= BACK_HP and bool(f["low"]):
		f["low"] = false
		f["comebacks"] = int(f["comebacks"]) + 1
	if distance <= IN_PX:
		if bool(f["out"]):
			f["returns"] = int(f["returns"]) + 1
		f["in"] = true
		f["out"] = false
	elif distance >= OUT_PX and bool(f["in"]):
		f["out"] = true
	if distance > NEAR_PX or not last.is_finite():
		return
	f["near_s"] = float(f["near_s"]) + span
	f["dist_s"] = float(f["dist_s"]) + distance * span
	if pos.distance_to(last) / span < STILL_SPEED:
		f["still_s"] = float(f["still_s"]) + span


## The two sides' HP shares at a sample: counts the changes of the lead.
func sides(heroes_hp: float, monster_hp: float) -> void:
	if _hits.is_empty():
		return
	var diff: float = heroes_hp - monster_hp
	var now: int = 0 if absf(diff) < LEAD_MARGIN else (1 if diff > 0.0 else -1)
	if now == 0 or now == _lead:
		return
	if _lead != 0:
		_lead_changes += 1
	_lead = now


func result(t_end: float) -> Dictionary:
	var out := {
		"length": snappedf(t_end - _hits[0], 0.1) if not _hits.is_empty() else 0.0,
		"clashes": clashes(_hits),
		"lead_changes": _lead_changes,
		"fighters": {},
	}
	for fighter: String in _fighters:
		var f: Dictionary = _fighters[fighter]
		var near: float = float(f["near_s"])
		(out["fighters"] as Dictionary)[fighter] = {
			"near_s": snappedf(near, 0.1),
			"still": snappedf(float(f["still_s"]) / near, 0.001) if near > 0.0 else 0.0,
			"dist": roundi(float(f["dist_s"]) / near) if near > 0.0 else -1,
			"returns": int(f["returns"]),
			"comebacks": int(f["comebacks"]),
		}
	return out


## How many separate clashes the hit times (ascending) make.
static func clashes(hits: Array[float]) -> int:
	var n: int = 0
	var last: float = -INF
	for t: float in hits:
		if t - last > CLASH_GAP_S:
			n += 1
		last = t
	return n


static func _fighter() -> Dictionary:
	return {
		"pos": Vector2.INF, "near_s": 0.0, "still_s": 0.0, "dist_s": 0.0,
		"in": false, "out": false, "returns": 0, "low": false, "comebacks": 0,
	}
