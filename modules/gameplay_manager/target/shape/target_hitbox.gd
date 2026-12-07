class_name TargetHitbox
extends Area3D
## One hitbox of a TargetShape

signal hitted(damage: float)

@export var damage_multiplier := 1.0
## Which part of the target this is, reported with every hit: "critical",
## "general", or empty for targets that don't split their hit areas
@export var zone: StringName = &""
## A smaller hitbox inside this one, like a round target's critical area inside
## its general area. A shot reaches this outer hitbox first; when the same shot
## also passes through the inner one, the hit goes to the inner one instead.
## Either way it is a single hit.
@export var inner_hitbox: TargetHitbox

func _ready() -> void:
	add_to_group("Target")

func hit(damage: float) -> void:
	hitted.emit(damage * damage_multiplier)
