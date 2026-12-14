extends RefCounted
## Curve calculations: turns the player's curve recording
## (start_curve_recording / curve_samples in player_manager.gd) into what the
## two controller calibrations need.
##
## Every target is an "engagement": the recorded frames from the moment it
## appeared until it was hit (or skipped). The target's direction is known, so
## each frame's yaw/pitch in the recording gives the aim error on each axis.
## Left/right (yaw) and up/down (pitch) are read separately, because each axis
## has its own speed and curve.
##
## Each axis of a target is split into pushes (stretches with the stick off
## center). A push toward the target can:
## - overshoot: carry the aim more than a target radius past it,
## - stop short: end with much of the distance still to go,
## - creep: crawl in for a long time with a small push (fine aim),
## - be followed by a quick correction back the other way,
## - pin the stick at full tilt for a long time (the speed is holding it back).
##
## Pushes one way toward the target, until the player turns back, make an
## approach. Each approach either carried past the target (beyond its far
## edge: turning straight back counts, no pause needed), fell short (the push
## eased off and then picked up again while still well short, a second push
## toward the target, with or without letting go of the stick), or landed
## (hitting the target while passing over it counts as landed). Carrying past
## costs a turn back, about twice what one more push costs, so it counts
## double.
##
## Controller Sensitivity uses the first push of each snap (overshot vs. pinned)
## to steer an adaptive search for each axis's full-tilt speed, the approaches
## made with a small push to steer a search for each axis's fine-aim speed
## (which shapes the curve), and how often turns overshoot to steer the search
## for the max turn speed.
## Controller Aim Test measures each approach's first push (how far it got,
## and the distance it covered at each stick travel), estimates the speed the
## player expects at each travel and how much they adapt to the curve
## (fit_habit), and moves the curve toward that (reshape_axis).

const Benchmark = preload("res://modules/gameplay_manager/calibration/sensitivity_benchmark.gd")
const ResponseCurve = preload("res://modules/gameplay_manager/calibration/response_curve.gd")

## Kinds of target, by where they appear
const FINE := "fine" ## Center zone: a few degrees off the crosshair
const MID := "mid" ## Intermediate zone
const WIDE := "wide" ## Outer zone, near the screen edges
const TURN := "turn" ## Out of view, behind or beside the player
const KIND_NAMES := {FINE: "Fine aim", MID: "Mid flicks", WIDE: "Wide flicks", TURN: "Turns"}

## Turning styles: the share of turns allowed to overshoot. The max turn speed
## search settles where turns overshoot this often, so a higher share means a
## faster turn.
const STYLES := {"precise": 0.1, "balanced": 0.2, "fast": 0.35}
const STYLE_NAMES := {"precise": "Precise", "balanced": "Balanced", "fast": "Fast"}

## Version of the measurement plan, kept with saved results
const PLAN := "v8"
## Targets not hit in this many seconds are skipped
const TARGET_TIMEOUT := 6.0

## --- Pushes ---
## Below this travel the stick counts as released
const ACTIVE_TRAVEL := 0.08
## An overshoot is blamed on the strongest tilt in this many seconds before it
const OVERSHOOT_LOOKBACK := 0.07
## Only a push that starts at least this many target radii away can stop short
const UNDERSHOOT_MIN_START := 4.0
## ...and it stopped short if more than this share of its distance is left
const UNDERSHOOT_REMAINING := 0.3
## A fine-aim push held this long while closing in is creeping
const CREEP_SECONDS := 0.4
## Pushes that start within this many radii of the target are corrections
const CORRECTION_ZONE := 3.0
## Pushes smaller than this (peak travel) are wobbles, not moves
const MOVE_TRAVEL := 0.15
## At or above this travel the stick is pinned at full tilt
const PIN_TRAVEL := 0.95
## A snap with the stick pinned this long was held back by the speed
const PIN_SECONDS := 0.25
## In the Aim Test, a push held at full tilt this long counts as too slow
const LONG_PIN_SECONDS := 0.35
## A snap is a target at least this many radii away on an axis
const SNAP_MIN_RADII := 3.0
## Approaches that start closer than this many radii don't count
const APPROACH_MIN_RADII := 1.5
## An approach that comes to rest within this share of its distance still
## landed (people aim a little short on purpose, then finish the move)
const SHORT_TOLERANCE := 0.1
## Falling short without stopping: the push eases off by at least this much
## (or this share of its peak, if more) and then picks up again by as much,
## while the aim is still short. Read from the stick averaged over 3 frames,
## so a one-frame flicker isn't a second push.
const REPUSH_TRAVEL := 0.12
const REPUSH_SHARE := 0.3
## ...and only counts as falling short if this share of the move was still
## left when it eased off (easing off near the end and finishing with a
## second push is ordinary aiming, not a sign of a slow stick)
const REPUSH_SHORT := 0.25
## ...and only counts as falling short if this share of the move was still
## left when it eased off (easing off near the end and finishing with a
## second push is ordinary aiming, not a sign of a slow stick)

## Carrying past counts this many times as much as falling short
const PAST_WEIGHT := 2.0
## Balancing a snap: carrying this many target radii past the target's center
## costs as much as PIN_SECONDS at full tilt
const CARRY_RADII := 1.0

## --- Adaptive searches (Controller Sensitivity) ---
## Each round moves the speed by gain x signal (in log speed). The gain stays
## large while the search heads one way (so it gets there quickly) and shrinks
## each time it turns back, so it homes in; the result is the average of the
## second half of the rounds.
const SPEED_GAIN := 0.8
const TURN_GAIN := 0.6
const GAIN_DECAY := 0.6 ## per turn back
const ROUND_DECAY := 0.08 ## per round
## A search has settled once its last three moves were all smaller than this
## and it has started going back and forth (not still heading one way)
const SETTLED_MOVE := 0.04
const SPEED_ROUNDS := Vector2i(6, 14) ## min, max
const TURN_ROUNDS := Vector2i(4, 10)
const FINE_GAIN := 0.6
## Where the left/right turn boost starts (stick travel)
const BOOST_START := 0.85

## --- Curve shape (Controller Sensitivity) ---
## The aiming part of each axis's curve is a power curve,
## speed = full x travel ^ exponent, through two measured speeds: full tilt
## (from snaps) and the fine-aim speed at FINE_TRAVEL (from small pushes)
const FINE_TRAVEL := 0.25
## Approaches that start within this many degrees of the target are small
## moves, which the center of the stick should handle
const FINE_DEGREES := 12.0
## A small move that needed at least this much stick travel says the center
## of the stick is too slow
const HARD_PUSH := 0.6
const EXPONENT_LIMITS := Vector2(0.8, 2.5)
## Where the fine-aim searches start: a gentle curve
const START_EXPONENT := 1.5

