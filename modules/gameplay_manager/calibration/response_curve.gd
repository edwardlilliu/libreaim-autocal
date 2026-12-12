extends RefCounted
## Stick response curves as control points, in PadForge's format:
## "0,0;0.333,0.210;0.667,0.580;1,1" (x = stick travel after the deadzone,
## y = fraction of full turn speed, both 0..1).
##
## Parsing, serializing and evaluation follow PadForge's CurveLut exactly
## (Fritsch-Carlson monotone cubic spline sampled into a 256-entry lookup
## table with linear interpolation between entries), so a curve string gives
## the same response here as it does once imported into PadForge.

const LUT_SIZE := 256
## Stick-travel positions used to describe a curve with a few values
const KNOTS: Array[float] = [0.0, 0.25, 0.5, 0.75, 1.0]

static var _luts: Dictionary = {}

## True for a point list ("x,y;x,y;..."), as opposed to "linear"/"precision"
static func is_points(curve: Variant) -> bool:
	if not curve is String or not ";" in curve:
		return false
	var count := 0
	for pair: String in (curve as String).split(";", false):
		var parts := pair.split(",")
		if parts.size() == 2 and parts[0].is_valid_float() and parts[1].is_valid_float() \
				and is_finite(parts[0].to_float()) and is_finite(parts[1].to_float()):
			count += 1
	return count >= 2

## Control points, sorted, clamped to 0..1, with (0,0) and (1,1) added when the
## list doesn't reach the ends (PadForge's rules)
static func parse(curve: String) -> PackedVector2Array:
	var points: Array[Vector2] = []
	for pair: String in curve.split(";", false):
		var parts := pair.split(",")
		if parts.size() != 2 or not parts[0].is_valid_float() or not parts[1].is_valid_float():
			continue
		var x := parts[0].to_float()
		var y := parts[1].to_float()
		if is_finite(x) and is_finite(y):
			points.append(Vector2(clampf(x, 0.0, 1.0), clampf(y, 0.0, 1.0)))
	if points.size() < 2:
		return PackedVector2Array([Vector2.ZERO, Vector2.ONE])
	points.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
	if points[0].x > 0.001:
		points.insert(0, Vector2.ZERO)
	if points[-1].x < 0.999:
		points.append(Vector2.ONE)
	return PackedVector2Array(points)

## PadForge's text form: three decimals, "x,y" pairs joined by ";"
static func serialize(points: PackedVector2Array) -> String:
	if points.size() < 2:
		return "0.000,0.000;1.000,1.000"
	var parts := PackedStringArray()
	for point in points:
		parts.append("%.3f,%.3f" % [point.x, point.y])
	return ";".join(parts)

## The canonical stored form of a point list, or "linear" when it is a
## straight line
static func normalize(curve: String) -> String:
	var points := parse(curve)
	if points.size() == 2 and points[0].is_zero_approx() and points[1].is_equal_approx(Vector2.ONE):
		return "linear"
	return serialize(points)

## Output (0..1) for stick travel (0..1) on one axis
static func evaluate(curve: String, travel: float) -> float:
	travel = clampf(travel, 0.0, 1.0)
	if curve == "linear" or curve.is_empty():
		return travel
	if curve == "precision":
		return travel * travel
	if _luts.has(curve):
		return lookup(_luts[curve], travel)
	if not is_points(curve):
		return travel
	return lookup(_lut(curve), travel)

## The curve's values at the given stick-travel positions
static func sample(curve: String, xs: Array[float] = KNOTS) -> PackedVector2Array:
	var points := PackedVector2Array()
	for x in xs:
		points.append(Vector2(x, evaluate(curve, x)))
	return points

## A point list for any curve (presets sampled at quarter steps), in PadForge's
## text form
static func to_points_string(curve: String) -> String:
	if is_points(curve):
		return serialize(parse(curve))
	if curve == "precision":
		return serialize(sample(curve, [0.0, 0.25, 0.5, 0.75, 1.0]))
	return serialize(PackedVector2Array([Vector2.ZERO, Vector2.ONE]))

static func lookup(lut: PackedFloat64Array, travel: float) -> float:
	var position := clampf(travel, 0.0, 1.0) * (lut.size() - 1)
	var index := int(position)
	if index >= lut.size() - 1:
		return lut[lut.size() - 1]
	return lut[index] + (position - index) * (lut[index + 1] - lut[index])

static func _lut(curve: String) -> PackedFloat64Array:
	if not _luts.has(curve):
		if _luts.size() > 64:
			_luts.clear()
		_luts[curve] = build_lut(parse(curve))
	return _luts[curve]

## Fritsch-Carlson monotone cubic spline through the points, sampled at
## LUT_SIZE evenly spaced stick positions (a direct port of PadForge's
## CurveLut.BuildSplineLut)
static func build_lut(points: PackedVector2Array) -> PackedFloat64Array:
	var lut := PackedFloat64Array()
	lut.resize(LUT_SIZE)
	var n := points.size()
	if n < 2:
		for i in LUT_SIZE:
			lut[i] = float(i) / (LUT_SIZE - 1)
		return lut
	var dk := PackedFloat64Array()
	dk.resize(n - 1)
	for i in n - 1:
		var dx := points[i + 1].x - points[i].x
		dk[i] = (points[i + 1].y - points[i].y) / dx if dx > 1e-12 else 0.0
	var m := PackedFloat64Array()
	m.resize(n)
	m[0] = dk[0]
	m[n - 1] = dk[n - 2]
	for i in range(1, n - 1):
		m[i] = 0.0 if dk[i - 1] * dk[i] <= 0.0 else (dk[i - 1] + dk[i]) / 2.0
	for i in n - 1:
		if absf(dk[i]) < 1e-12:
			m[i] = 0.0
			m[i + 1] = 0.0
		else:
			var a := m[i] / dk[i]
			var b := m[i + 1] / dk[i]
			var s := a * a + b * b
			if s > 9.0:
				var t := 3.0 / sqrt(s)
				m[i] = t * a * dk[i]
				m[i + 1] = t * b * dk[i]
	for i in LUT_SIZE:
		var x := clampf(float(i) / (LUT_SIZE - 1), 0.0, 1.0)
		var seg := 0
		for j in n - 1:
			if x >= points[j].x:
				seg = j
		if seg >= n - 1:
			seg = n - 2
		var seg_dx := points[seg + 1].x - points[seg].x
		if seg_dx < 1e-12:
			lut[i] = points[seg].y
			continue
		var t := (x - points[seg].x) / seg_dx
		var t2 := t * t
		var t3 := t2 * t
		lut[i] = clampf(
			(2 * t3 - 3 * t2 + 1) * points[seg].y
			+ (t3 - 2 * t2 + t) * seg_dx * m[seg]
			+ (-2 * t3 + 3 * t2) * points[seg + 1].y
			+ (t3 - t2) * seg_dx * m[seg + 1], 0.0, 1.0)
	return lut
