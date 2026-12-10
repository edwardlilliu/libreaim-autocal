class_name SensitivityBenchmark
extends RefCounted
## Small, transparent candidate search; thresholds are prototype defaults.
## All scored blocks require the same number of hits.

const LINEAR := "linear"
const PRECISION := "precision"

const MIN_SPEED: float = 1.0
const MAX_SPEED: float = 720.0
## Independent controller default: a half turn in one second at full stick.
const DEFAULT_SPEED: float = 180.0
## Keep sensitivity trials readable without changing the original precision test.
const TARGET_RADIUS_RATIO: float = 0.035
const MIN_IMPROVEMENT: float = 0.05
const MAX_EXTRA_SHOTS: int = 1
const HITS_PER_STAGE: int = 1
const TARGET_COUNT: int = HITS_PER_STAGE * 3
const ROUND_TIMEOUT: float = 10.0
const VERSION: int = 4

static func resolve_speed(value: Variant) -> float:
	if not (value is float or value is int) or not is_finite(float(value)) or float(value) <= 0.0:
		return DEFAULT_SPEED
	return clampf(float(value), MIN_SPEED, MAX_SPEED)

## Both axes reach their own maximum at full tilt along that axis.
## The curve shapes each axis on its own, the way PadForge (and DS4Windows)
## apply a stick curve, so what is tuned here is what an exported profile
## gives. Precision squares each axis's travel; off-axis aim bends toward the
## stronger axis, as it does in those mappers.
static func response(stick: Vector2, curve: String) -> Vector2:
	var input := stick.limit_length(1.0)
	if curve == PRECISION:
		return Vector2(input.x * absf(input.x), input.y * absf(input.y))
	return input

static func scale_rates(rates: Vector2, horizontal: float) -> Vector2:
	var speed := resolve_speed(horizontal)
	return Vector2(speed, clampf(rates.y * speed / rates.x, MIN_SPEED, MAX_SPEED))

static func turn_around_hint(horizontal_speed: float) -> String:
	var seconds := String.num(180.0 / resolve_speed(horizontal_speed), 2).trim_suffix(".0")
	var unit := "second" if seconds == "1" else "seconds"
	return "Hold the right stick all the way to either side to turn around (180°) in %s %s." % [seconds, unit]

static func candidates(baseline: float) -> Array[float]:
	var values: Array[float] = []
	baseline = resolve_speed(baseline)
	# A legacy mouse-derived speed can be only 22 degrees/second. A narrow
	# search around that value never reaches usable controller speeds.
	var search_center := DEFAULT_SPEED if baseline < DEFAULT_SPEED * 0.5 else baseline
	for candidate in [baseline, search_center * 0.8, search_center * 1.2]:
		var speed := clampf(candidate, MIN_SPEED, MAX_SPEED)
		if not values.has(speed):
			values.append(speed)
	return values

static func result(speed: float, elapsed: float, shots: int, hits: int, times: Array[float], controller: String = "", controller_guid: String = "") -> Dictionary:
	var accuracy := float(hits) / shots if shots > 0 else 0.0

	var completed := hits == TARGET_COUNT and shots >= hits and elapsed > 0.0 and elapsed <= ROUND_TIMEOUT
	return {
		"speed": speed, "seconds": elapsed, "shots": shots, "hits": hits,
		"accuracy": accuracy,
		"target_seconds": times.duplicate(),
		"valid": completed,
		"controller": controller,
		"controller_guid": controller_guid,
		"tested_setting": speed,
		"elapsed_time" : elapsed,
		"completed": completed
	}

## For completed rounds only. Three hits in four shots costs 4/3 of the elapsed time.
static func adjusted_seconds(entry: Dictionary) -> float:
	return float(entry.seconds) / float(entry.accuracy)

static func improves(candidate: Dictionary, baseline: Dictionary) -> bool:
	if not candidate.get("valid", false) or not baseline.get("valid", false):
		return false
	return int(candidate.shots) <= int(baseline.shots) + MAX_EXTRA_SHOTS \
		and adjusted_seconds(candidate) <= adjusted_seconds(baseline) * (1.0 - MIN_IMPROVEMENT)

static func choose(results: Array[Dictionary], baseline_speed: float) -> Dictionary:
	var baseline: Dictionary = {}
	for entry in results:
		if is_equal_approx(float(entry.speed), baseline_speed):
			baseline = entry
	if not baseline.get("valid", false):
		return {}
	var best := baseline
	for entry in results:
		if improves(entry, baseline) and adjusted_seconds(entry) < adjusted_seconds(best):
			best = entry
	return best