## --- Curve shape fitting (Controller Aim Test) ---
## Each approach's first push (until it eases off and pushes again, lets go,
## or turns back) is a planned move: how far it got against how far there was
## to go says how far off the speeds it used were. The push covers distance at
## many stick travels on the way up and back down, so the shortfall or
## overshoot is shared out over travels by the distance covered at each, and
## a regularized least-squares fit over these points finds how far off the
## curve is at each travel.
const FIT_CENTERS: Array[float] = [0.05, 0.15, 0.25, 0.35, 0.45, 0.55, 0.65, 0.75, 0.85, 0.925, 1.0]
## On left/right, travel above BOOST_START (the turn boost) only counts toward
## the points from this one up, and the fit doesn't smooth across: the boost
## is held, and its mismatch mustn't bend the aiming part of the curve
const BOOST_POINT := 9
## Pull toward "no change" (in first pushes' worth of evidence per point) and
## between neighbouring points (keeps the shape smooth)
const FIT_PRIOR := 0.3
const FIT_SMOOTH := 0.5
## How much of the way toward the estimated habit one round moves
const FIT_STEP := 0.8
const FIT_DAMPING := 0.5 ## gain / (1 + this x round)
## How much of a curve's mismatch shows in first pushes (1 - how far people
## adapt to it): assumed at first, then measured, within these limits
const S_PRIOR := 0.6
const S_PRIOR_WEIGHT := 0.1
const S_LIMITS := Vector2(0.15, 1.0)
## A travel's evidence from earlier runs counts as one round of settling per
## this much (first pushes' worth of distance there)
const EVIDENCE_PER_ROUND := 1.0
## One round changes the speed at any travel by at most this much
const FIT_LIMITS := Vector2(0.7, 1.4)
## First pushes from earlier rounds of a run still count (they also show how
## reach changed with the curve), POOL_DECAY times as much per round of age
const POOL_DECAY := 0.8
## First pushes that covered over EDGE_SHARE of their distance with the stick
## at its round edge (tilted at least EDGE_TILT overall) but this axis short of
## full tilt were held back by the other axis: they're left out
const EDGE_TILT := 0.97
const EDGE_SHARE := 0.2
## Few critical hits on fine-aim targets slow fine aim (below 30% travel) by
## up to this much of a mismatch
const PRECISION_SHIFT := 0.1
## The reach a first push "should" have. People stop short by different
## amounts for different moves (well short on small, careful ones, nearly on
## target on big flicks), so no one value below 1 fits everyone, and one that
## does fit someone's flicks reads their careful moves as too slow; carrying
## past counting double already leans the result a little slow. Bobbing over
## targets is caught directly (bounces), not by expecting short pushes.
const REACH_EXPECTED := 1.0
## A first push held at full tilt for PIN_SECONDS says the speed is too slow
## by this much (log speed), up to twice as much for twice as long
const PIN_SLOW := 0.08
## Smoothing of the fit's second differences: enough to keep one noisy round
## from making a bump, little enough to let the curve take its own shape
const FIT_CURVE := 0.5
## How steep any stretch of the aiming part of a curve may be, as an exponent
## (speed against travel, both on log scales: Linear is 1, Precision 2). Below
## the first: a flat shelf, where pushing further does little. Above the
## second: a jump, where a tiny thumb movement changes the speed a lot.
const SHAPE_EXPONENTS := Vector2(0.2, 3.5)
## Below this travel the curve is never flatter than CENTER_EXPONENT: a
## center that's quicker off the mark than the rest of the stick turns thumb
## jitter into movement, which bounces the aim over targets
const CENTER_TRAVEL := 0.3
const CENTER_EXPONENT := 0.9

## --- Bouncing over the target (Controller Aim Test) ---
## Approaches that start within this many target radii are homing in; one
## that carries beyond the target's far edge bounced over it
const BOUNCE_ZONE := 4.0
## A stick travel bounces too much once this share of the homing-in done
## there carried over the target, and the run has seen BOUNCE_MIN bounces
const BOUNCE_RATE := 0.25
const BOUNCE_MIN := 2.0
## Earlier rounds' homing in counts this much less per round
const BOUNCE_DECAY := 0.5
## A round slows a travel that bounces too much by up to this much (log
## speed), and no fit can speed it up that run
const BOUNCE_STEP := 0.25
## Later runs keep a travel that bounced to at most this share of the speed
## it bounced at
const BOUNCE_CEILING := 0.9
## (stored ceilings at or above this mean none)
const NO_CEILING := 99.0

## --- Curve refinement (Controller Aim Test) ---
## Stick-travel regions per axis (left/right has a turn boost region)
const REGION_EDGES := [[0.0, 0.3, 0.6, 0.85, 1.0], [0.0, 1.0 / 3.0, 2.0 / 3.0, 1.0]]
const REGION_NAMES: Array[String] = ["Fine aim", "Mid", "Flicks", "Turn boost"]
## The curve has settled when no region changed more than this, twice running
const REFINE_SETTLED := 0.025
const REFINE_ROUNDS := Vector2i(3, 8)
## Hit share on the critical area expected from steady fine aim
const CRITICAL_TARGET_SHARE := 0.5
const MIN_CENTER_HITS := 6

# --- Geometry -----------------------------------------------------------------

## Aim error in degrees from a view (yaw/pitch in radians, as recorded) to a
## target: x = how far to turn right, y = how far to look up
static func view_error(yaw: float, pitch: float, origin: Vector3, target: Vector3) -> Vector2:
	var direction := (target - origin).normalized()
	var target_yaw := atan2(-direction.x, -direction.z)
	var target_pitch := asin(clampf(direction.y, -1.0, 1.0))
	return Vector2(rad_to_deg(wrapf(yaw - target_yaw, -PI, PI)), rad_to_deg(target_pitch - pitch))

## The target's angular radius per axis, in degrees (a yaw degree is shorter
## away from the horizon, so the target spans more of them)
static func axis_radius(origin: Vector3, target: Vector3, radius: float) -> Vector2:
	var offset := target - origin
	var angle := rad_to_deg(asin(clampf(radius / maxf(offset.length(), radius), 0.0, 1.0)))
	var cos_pitch := maxf(cos(asin(clampf(offset.normalized().y, -1.0, 1.0))), 0.2)
	return Vector2(angle / cos_pitch, angle)

## Region index of a stick travel on an axis (0 left/right, 1 up/down)
static func region(travel: float, axis: int) -> int:
	var edges: Array = REGION_EDGES[axis]
	for k in range(edges.size() - 2, -1, -1):
		if travel >= edges[k]:
			return k
	return 0

static func region_count(axis: int) -> int:
	return REGION_EDGES[axis].size() - 1

# --- One target -----------------------------------------------------------------

## One axis of a target from the recording: t (seconds since it appeared),
## error (degrees still to go; positive = the way a positive push moves),
## stick (travel; positive moves toward positive error) and radius.
## [param info] is what the calibration noted when the target appeared:
## start/end (sample indices), origin/target (world positions), radius (m).
static func axis_trace(samples: Array, info: Dictionary, axis: int) -> Dictionary:
	var start: int = clampi(int(info.get("start", 0)), 0, samples.size())
	var end: int = clampi(int(info.get("end", samples.size())), start, samples.size())
	var origin: Vector3 = info.get("origin", Vector3.ZERO)
	var target: Vector3 = info.get("target", Vector3.FORWARD)
	var t := PackedFloat32Array()
	var error := PackedFloat32Array()
	var stick := PackedFloat32Array()
	# How far the whole stick is tilted: at the round edge, both axes share it
	var tilt := PackedFloat32Array()
	var clock := 0.0
	var initial := 0.0
	if start < samples.size():
		initial = view_error(samples[start].get("yaw_before", 0.0), samples[start].get("pitch_before", 0.0), origin, target)[axis]
	for i in range(start, end):
		var sample: Dictionary = samples[i]
		clock += float(sample.get("delta", 0.0))
		t.append(clock)
		error.append(view_error(sample.get("yaw_after", 0.0), sample.get("pitch_after", 0.0), origin, target)[axis])
		# Stick right turns right (+x error); stick up (negative y) looks up
		stick.append(float(sample.get("look_x", 0.0)) if axis == 0 else -float(sample.get("look_y", 0.0)))
		tilt.append(Vector2(float(sample.get("look_x", 0.0)), float(sample.get("look_y", 0.0))).length())
	return {"t": t, "error": error, "stick": stick, "tilt": tilt, "initial": initial,
		"radius": axis_radius(origin, target, float(info.get("radius", 0.5)))[axis]}

