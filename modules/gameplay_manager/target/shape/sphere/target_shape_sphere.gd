extends TargetShape
## Round target made of two spheres with the same center: a large "general" hit
## area and a smaller "critical" hit area inside it. The general sphere is drawn
## behind the critical one, so the critical sphere shows through it like a
## bullseye. The shot decides which one was hit (see TargetHitbox.inner_hitbox).

## Critical sphere radius, as a fraction of the general sphere's
@export_range(0.1, 0.9, 0.01) var critical_ratio: float = 0.4
## How much darker than the target color the general sphere is drawn
@export_range(0.0, 1.0, 0.01) var general_darken: float = 0.45

@onready var _critical_mesh: MeshInstance3D = $CriticalMesh
@onready var _general_hitbox: TargetHitbox = $Hitboxes/General
@onready var _critical_hitbox: TargetHitbox = $Hitboxes/Critical

var general_radius := 0.5
var critical_radius := 0.2

func init(size: Vector2, color: Color) -> void:
	# The general sphere keeps the size of the single sphere it replaces
	general_radius = minf(size.x, size.y / 2.0)
	critical_radius = general_radius * critical_ratio
	# Own shapes and meshes per target, so targets of different sizes don't
	# resize each other
	shape = _sphere_shape(general_radius)
	_mesh_instance.mesh = _sphere_mesh(general_radius)
	_critical_mesh.mesh = _sphere_mesh(critical_radius)
	_general_hitbox.get_child(0).shape = _sphere_shape(general_radius)
	_critical_hitbox.get_child(0).shape = _sphere_shape(critical_radius)
	set_target_material(color)
	_connect_to_hitboxes()

func set_target_material(color: Color) -> void:
	_mesh_instance.material_override = _material(color.darkened(general_darken))
	_critical_mesh.material_override = _material(color)

## Flat, unshaded color: no lighting or shadow across the sphere, so each area
## is one solid color and the edge between them is crisp. Both spheres use the
## transparent pass (at full opacity), where draw order can be set: the general
## sphere doesn't write depth, and the critical mesh's Sorting Offset draws it
## after (in front of) the general one. Walls and other solid objects still
## hide both.
func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return material

func _sphere_shape(radius: float) -> SphereShape3D:
	var sphere := SphereShape3D.new()
	sphere.radius = radius
	return sphere

func _sphere_mesh(radius: float) -> SphereMesh:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	# Flat shading shows the outline's facets, so use a smoother mesh
	mesh.radial_segments = 48
	mesh.rings = 24
	return mesh
