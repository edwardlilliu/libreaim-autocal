extends RefCounted
## One portable measurement record and one DS4Windows profile for PadForge.
const Benchmark = preload("res://modules/gameplay_manager/calibration/sensitivity_benchmark.gd")

static func look_settings(rates: Vector2, curve: String) -> Dictionary:
	return {
		"aim_stick": "right",
		"yaw_deg_per_s": rates.x,
		"pitch_deg_per_s": rates.y,
		"response_curve": curve,
		"axis_exponent": 2 if curve == Benchmark.PRECISION else 1,
		"half_turn_seconds": 180.0 / rates.x,
	}

static func report(rates: Vector2, curve: String, source: String, profile: Dictionary = {}, traces: Array = []) -> Dictionary:
	var record := {
		"format": "libreaim.sensitivity", "schema_version": 2,
		"exported_at_utc": Time.get_datetime_string_from_system(true) + "Z",
		"settings_source": source, "settings": look_settings(rates, curve),
	}
	# Older comparison formats did not capture independent axes or the curve.
	if profile.get("method") != "quick_comparison" or not profile.has("original_vertical_speed"):
		return record
	var baseline := Vector2(profile.original_speed, profile.original_vertical_speed)
	var rounds: Array[Dictionary] = []
	for entry: Dictionary in profile.search:
		var tested := Benchmark.scale_rates(baseline, entry.speed)
		rounds.append({
			"yaw_deg_per_s": tested.x, "pitch_deg_per_s": tested.y,
			"elapsed_seconds": entry.seconds, "shots": entry.shots, "hits": entry.hits,
			"misses": int(entry.shots) - int(entry.hits), "accuracy": entry.accuracy,
			# Hits on the targets' critical / general areas (null in profiles saved
			# before hit areas existed)
			"critical_hits": entry.get("critical_hits"), "general_hits": entry.get("general_hits"),
			"completed": entry.valid, "target_seconds": entry.target_seconds,
			"adjusted_seconds": Benchmark.adjusted_seconds(entry) if entry.valid else null,
		})
	record["comparison"] = {
		"method": profile.method, "validated": profile.validated, "seed": profile.seed,
		"controller_name": profile.controller_name, "controller_guid": profile.controller_guid,
		"baseline": look_settings(baseline, profile.response_curve),
		"selected": look_settings(Vector2(profile.recommended_speed, profile.recommended_vertical_speed), profile.response_curve),
		"rounds": rounds,
	}
	if not traces.is_empty():
		record.comparison["sample_units"] = {
			"time": "wall seconds since round start, including pauses",
			"raw_x/y": "normalized stick axes", "processed_x/y": "normalized axes after deadzone and response",
			"yaw_before/after": "radians", "pitch_before/after": "radians",
			"sensitivity": "yaw degrees/second", "vertical_sensitivity": "pitch degrees/second",
		}
		record.comparison["frame_samples_by_speed"] = traces
	return record

static func padforge_xml(settings: Dictionary) -> String:
	# The game owns camera velocity. Only the normalized stick response goes into the mapper.
	var mode := "quadratic" if settings.response_curve == Benchmark.PRECISION else "linear"
	return ('<?xml version="1.0" encoding="utf-8"?>\n'
		+ '<DS4Windows config_version="5">\n'
		+ '  <!-- Full-stick camera targets in the game: yaw %.3f deg/s, pitch %.3f deg/s. -->\n' % [settings.yaw_deg_per_s, settings.pitch_deg_per_s]
		+ '  <OutputContDevice>X360</OutputContDevice>\n'
		+ '  <RSOutputCurveMode>%s</RSOutputCurveMode>\n' % mode
		+ '</DS4Windows>\n')

## Publish the native PadForge profile alongside the JSON and legacy XML only
## when all three writes succeed.
static func write_bundle(record: Dictionary, export_root: String = "user://exports") -> Dictionary:
	const PadForgeProfile = preload("res://modules/gameplay_manager/calibration/padforge_profile.gd")
	var err := DirAccess.make_dir_recursive_absolute(export_root)
	if err != OK:
		return {"error": err}
	var stamp := Time.get_datetime_string_from_system(true).replace(":", "-")
	var name := "sensitivity-%s-%s" % [stamp, ResourceUID.id_to_text(ResourceUID.create_id()).trim_prefix("uid://")]
	var target := export_root.path_join(name)
	var staging := target + ".partial"
	err = DirAccess.make_dir_absolute(staging)
	if err != OK:
		return {"error": err}
	var files := {
		"sensitivity.json": JSON.stringify(record, "\t", false, true) + "\n",
		"LibreAim-Right-Stick.xml": padforge_xml(record.settings),
	}
	for filename: String in files:
		var f := FileAccess.open(staging.path_join(filename), FileAccess.WRITE)
		if f == null:
			err = FileAccess.get_open_error()
			break
		if not f.store_string(files[filename]):
			err = ERR_FILE_CANT_WRITE
		f.flush()
		if err == OK:
			err = f.get_error()
		f.close()
		if err != OK:
			break
	if err == OK:
		err = PadForgeProfile.write(staging.path_join(PadForgeProfile.FILENAME), record.settings)
	if err == OK:
		err = DirAccess.rename_absolute(staging, target)
	if err != OK:
		for filename: String in files.keys() + [PadForgeProfile.FILENAME]:
			var path := staging.path_join(filename)
			if FileAccess.file_exists(path):
				DirAccess.remove_absolute(path)
		DirAccess.remove_absolute(staging)
		return {"error": err}
	return {"error": OK, "path": ProjectSettings.globalize_path(target)}

static func export_and_reveal(record: Dictionary) -> String:
	var receipt := write_bundle(record)
	if receipt.error != OK:
		return "Could not export (%s). You can retry." % error_string(receipt.error)
	if DisplayServer.get_name() != "headless":
		OS.shell_open(receipt.path)
	return "Exported PadForge (.pfprofile), JSON and XML to %s" % receipt.path