## Pushes on one axis of a target, and what they say
static func analyze_axis(trace: Dictionary, axis: int) -> Dictionary:
	var t: PackedFloat32Array = trace.t
	var error: PackedFloat32Array = trace.error
	var stick: PackedFloat32Array = trace.stick
	var tilt: PackedFloat32Array = trace.get("tilt", PackedFloat32Array())
	var radius := maxf(float(trace.radius), 0.01)
	var regions := region_count(axis)
	var result := {
		"distance": absf(float(trace.initial)), "radius": radius,
		"moves": _zeros(regions), "overshoots": _zeros(regions), "undershoots": _zeros(regions),
		"corrections": _zeros(regions), "creeps": _zeros(regions), "pinned": _zeros(regions),
		"reach_logs": _zeros(regions), "reaches": _zeros(regions),
		# First pushes: [log reach, distance share per FIT_CENTERS point]; and
		# per region the distance they covered there and log reach x that
		"primaries": [], "reach_w": _zeros(regions), "reach_wy": _zeros(regions),
		# Homing in near the target: distance per FIT_CENTERS travel, all of
		# it and the part that bounced over the target; bounces per region
		"near_w": _fit_zeros(), "bounce_w": _fit_zeros(), "bounces": _zeros(regions),
		# Approach outcomes per region
		"past": _zeros(regions), "short": _zeros(regions), "landed": _zeros(regions),
		# Small moves (starting within FINE_DEGREES): carried past, fell short,
		# needed a hard push, and in all
		"fine": {"past": 0, "short": 0, "hard": 0, "count": 0},
		"snap": "", "pinned_seconds": 0.0, "carry_radii": 0.0, "first_push_overshoot": false,
	}
	var n := mini(t.size(), mini(error.size(), stick.size()))
	# Pushes: stretches with the stick off center
	var pushes := []
	var i := 0
	while i < n:
		if absf(stick[i]) < ACTIVE_TRAVEL:
			i += 1
			continue
		var start := i
		# (a push also ends where the stick flips straight to the other side)
		while i < n and absf(stick[i]) >= ACTIVE_TRAVEL and signf(stick[i]) == signf(stick[start]):
			i += 1
		pushes.append([start, i - 1])
	var previous := {}
	var approach := {}
	var first := true
	for p in pushes.size():
		var start: int = pushes[p][0]
		# Where the aim came to rest: just before the next push (the view
		# keeps gliding while the stick eases back to center)
		var landing: int = (pushes[p + 1][0] - 1) if p + 1 < pushes.size() else n - 1
		var push := _analyze_push(t, error, stick, start, pushes[p][1], landing, radius, axis,
			float(trace.initial) if start == 0 else error[start - 1])
		if push.peak < MOVE_TRAVEL and push.overshoot_region < 0:
			# A wobble near the target, not a move
			continue
		if push.toward:
			result.moves[push.region] += 1
			if push.pinned_seconds >= LONG_PIN_SECONDS and push.overshoot_region < 0:
				result.pinned[push.region] += 1
		if push.overshoot_region >= 0:
			result.overshoots[push.overshoot_region] += 1
		elif push.undershoot:
			result.undershoots[push.region] += 1
		elif push.creep:
			result.creeps[push.region] += 1
		# Turning back right after a push means that push went too far
		if not previous.is_empty() and previous.overshoot_region < 0 \
				and push.start_distance < CORRECTION_ZONE * radius and push.direction * previous.direction < 0:
			result.corrections[previous.region] += 1
		# Approaches: pushes one way toward the target, until the player turns
		# back (thumb jitter often splits one movement into several pushes)
		if approach.is_empty() or push.direction != approach.direction:
			_close_approach(result, approach, t, error, stick, tilt, start - 1, radius, axis)
			approach = {}
			if push.toward:
				approach = {"direction": push.direction, "start": start, "start_distance": push.start_distance,
					"side": signf(error[start - 1] if start > 0 else float(trace.initial)), "peak": push.peak, "pinned": push.pinned_seconds}
		else:
			approach.peak = maxf(approach.peak, push.peak)
			approach.pinned += push.pinned_seconds
		if push.toward and first:
			first = false
			result.pinned_seconds = push.pinned_seconds
			result.carry_radii = push.carry_radii
			result.first_push_overshoot = push.overshoot_region >= 0
			if result.distance >= SNAP_MIN_RADII * radius:
				if push.overshoot_region >= 0:
					result.snap = "over"
				elif push.pinned_seconds >= PIN_SECONDS:
					result.snap = "pinned"
				else:
					result.snap = "clean"
		previous = push
	_close_approach(result, approach, t, error, stick, tilt, n - 1, radius, axis)
	return result

## Records how an approach ended, where the aim came to rest at
## [param landing]: carried past, fell short or landed, and its reach (the
## share of the distance covered, 1 = onto the target)
static func _close_approach(result: Dictionary, approach: Dictionary, t: PackedFloat32Array, error: PackedFloat32Array,
		stick: PackedFloat32Array, tilt: PackedFloat32Array, landing: int, radius: float, axis: int) -> void:
	if approach.is_empty() or landing < approach.start:
		return
	var side: float = approach.side
	var carry := 0.0
	for j in range(approach.start, landing + 1):
		carry = maxf(carry, -error[j] * side / radius)
	if float(approach.start_distance) <= BOUNCE_ZONE * radius:
		# Homing in: did it carry right over the target?
		var near := _travel_weights(stick, error, int(approach.start), landing, axis == 0)
		if not near.is_empty():
			var bounced := carry > 1.0
			for b in near.size():
				result.near_w[b] += near[b]
				if bounced:
					result.bounce_w[b] += near[b]
			if bounced:
				result.bounces[region(approach.peak, axis)] += 1
	if approach.start_distance < APPROACH_MIN_RADII * radius:
		return
	var start_radii := float(approach.start_distance) / radius
	var first_push := _first_push(t, stick, error, tilt, int(approach.start), landing, float(approach.direction), side, float(approach.start_distance), axis == 0)
	if not first_push.is_empty():
		result.primaries.append(first_push)
		for b in FIT_CENTERS.size():
			var kb := region(FIT_CENTERS[b], axis)
			result.reach_w[kb] += first_push.w[b]
			result.reach_wy[kb] += first_push.w[b] * float(first_push.y)
	var repushed := _pushed_again_short(stick, error, int(approach.start), landing, float(approach.direction), side,
		maxf(radius, REPUSH_SHORT * float(approach.start_distance)))
	var outcome := approach_outcome(start_radii, carry, error[landing] * side / radius, repushed)
	var reach := clampf((float(approach.start_distance) - error[landing] * side) / float(approach.start_distance), 0.2, 3.0)
	var k := region(approach.peak, axis)
	# Small moves for Controller Sensitivity's curve search (not full-tilt
	# flicks)
	if not (approach.peak >= PIN_TRAVEL and approach.pinned > 0.05):
		if float(approach.start_distance) <= FINE_DEGREES:
			result.fine.count += 1
			if outcome != "landed":
				result.fine[outcome] += 1
			elif approach.peak >= HARD_PUSH:
				result.fine.hard += 1
	result[outcome][k] += 1
	result.reach_logs[k] += log(reach)
	result.reaches[k] += 1

## The share of the distance covered between [param from] and [param to] at
## each FIT_CENTERS travel (split between the two nearest), or empty if the aim
## didn't move. With [param split_boost], travel in the turn boost only counts
## toward the boost's own points.
static func _travel_weights(stick: PackedFloat32Array, error: PackedFloat32Array, from: int, to: int, split_boost: bool) -> PackedFloat64Array:
	var weights := _fit_zeros()
	var total := 0.0
	for j in range(from, to + 1):
		var moved := absf(error[j] - (error[j - 1] if j > 0 else error[j]))
		if moved <= 0.0:
			continue
		total += moved
		var travel := absf(stick[j])
		var first := 0
		var last := FIT_CENTERS.size() - 1
		if split_boost:
			if travel > BOOST_START:
				first = BOOST_POINT
			else:
				last = BOOST_POINT - 1
		travel = clampf(travel, FIT_CENTERS[first], FIT_CENTERS[last])
		for b in range(first, last):
			if travel <= FIT_CENTERS[b + 1]:
				var share := (travel - FIT_CENTERS[b]) / (FIT_CENTERS[b + 1] - FIT_CENTERS[b])
				weights[b] += moved * (1.0 - share)
				weights[b + 1] += moved * share
				break
	if total <= 0.0:
		return PackedFloat64Array()
	for b in weights.size():
		weights[b] /= total
	return weights

