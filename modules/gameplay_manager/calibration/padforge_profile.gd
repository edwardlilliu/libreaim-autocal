extends RefCounted
## PadForge 6.1 ProfileTransfer reads a ZIP with one serialized ProfileData.
## No device GUIDs, macros, controller history or external packages are needed.

const FILENAME := "LibreAim-Right-Stick.pfprofile"
const ENTRY := "profile.xml"

# An authoritative slot needs all bindings. Abstract Gamepad sources resolve
# when the player assigns a controller, including one on a different machine.
const PASSTHROUGH := [
	"ButtonA", "ButtonB", "ButtonX", "ButtonY", "ButtonBack", "ButtonStart", "ButtonGuide",
	"LeftShoulder", "RightShoulder", "LeftTrigger", "RightTrigger",
	"DPadUp", "DPadDown", "DPadLeft", "DPadRight",
]
const STICKS := {
	"LeftThumbButton": "LeftStick", "RightThumbButton": "RightStick",
	"LeftThumbAxisX": "LeftStickX", "LeftThumbAxisY": "LeftStickY",
	"RightThumbAxisX": "RightStickX", "RightThumbAxisY": "RightStickY",
}

static func _row(target: String, source: String) -> String:
	return '      <Row Target="%s"><Source Descriptor="Gamepad %s" /></Row>\n' % [target, source]

static func _points(curve: String, custom: String) -> String:
	if curve == "linear":
		return "0,0;1,1"
	if curve == "precision":
		# Match the 16 intervals used by PadForge's ImportBuilder.CurvePoints.
		var points := PackedStringArray()
		for i in range(17):
			var x := i / 16.0
			points.append("%s,%s" % [String.num(x, 4), String.num(x * x, 8)])
		return ";".join(points)
	# Per-axis calibration records can already carry PadForge control points.
	# Keep malformed data and extra target assignments out of WorkshopCurves.
	var pairs := custom.split(";")
	if pairs.size() < 2:
		return ""
	for pair in pairs:
		var values := pair.split(",")
		if values.size() != 2:
			return ""
		for value in values:
			if not value.is_valid_float() or not is_finite(value.to_float()):
				return ""
	return custom

static func _profile_xml(settings: Dictionary) -> String:
	var horizontal: String = settings.response_curve
	var vertical: String = settings.get("vertical_response_curve", horizontal)
	var x := _points(horizontal, settings.get("curve_points", ""))
	var y := _points(vertical, settings.get("vertical_curve_points", settings.get("curve_points", "")))
	if x.is_empty() or y.is_empty():
		return ""
	var rows := ""
	for target: String in PASSTHROUGH:
		rows += _row(target, target)
	for target: String in STICKS:
		rows += _row(target, STICKS[target])
	# PadForge applies the normalized curves on assignment. Full-stick camera
	# speeds belong to the game, so show them in the name instead of scaling input.
	var preset := horizontal.capitalize() if horizontal == vertical and horizontal in ["linear", "precision"] else "Custom"
	var name := "LibreAim - %s (%s x %s deg/s)" % [preset, String.num(settings.yaw_deg_per_s, 3), String.num(settings.pitch_deg_per_s, 3)]
	var curves := "RightThumbAxisX=%s|RightThumbAxisY=%s" % [x, y]
	return ('<?xml version="1.0" encoding="utf-8"?>\n'
		+ '<ProfileData>\n'
		+ '  <Name>%s</Name>\n' % name.xml_escape()
		+ '  <ProfileSlotMappingSets>\n'
		+ '    <MappingSet Authoritative="true" WorkshopCurves="%s">\n' % curves.xml_escape(true)
		+ rows
		+ '    </MappingSet>\n'
		+ '  </ProfileSlotMappingSets>\n'
		+ '  <ProfileMacros />\n'
		+ '  <ProfileSlotCreated><Created>true</Created></ProfileSlotCreated>\n'
		+ '  <ProfileSlotEnabled><Enabled>true</Enabled></ProfileSlotEnabled>\n'
		+ '  <ProfileSlotControllerTypes><Type>0</Type></ProfileSlotControllerTypes>\n'
		+ '  <ProfileSlotProfileIds><Id>xbox-series-xs-bt</Id></ProfileSlotProfileIds>\n'
		+ '</ProfileData>\n')

static func write(path: String, settings: Dictionary) -> Error:
	var xml := _profile_xml(settings)
	if xml.is_empty():
		return ERR_INVALID_DATA
	var archive := ZIPPacker.new()
	var err := archive.open(path)
	if err != OK:
		return err
	err = archive.start_file(ENTRY)
	if err == OK:
		err = archive.write_file(xml.to_utf8_buffer())
		var entry_error := archive.close_file()
		if err == OK:
			err = entry_error
	var close_error := archive.close()
	return close_error if err == OK else err
