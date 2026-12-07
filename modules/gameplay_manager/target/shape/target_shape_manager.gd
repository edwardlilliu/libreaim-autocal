class_name TargetShapeManager
extends Node
## Manages switching and controling the target shape

signal hitted(damage: float)
signal zone_hitted(zone: StringName) ## "critical" or "general"

const SPHERE_SHAPE := "res://modules/gameplay_manager/target/shape/sphere/target_shape_sphere.tscn"
const CAPSULE_SHAPE := "res://modules/gameplay_manager/target/shape/capsule/target_shape_capsule.tscn"

var size: Vector2

var _this_shape: TargetShape

func init(new_size: Vector2, shape: PackedScene = null) -> void:
	if shape == null:
		# Round targets get a critical area; taller ones stay capsules
		shape = load(SPHERE_SHAPE if is_sphere(new_size) else CAPSULE_SHAPE)
	size = new_size
	_this_shape = shape.instantiate()
	$"..".add_child(_this_shape)
	var color: Color = SaveManager.settings.get_data("video_world", "target_color")
	_this_shape.init(size, color)
	_this_shape.zone_hitted.connect(zone_hitted.emit)
	_this_shape.hitted.connect(_on_hitbox_hitted)
	SaveManager.settings.data_updated.connect(_on_settings_data_updated)

## A [radius, height] size describes a sphere when the height is no more than
## twice the radius (a capsule that short is drawn as a sphere anyway)
static func is_sphere(target_size: Vector2) -> bool:
	return target_size.y <= target_size.x * 2.0 + 0.0001

func _on_settings_data_updated(category: String, id: String, value: Variant) -> void:
	if category == "video_world" and id == "target_color":
		_this_shape.set_target_material(value)

func _on_hitbox_hitted(damage: float) -> void:
	hitted.emit(damage)