static func _fit_zeros() -> PackedFloat64Array:
	var zeros := PackedFloat64Array()
	zeros.resize(FIT_CENTERS.size())
	zeros.fill(0.0)
	return zeros

## An approach's first push: from [param from] until the push eases off and
## picks up again, lets go, or the approach ends at [param to]. Returns
## {y: log of its reach (the share of [param distance] it covered, 1 = onto
## the target's center), w: the share of the distance it covered at each
## FIT_CENTERS travel}, or {} if it covered nothing or was held back by the
## stick's round edge (both axes sharing a full tilt on a diagonal: not the
## curve's doing).
static func _first_push(t: PackedFloat32Array, stick: PackedFloat32Array, error: PackedFloat32Array, tilt: PackedFloat32Array, from: int, to: int,
		direction: float, side: float, distance: float, split_boost: bool = false) -> Dictionary:
	var end := to
	var peak := 0.0
	var low := INF
	var low_at := -1
	for j in range(from, to + 1):
		var push := 0.0
		var count := 0
		for k in range(maxi(j - 1, from), mini(j + 1, to) + 1):
			push += stick[k] * direction
			count += 1
		push /= count
		if peak >= ACTIVE_TRAVEL and push < ACTIVE_TRAVEL:
			end = j
			break
		var dip := maxf(REPUSH_TRAVEL, REPUSH_SHARE * peak)
		if push > peak and low == INF:
			peak = push
		elif peak - push >= dip and push < low:
			low = push
			low_at = j
		elif low != INF and push - low >= dip:
			end = low_at
			break
	var total := 0.0
	var at_edge := 0.0
	var pinned := 0.0
	for j in range(from, end + 1):
		var moved := absf(error[j] - (error[j - 1] if j > 0 else error[j]))
		total += moved
		if j < tilt.size() and tilt[j] >= EDGE_TILT and absf(stick[j]) < PIN_TRAVEL:
			at_edge += moved
		if absf(stick[j]) >= PIN_TRAVEL:
			pinned += t[j] - (t[j - 1] if j > 0 else 0.0)
	if total <= 0.0 or at_edge > EDGE_SHARE * total:
		return {}
	var weights := _travel_weights(stick, error, from, end, split_boost)
	if weights.is_empty():
		return {}
	var reach := clampf((distance - error[end] * side) / distance, 0.25, 3.0)
	return {"y": log(reach), "w": weights, "pinned": pinned}

## What a first push says about the speeds it used, in log speed (+ too fast,
## - too slow):
## - how far it got against REACH_EXPECTED (people stop a little short on
##   purpose),
## - only the part past the target itself counts [param past_weight] times
##   (an overshoot costs a turn back),
## - held at full tilt for PIN_SECONDS or more: too slow, whatever its reach.
##   Holding full tilt, people let go once they see they've arrived, so the
##   reach says nothing; waiting on the stick says the speed held them back
##   (as in Controller Sensitivity's snaps).
static func push_signal(p: Dictionary, past_weight: float) -> float:
	var reach_log := float(p.y)
	var past := past_weight * reach_log if reach_log > 0.0 else 0.0
	var pinned := float(p.get("pinned", 0.0))
	if pinned >= PIN_SECONDS:
		return past - PIN_SLOW * minf(pinned / PIN_SECONDS, 2.0)
	if reach_log > 0.0:
		return -log(REACH_EXPECTED) + past
	return reach_log - log(REACH_EXPECTED)

## Estimates how far the curve now is from the player's habit (the speed
## they expect) at each FIT_CENTERS travel. People partly adapt to the curve
## they're given, so a first push's log reach is s x (log speed it used - log
## habit): s is 1 with no adaptation, near 0 with full adaptation. Measured
## relative to the curve now, a push made on an earlier round's curve reads
## s x (how much that curve differed) + the mismatch now, so how reach
## changed as the curve changed between rounds measures s.
## [param pool]: first pushes this run, each {y, w, weight, logs (log speeds
## at FIT_CENTERS when it was made)}; [param logs_now]: the curve's log speeds
## now; [param s_prior] and [param s_weight]: what's known about s beforehand.
## Returns {move: log change toward the habit per point, s, evidence}.
static func fit_habit(pool: Array, logs_now: Array[float], s_prior: float, s_weight: float, split_boost: bool = false) -> Dictionary:
	# First s, from reach as measured; then the mismatch with s known and
	# carrying past counting PAST_WEIGHT times (so scatter both ways slows)
	# (with almost no pull on the mismatch: any pull would leave reach for s
	# to explain, and inflate it)
	var gap := BOOST_POINT if split_boost else -1
	var first := _fit_mismatch_and_s(pool, logs_now, s_prior, s_weight, 1.0, -1.0, 0.02, 0.05, gap, 0.2 * FIT_CURVE)
	var adapt_s := clampf(float(first.s), S_LIMITS.x, S_LIMITS.y)
	var second := _fit_mismatch_and_s(pool, logs_now, s_prior, s_weight, PAST_WEIGHT, adapt_s, FIT_PRIOR, FIT_SMOOTH, gap, FIT_CURVE)
	var move: Array[float] = []
	for k in FIT_CENTERS.size():
		move.append(-float(second.d[k]) / adapt_s)
	return {"move": move, "s": adapt_s, "evidence": second.evidence}

## The least-squares fit behind fit_habit: [s, d_0..], or just d with
## [param fixed_s] (>= 0). Reach past the target counts [param past_weight]
## times.
static func _fit_mismatch_and_s(pool: Array, logs_now: Array[float], s_prior: float, s_weight: float,
		past_weight: float, fixed_s: float, prior: float, smooth: float, gap: int = -1, curve: float = 0.0) -> Dictionary:
	var n := FIT_CENTERS.size()
	var size := n + 1
	var a := []
	var b := []
	var evidence: Array[float] = []
	for i in size:
		var row := []
		row.resize(size)
		row.fill(0.0)
		a.append(row)
		b.append(0.0)
	for i in n:
		evidence.append(0.0)
	for p: Dictionary in pool:
		var w: PackedFloat64Array = p.w
		var weight := float(p.get("weight", 1.0))
		var logs: Array = p.logs
		var y := push_signal(p, past_weight)
		var f := []
		f.resize(size)
		var changed := 0.0
		for k in n:
			changed += w[k] * (float(logs[k]) - logs_now[k])
			f[k + 1] = w[k]
			evidence[k] += weight * w[k]
		f[0] = changed
		if fixed_s >= 0.0:
			# s is known: take its part out of the reach
			y -= fixed_s * changed
			f[0] = 0.0
		for i in size:
			if f[i] == 0.0:
				continue
			b[i] += weight * f[i] * y
			for k in size:
				a[i][k] += weight * f[i] * f[k]
	if fixed_s >= 0.0:
		a[0][0] += 1.0
		b[0] += fixed_s
	else:
		a[0][0] += s_weight
		b[0] += s_weight * s_prior
	for k in n:
		var i := k + 1
		a[i][i] += prior
		if k < n - 1 and k + 1 != gap:
			a[i][i] += smooth
			a[i + 1][i + 1] += smooth
			a[i][i + 1] -= smooth
			a[i + 1][i] -= smooth
	# No bumps: second differences (not across the turn boost's gap)
	for k in range(1, n - 1):
		if gap >= 0 and (k == gap or k + 1 == gap):
			continue
		var idx := [k, k + 1, k + 2]
		var coef := [1.0, -2.0, 1.0]
		for u in 3:
			for v in 3:
				a[idx[u]][idx[v]] += curve * coef[u] * coef[v]
	var solved := _solve(a, b)
	var d: Array[float] = []
	for k in n:
		d.append(float(solved[k + 1]))
	return {"s": float(solved[0]), "d": d, "evidence": evidence}

