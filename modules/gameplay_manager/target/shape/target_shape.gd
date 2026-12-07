@abstract
class_name TargetShape
extends CollisionShape3D
## Manages the shape of a Target[br]
## - Target CollisionShape3D shape[br]
## - Target MeshInstance3D[br]
## - Target MeshInstance3D Animator

signal hitted(damage: float)
## Which area was hit ("critical" or "general"), for hitboxes that have a zone.
## Emitted before [signal hitted], so it is counted even when the hit destroys the target.
signal zone_hitted(zone: StringName)

@warning_ignore("unused_private_class_variable")
@export var _mesh_instance: MeshInstance3D

func _connect_to_hitboxes() -> void:
	for hitbox: TargetHitbox in $Hitboxes.get_children():
		if hitbox.zone != &"":
			hitbox.hitted.connect(func(_damage: float) -> void: zone_hitted.emit(hitbox.zone))
		hitbox.hitted.connect(_on_hitbox_hitted)

func _on_hitbox_hitted(damage: float) -> void:
	hitted.emit(damage)