## Solves a x = b (Gaussian elimination with partial pivoting)
static func _solve(a: Array, b: Array) -> Array:
	var n := b.size()
	var m := []
	for i in n:
		var row: Array = a[i].duplicate()
		row.append(b[i])
		m.append(row)
	for c in n:
		var pivot := c
		for r in range(c + 1, n):
			if absf(m[r][c]) > absf(m[pivot][c]):
				pivot = r
		var swap: Array = m[c]
		m[c] = m[pivot]
		m[pivot] = swap
		if absf(m[c][c]) < 1e-12:
			continue
		for r in range(c + 1, n):
			var f: float = m[r][c] / m[c][c]
			for k in range(c, n + 1):
				m[r][k] -= f * m[c][k]
	var x := []
	x.resize(n)
	x.fill(0.0)
	for i in range(n - 1, -1, -1):
		var total: float = m[i][n]
		for k in range(i + 1, n):
			total -= m[i][k] * x[k]
		x[i] = total / m[i][i] if absf(m[i][i]) > 1e-12 else 0.0
	return x

## Reshapes one axis from a fit: the speed at each travel is scaled by
## exp(-gain x mismatch there) (within FIT_LIMITS), kept smooth and rising.
## With [param hold_full] (left/right), the turn boost keeps reaching that
## full-tilt speed, as in refine_axis. Returns {rate, curve, factors (the
## average change per region, for the results)}.
## With [param ceilings] (log speed per FIT_CENTERS point, NO_CEILING for
## none), no travel goes above where it bounced before. The aiming part is kept
## within SHAPE_EXPONENTS (guard_shape).
static func reshape_axis(rate: float, curve: String, m: Array[float], gain: float, axis: int, hold_full: float = -1.0, ceilings: Array = []) -> Dictionary:
	var steps := 100
	var held := axis == 0 and hold_full > 0.0
	var boost_from := roundi(BOOST_START * steps)
	var before := PackedFloat64Array()
	var speeds := PackedFloat64Array()
	for i in steps + 1:
		var travel := float(i) / steps
		var speed := rate * ResponseCurve.evaluate(curve, travel)
		before.append(speed)
		var change := 1.0
		if i > 0 and not (held and i > boost_from):
			change = clampf(exp(-gain * _mismatch_at(m, minf(travel, FIT_CENTERS[BOOST_POINT - 1]) if held else travel)), FIT_LIMITS.x, FIT_LIMITS.y)
		speeds.append(speed * change)
	var aim_end := boost_from if held else steps
	_apply_ceilings(speeds, ceilings, aim_end)
	guard_shape(speeds, aim_end)
	# Keep it rising
	for i in range(1, steps + 1):
		speeds[i] = maxf(speeds[i], speeds[i - 1] + rate * 0.0005)
	if held:
		var start_speed := speeds[boost_from]
		var top := maxf(hold_full, start_speed / BOOST_START)
		var span := before[steps] - before[boost_from]
		for i in range(boost_from + 1, steps + 1):
			var share := float(i - boost_from) / (steps - boost_from)
			speeds[i] = start_speed + ((before[i] - before[boost_from]) / span if span > 0.001 else share) * (top - start_speed)
	var full := speeds[steps]
	var factors: Array[float] = []
	var edges: Array = REGION_EDGES[axis]
	for k in region_count(axis):
		var logs := 0.0
		var count := 0
		for i in range(maxi(1, roundi(float(edges[k]) * steps)), roundi(float(edges[k + 1]) * steps) + 1):
			if before[i] > 0.0:
				logs += log(speeds[i] / before[i])
				count += 1
		factors.append(exp(logs / count) if count > 0 else 1.0)
	if held:
		factors[3] = 1.0
	var new_curve := _curve_from(func(travel: float) -> float: return speeds[roundi(travel * steps)], full)
	return {"rate": clampf(snappedf(full, 1.0), Benchmark.MIN_SPEED, Benchmark.MAX_SPEED), "curve": new_curve, "factors": factors}

## Keeps the aiming part of a curve (speeds at travel i / 100, up to
## [param last]) free of flat shelves and sudden jumps: every stretch's
## steepness, as an exponent on log scales, stays within SHAPE_EXPONENTS.
## Works outward from half travel, so the middle of the stick anchors it.
static func guard_shape(speeds: PackedFloat64Array, last: int) -> void:
	var steps := speeds.size() - 1
	var anchor := mini(steps / 2, last)
	for i in range(anchor + 1, last + 1):
		var ratio := float(i) / float(i - 1)
		speeds[i] = clampf(speeds[i], speeds[i - 1] * pow(ratio, SHAPE_EXPONENTS.x), speeds[i - 1] * pow(ratio, SHAPE_EXPONENTS.y))
	for i in range(anchor - 1, 0, -1):
		var ratio := float(i) / float(i + 1)
		var flattest := SHAPE_EXPONENTS.x if float(i) / steps >= CENTER_TRAVEL else maxf(SHAPE_EXPONENTS.x, CENTER_EXPONENT)
		speeds[i] = clampf(speeds[i], speeds[i + 1] * pow(ratio, SHAPE_EXPONENTS.y), speeds[i + 1] * pow(ratio, flattest))

## Keeps speeds (at travel i / 100, up to [param last]) under stored bounce
## ceilings: how far each FIT_CENTERS point is over its ceiling is taken off,
## blended smoothly between points (a flat cap would leave steps)
static func _apply_ceilings(speeds: PackedFloat64Array, ceilings: Array, last: int) -> void:
	if ceilings.size() != FIT_CENTERS.size():
		return
	var steps := speeds.size() - 1
	var over: Array[float] = []
	var any := false
	for b in FIT_CENTERS.size():
		var ceiling := float(ceilings[b])
		var at := clampi(roundi(FIT_CENTERS[b] * steps), 1, steps)
		var excess := maxf(log(maxf(speeds[at], 0.001)) - ceiling, 0.0) if ceiling < NO_CEILING and at <= last else 0.0
		over.append(excess)
		any = any or excess > 0.0
	if not any:
		return
	for i in range(1, last + 1):
		speeds[i] *= exp(-_mismatch_at(over, float(i) / steps))

## Per FIT_CENTERS point, how much homing in there bounced over the target
## ([param near] and [param bounced]: distance shares summed over approaches;
## [param bounces]: how many bounced in all). Returns the extra slowing per
## point (log speed, 0 where it doesn't bounce too much).
static func bounce_slowing(near: PackedFloat64Array, bounced: PackedFloat64Array, bounces: float) -> Array[float]:
	var slowing: Array[float] = []
	for b in FIT_CENTERS.size():
		var rate := float(bounced[b]) / float(near[b]) if near[b] >= 0.5 else 0.0
		var excess := (rate - BOUNCE_RATE) / (1.0 - BOUNCE_RATE)
		slowing.append(BOUNCE_STEP * clampf(excess, 0.0, 1.0) if bounces >= BOUNCE_MIN and excess > 0.0 else 0.0)
	return slowing

## The average (in log speed, at every travel) of several setups of one
## axis, each [rate, curve]. Returns {rate, curve}.
static func average_setups(setups: Array) -> Dictionary:
	var steps := 100
	var speeds := PackedFloat64Array([0.0])
	for i in range(1, steps + 1):
		var logs := 0.0
		for setup: Array in setups:
			logs += log(maxf(float(setup[0]) * ResponseCurve.evaluate(setup[1], float(i) / steps), 0.001))
		speeds.append(exp(logs / setups.size()))
	for i in range(1, steps + 1):
		speeds[i] = maxf(speeds[i], speeds[i - 1])
	var full := speeds[steps]
	return {"rate": clampf(snappedf(full, 1.0), Benchmark.MIN_SPEED, Benchmark.MAX_SPEED),
		"curve": _curve_from(func(travel: float) -> float: return speeds[roundi(travel * steps)], full)}

## The fitted mismatch at a travel, linear between FIT_CENTERS points
static func _mismatch_at(m: Array[float], travel: float) -> float:
	if travel <= FIT_CENTERS[0]:
		return m[0]
	for b in range(FIT_CENTERS.size() - 1):
		if travel <= FIT_CENTERS[b + 1]:
			return lerpf(m[b], m[b + 1], (travel - FIT_CENTERS[b]) / (FIT_CENTERS[b + 1] - FIT_CENTERS[b]))
	return m[-1]

## True if, between [param from] and [param to], the push toward the target
## eased off and then picked up again while the aim was still more than
## [param short_by] degrees short: a second push, because the first fell short
static func _pushed_again_short(stick: PackedFloat32Array, error: PackedFloat32Array, from: int, to: int,
		direction: float, side: float, short_by: float) -> bool:
	var peak := 0.0
	var low := INF
	var low_short := false
	for j in range(from, to + 1):
		# Push toward the target, averaged over 3 frames
		var push := 0.0
		var count := 0
		for k in range(maxi(j - 1, from), mini(j + 1, to) + 1):
			push += stick[k] * direction
			count += 1
		push /= count
		var dip := maxf(REPUSH_TRAVEL, REPUSH_SHARE * peak)
		if push > peak and low == INF:
			peak = push
		elif peak - push >= dip and push < low:
			# Easing off: remember the lowest point and whether it was short
			low = push
			low_short = error[j] * side > short_by
		elif low != INF and push - low >= maxf(REPUSH_TRAVEL, REPUSH_SHARE * peak):
			if low_short:
				return true
			# Picked up again after reaching the target: start over
			peak = push
			low = INF
	return false

## How an approach that started [param start_radii] away ended:
## "past" if it carried beyond the target's far edge ([param carry] radii past
## its center), "short" if it needed a second push toward the target
## ([param pushed_again]) or came to rest outside the near edge more than
## SHORT_TOLERANCE short ([param remaining] radii to go), otherwise "landed"
static func approach_outcome(start_radii: float, carry: float, remaining: float, pushed_again: bool = false) -> String:
	if carry > 1.0:
		return "past"
	if pushed_again or remaining > maxf(1.0, SHORT_TOLERANCE * start_radii):
		return "short"
	return "landed"

static func _zeros(count: int) -> Array:
	var zeros := []
	zeros.resize(count)
	zeros.fill(0)
	return zeros

static func _analyze_push(t: PackedFloat32Array, error: PackedFloat32Array, stick: PackedFloat32Array,
		start: int, end: int, landing: int, radius: float, axis: int, start_error: float) -> Dictionary:
	var peak := 0.0
	var total := 0.0
	var pinned := 0.0
	for j in range(start, end + 1):
		peak = maxf(peak, absf(stick[j]))
		total += stick[j]
		if absf(stick[j]) >= PIN_TRAVEL:
			pinned += t[j] - (t[j - 1] if j > 0 else 0.0)
	var direction := signf(total)
	var start_distance := absf(start_error)
	var toward := start_distance > radius * 0.5 and direction == signf(start_error)
	var push := {
		"region": region(peak, axis), "direction": direction, "toward": toward, "peak": peak,
		"start_distance": start_distance, "overshoot_region": -1, "overshoot_radii": 0.0,
		"undershoot": false, "creep": false, "pinned_seconds": pinned, "carry_radii": 0.0, "reach": 1.0,
	}
	if not toward:
		return push
	var side := signf(start_error)
	landing = maxi(landing, end)
	# How far past the target's center the push carried, in radii, until the
	# aim came to rest
	for j in range(start, landing + 1):
		push.carry_radii = maxf(push.carry_radii, -error[j] * side / radius)
	push.reach = (start_distance - error[landing] * side) / start_distance
	for j in range(start, landing + 1):
		# How far past the target the aim has gone
		var past := -error[j] * side
		if past > radius:
			var tilt := 0.0
			var k := mini(j, end)
			while k >= start and t[j] - t[k] <= OVERSHOOT_LOOKBACK + maxf(t[j] - t[end], 0.0):
				tilt = maxf(tilt, absf(stick[k]))
				k -= 1
			push.overshoot_region = region(tilt, axis)
			var furthest := past
			for m in range(j, landing + 1):
				furthest = maxf(furthest, -error[m] * side)
			push.overshoot_radii = (furthest - radius) / radius
			return push
	var remaining := error[landing] * side
	if start_distance >= UNDERSHOOT_MIN_START * radius \
			and remaining > maxf(2.0 * radius, UNDERSHOOT_REMAINING * start_distance):
		push.undershoot = true
	elif push.region == 0 and t[end] - t[start] >= CREEP_SECONDS and start_distance - absf(remaining) >= radius * 0.5:
		push.creep = true
	return push

## Everything about one target: per-axis analysis plus time, misses and hit
## area. Extra keys in [param info]: kind, hit, shots (sample index of each
## trigger pull), zone_hit ("critical"/"general").
static func analyze_target(samples: Array, info: Dictionary) -> Dictionary:
	var hit: bool = info.get("hit", false)
	var start: int = clampi(int(info.get("start", 0)), 0, samples.size())
	var end: int = clampi(int(info.get("end", samples.size())), start, samples.size())
	var seconds := 0.0
	for i in range(start, end):
		seconds += float(samples[i].get("delta", 0.0))
	var misses := 0
	for shot: int in info.get("shots", []):
		if not (hit and shot >= end):
			misses += 1
	return {
		"kind": info.get("kind", WIDE), "hit": hit, "zone_hit": str(info.get("zone_hit", "")),
		"seconds": seconds if hit else TARGET_TIMEOUT, "misses": misses + (0 if hit else 1),
		"axes": [analyze_axis(axis_trace(samples, info, 0), 0), analyze_axis(axis_trace(samples, info, 1), 1)],
	}

# --- Controller Sensitivity: adaptive searches ------------------------------------

## Snaps on one axis this round: how many overshot, were pinned, or were
## clean, and the balance between waiting and carrying past (see snap_balance)
static func snap_counts(targets: Array, axis: int) -> Dictionary:
	var counts := {"over": 0, "pinned": 0, "clean": 0, "balance": 0.0}
	var balances := 0.0
	for target: Dictionary in targets:
		if target.kind == TURN:
			continue
		var a: Dictionary = target.axes[axis]
		if counts.has(a.snap):
			counts[a.snap] += 1
			balances += snap_balance(a)
	var total: int = counts.over + counts.pinned + counts.clean
	counts.balance = balances / total if total > 0 else 0.0
	return counts

## One snap's say on the speed, from -1 (slower) to +1 (faster): time spent
## at full tilt (the speed held it back) against how far the aim carried past
## the target (the speed ran away with it). Even clean snaps lean one way or
## the other, so the search always has a direction.
static func snap_balance(axis_result: Dictionary) -> float:
	# (a push's own numbers work too: pinned_seconds, carry_radii)
	return clampf(float(axis_result.pinned_seconds) / PIN_SECONDS - float(axis_result.carry_radii) / CARRY_RADII, -1.0, 1.0)

## Which way a round says the speed should go (-1..1): the average balance
static func snap_signal(counts: Dictionary) -> float:
	return float(counts.get("balance", 0.0))

## Small moves on one axis this round (any target): how many carried past,
## fell short, needed a hard push, and in all
static func fine_counts(targets: Array, axis: int) -> Dictionary:
	var counts := {"past": 0, "short": 0, "hard": 0, "count": 0}
	for target: Dictionary in targets:
		if target.kind == TURN:
			continue
		var fine: Dictionary = target.axes[axis].get("fine", {})
		for key in counts:
			counts[key] += int(fine.get(key, 0))
	return counts

## Which way a round says the center of the stick should go (-1..1): small
## moves that fell short or needed a hard push say faster, ones that carried
## past say slower (PAST_WEIGHT times as loudly), and a round with few small
## moves says less
static func fine_signal(counts: Dictionary) -> float:
	var n := int(counts.get("count", 0))
	if n == 0:
		return 0.0
	var lean := (float(counts.short) + float(counts.get("hard", 0)) - PAST_WEIGHT * float(counts.past)) / n
	return clampf(lean, -1.0, 1.0) * n / (n + 3.0)

## Turns this round: how many overshot the target area
static func turn_counts(targets: Array) -> Dictionary:
	var counts := {"over": 0, "turns": 0}
	for target: Dictionary in targets:
		if target.kind != TURN or target.axes[0].moves.reduce(func(a, b): return a + b, 0) == 0:
			continue
		counts.turns += 1
		if target.axes[0].first_push_overshoot:
			counts.over += 1
	return counts

## Which way a round says the max turn speed should go: settles where the
## share of turns that overshoot equals the style's allowance
static func turn_signal(counts: Dictionary, style: String) -> float:
	if counts.turns == 0:
		return 0.0
	var allowed: float = STYLES.get(style, 0.2)
	var share: float = float(counts.over) / counts.turns
	return (allowed - share) / maxf(allowed, 1.0 - allowed)

static func new_search(start: float, low: float, high: float, rounds: Vector2i, gain: float) -> Dictionary:
	return {"speed": clampf(start, low, high), "speeds": [clampf(start, low, high)], "signals": [],
		"low": low, "high": high, "min_rounds": rounds.x, "max_rounds": rounds.y, "gain": gain, "done": false}

## The gain for the next move of a search
static func search_gain(search: Dictionary) -> float:
	return float(search.gain) / (1.0 + GAIN_DECAY * search_reversals(search) + ROUND_DECAY * search.signals.size())

## How many times a search has turned back
static func search_reversals(search: Dictionary) -> int:
	var reversals := 0
	var last := 0.0
	var speeds: Array = search.speeds
	for i in range(1, speeds.size()):
		var move := log(float(speeds[i]) / float(speeds[i - 1]))
		if absf(move) < 0.001:
			continue
		if last != 0.0 and signf(move) != signf(last):
			reversals += 1
		last = move
	return reversals

## Moves a search by one round's signal (-1..1)
static func search_step(search: Dictionary, push: float) -> Dictionary:
	var next := search.duplicate(true)
	var speed := clampf(float(search.speed) * exp(search_gain(search) * clampf(push, -1.0, 1.0)), search.low, search.high)
	next.signals.append(push)
	next.speed = speed
	next.speeds.append(speed)
	var rounds: int = next.signals.size()
	var settled: bool = rounds >= int(next.min_rounds)
	if settled:
		var ups := 0
		var downs := 0
		for i in range(rounds - 2, rounds + 1):
			var move := log(float(next.speeds[i]) / float(next.speeds[i - 1]))
			settled = settled and absf(move) < SETTLED_MOVE
			ups += 1 if move > 0.001 else 0
			downs += 1 if move < -0.001 else 0
		settled = settled and not (ups == 3 or downs == 3)
	next.done = settled or rounds >= next.max_rounds
	return next

## A search's result: the average (in log speed) of its second half, which
## evens out the last few rounds' noise
static func search_result(search: Dictionary) -> float:
	var speeds: Array = search.speeds
	var from := speeds.size() / 2
	var total := 0.0
	for i in range(from, speeds.size()):
		total += log(float(speeds[i]))
	return exp(total / (speeds.size() - from))

## How much the search can still move per round, as a fraction (for the HUD)
static func search_step_size(search: Dictionary) -> float:
	return exp(search_gain(search) * 0.5) - 1.0

# --- Curves -------------------------------------------------------------------------

## The curve exponent that gives [param fine] °/s at FINE_TRAVEL when full
## tilt gives [param full] °/s (1 = Linear, 2 = Precision; see
## Benchmark.shape_curve), within EXPONENT_LIMITS
static func exponent_for(fine: float, full: float) -> float:
	if fine <= 0.0 or full <= 0.0:
		return 1.0
	return clampf(snappedf(log(fine / full) / log(FINE_TRAVEL), 0.05), EXPONENT_LIMITS.x, EXPONENT_LIMITS.y)

## The center of the stick against Linear: the speed at FINE_TRAVEL over what
## Linear gives there (1 = Linear, 0.5 = curve 1.5, 0.25 = Precision). The
## curve searches move this, so a search with nothing to go on keeps its shape
## while the full-tilt speed scales it.
static func center_ratio(exponent: float) -> float:
	return pow(FINE_TRAVEL, exponent - 1.0)

static func exponent_of_ratio(ratio: float) -> float:
	return clampf(snappedf(1.0 + log(maxf(ratio, 0.001)) / log(FINE_TRAVEL), 0.05), EXPONENT_LIMITS.x, EXPONENT_LIMITS.y)

## The fine-aim speed (at FINE_TRAVEL) of a curve shape
static func fine_speed(full: float, exponent: float) -> float:
	return full * Benchmark.shape_response(FINE_TRAVEL, exponent)

## One axis's aiming curve: [param full] °/s at full tilt, shaped by
## [param exponent]. {rate, curve}
static func axis_curve(full: float, exponent: float) -> Dictionary:
	return {"rate": clampf(snappedf(full, 1.0), Benchmark.MIN_SPEED, Benchmark.MAX_SPEED), "curve": Benchmark.shape_curve(exponent)}

## Speed (°/s) at a stick travel for the general left/right curve: the aiming
## shape up to [param aim_speed] at full tilt, easing above BOOST_START into a
## ramp up to [param turn_speed] at full tilt (the turn boost)
static func general_speed(travel: float, aim_speed: float, turn_speed: float, exponent: float = 1.0) -> float:
	var boost := clampf((travel - BOOST_START) / (1.0 - BOOST_START), 0.0, 1.0)
	return aim_speed * Benchmark.shape_response(travel, exponent) + maxf(turn_speed - aim_speed, 0.0) * boost * boost

## The general left/right setup from Controller Sensitivity:
## {rate (full tilt), curve}
static func general_curve(aim_speed: float, turn_speed: float, exponent: float = 1.0) -> Dictionary:
	aim_speed = snappedf(aim_speed, 1.0)
	turn_speed = snappedf(maxf(turn_speed, aim_speed), 5.0)
	if turn_speed <= aim_speed * 1.01:
		return axis_curve(aim_speed, exponent)
	return {"rate": turn_speed, "curve": _curve_from(func(travel: float) -> float: return general_speed(travel, aim_speed, turn_speed, exponent), turn_speed)}

## Stick travels a generated curve is stored at (PadForge points)
const CURVE_POINTS: Array[float] = [0.05, 0.1, 0.15, 0.2, 0.25, 0.3, 0.35, 0.4, 0.45, 0.5, 0.55, 0.6, 0.65, 0.7, 0.75, 0.8, 0.85, 0.9, 0.95]

static func _curve_from(speed_at: Callable, full: float) -> String:
	var points := PackedVector2Array([Vector2.ZERO])
	for travel in CURVE_POINTS:
		points.append(Vector2(travel, clampf(speed_at.call(travel) / full, 0.0, 1.0)))
	points.append(Vector2.ONE)
	return ResponseCurve.normalize(ResponseCurve.serialize(points))

# --- Controller Aim Test: curve refinement ---------------------------------------

## Evidence per stick region of one axis, summed over analyzed targets
static func region_evidence(targets: Array, axis: int) -> Array[Dictionary]:
	var evidence: Array[Dictionary] = []
	for k in region_count(axis):
		evidence.append({"moves": 0, "overshoots": 0, "undershoots": 0, "corrections": 0, "creeps": 0, "pinned": 0,
			"past": 0, "short": 0, "landed": 0, "reach_logs": 0.0, "reaches": 0, "reach_w": 0.0, "reach_wy": 0.0, "bounces": 0})
	for target: Dictionary in targets:
		var a: Dictionary = target.axes[axis]
		for k in region_count(axis):
			for key in ["moves", "overshoots", "undershoots", "corrections", "creeps", "pinned", "past", "short", "landed", "reaches", "bounces"]:
				evidence[k][key] += int(a.get(key, _zeros(region_count(axis)))[k])
			for key in ["reach_logs", "reach_w", "reach_wy"]:
				evidence[k][key] += float(a.get(key, _zeros(region_count(axis)))[k])
	return evidence

## Share of hits on the critical area among fine-aim targets (-1 if none)
static func critical_share(targets: Array) -> Dictionary:
	var hits := 0
	var critical := 0
	for target: Dictionary in targets:
		if target.hit and target.kind == FINE:
			hits += 1
			if target.zone_hit == "critical":
				critical += 1
	return {"share": float(critical) / hits if hits > 0 else -1.0, "hits": hits}

## How far first pushes made in a region got on average (1 = onto the
## target; 0 if there were too few)
static func average_reach(evidence: Dictionary) -> float:
	return exp(float(evidence.reach_wy) / float(evidence.reach_w)) if float(evidence.get("reach_w", 0.0)) >= 0.5 else 0.0

## How much few (or many) critical hits on fine-aim targets shift fine aim's
## mismatch (+ slower)
static func precision_shift(critical: Dictionary) -> float:
	if float(critical.share) < 0.0 or int(critical.hits) < MIN_CENTER_HITS:
		return 0.0
	return PRECISION_SHIFT * (CRITICAL_TARGET_SHARE - float(critical.share))

## Applies per-region factors to one axis's setup: each region's speed
## increase is scaled by its factor, blended smoothly between regions.
## With [param hold_full] (left/right only), full tilt stays at that speed:
## the max turn speed belongs to Controller Sensitivity, so the turn boost
## (above BOOST_START) only reshapes to meet it from wherever the aiming
## part of the curve now ends.
## Returns {rate (new full tilt), curve, factors}.
static func refine_axis(rate: float, curve: String, factors: Array[float], axis: int, hold_full: float = -1.0) -> Dictionary:
	var held := axis == 0 and hold_full > 0.0
	if held:
		factors = factors.duplicate()
		# The boost region follows the flicks region; its top is pinned below
		factors[3] = factors[2]
	var edges: Array = REGION_EDGES[axis]
	var centers := []
	for k in factors.size():
		centers.append((float(edges[k]) + float(edges[k + 1])) / 2.0)
	var steps := 100
	var speeds := PackedFloat64Array([0.0])
	var before := 0.0
	for i in steps:
		var a := float(i) / steps
		var b := float(i + 1) / steps
		var now := rate * ResponseCurve.evaluate(curve, b)
		var middle := (a + b) / 2.0
		speeds.append(speeds[-1] + (now - before) * _blend(factors, centers, middle))
		before = now
	if held:
		var from := roundi(BOOST_START * steps)
		var start_speed := speeds[from]
		var top := maxf(hold_full, start_speed / BOOST_START)
		var span := speeds[steps] - start_speed
		for i in range(from + 1, steps + 1):
			var share := float(i - from) / (steps - from)
			speeds[i] = start_speed + ((speeds[i] - start_speed) / span if span > 0.001 else share) * (top - start_speed)
		factors = factors.duplicate()
		factors[3] = 1.0
	var full := speeds[steps]
	var new_curve := _curve_from(func(travel: float) -> float: return speeds[roundi(travel * steps)], full)
	return {"rate": clampf(snappedf(full, 1.0), Benchmark.MIN_SPEED, Benchmark.MAX_SPEED), "curve": new_curve, "factors": factors}

## A region factor blended linearly (in log) between region centers
static func _blend(factors: Array[float], centers: Array, travel: float) -> float:
	if travel <= centers[0]:
		return factors[0]
	for k in range(1, centers.size()):
		if travel <= centers[k]:
			var w := (travel - float(centers[k - 1])) / (float(centers[k]) - float(centers[k - 1]))
			return exp(lerpf(log(factors[k - 1]), log(factors[k]), w))
	return factors[-1]

## Largest change in speed at any stick position (from 15% travel; below that
## speeds are too small for a percentage to mean much) between two setups of
## one axis
static func axis_difference(rate_a: float, curve_a: String, rate_b: float, curve_b: String) -> float:
	var largest := 0.0
	for i in range(3, 21):
		var travel := i / 20.0
		var a := rate_a * ResponseCurve.evaluate(curve_a, travel)
		var b := rate_b * ResponseCurve.evaluate(curve_b, travel)
		largest = maxf(largest, absf(a - b) / maxf(maxf(a, b), 1.0))
	return largest

## One line explaining a region's change this round ([param result] in place
## of the change, if given)
static func describe_region(k: int, evidence: Dictionary, factor: float, result: String = "") -> String:
	var parts: Array[String] = []
	var items := [["bounces", "bounce back over the target", "bounces back and forth over the target"],
		["corrections", "quick turn back", "quick turns back"], ["creeps", "slow creep", "slow creeps"],
		["pinned", "long hold at full tilt", "long holds at full tilt"]]
	if k == 3:
		# The turn boost goes by turns that carried past, not approaches
		items.push_front(["overshoots", "turn carried past", "turns carried past"])
	for item in items:
		var count := int(evidence.get(item[0], 0))
		if count > 0:
			parts.append("%d %s" % [count, item[1] if count == 1 else item[2]])
	var approaches := int(evidence.get("past", 0)) + int(evidence.get("short", 0)) + int(evidence.get("landed", 0))
	var reach := average_reach(evidence)
	if k != 3 and reach > 0.0:
		parts.push_front("first pushes %s" % ("got %d%% of the way" % roundi(reach * 100.0) if reach < 0.995 else ("carried %d%% past" % roundi((reach - 1.0) * 100.0) if reach > 1.005 else "got right there")))
	if k != 3 and approaches > 0:
		parts.push_front("of %d approaches %d carried past, %d fell short, %d landed" % [approaches, int(evidence.past), int(evidence.short), int(evidence.landed)])
	var found := "%s (%d moves)" % [", ".join(parts), int(evidence.moves)] if not parts.is_empty() \
		else "nothing to go on (%d moves)" % int(evidence.moves)
	if not result.is_empty():
		return "%s: %s → %s" % [REGION_NAMES[k], found, result]
	result = "unchanged"
	if factor < 0.995:
		result = "%d%% slower" % maxi(roundi((1.0 - factor) * 100.0), 1)
	elif factor > 1.005:
		result = "%d%% faster" % maxi(roundi((factor - 1.0) * 100.0), 1)
	return "%s: %s → %s" % [REGION_NAMES[k], found, result]

# --- Scoring a round ---------------------------------------------------------------

## Time, misses and hit areas of analyzed targets
static func summarize(targets: Array) -> Dictionary:
	var seconds := 0.0
	var misses := 0
	var hits := 0
	var critical := 0
	for target: Dictionary in targets:
		seconds += float(target.seconds)
		misses += int(target.misses)
		if target.hit:
			hits += 1
			if target.zone_hit == "critical":
				critical += 1
	return {"targets": targets.size(), "hits": hits, "seconds": seconds, "misses": misses,
		"critical_hits": critical, "general_hits": hits - critical}
