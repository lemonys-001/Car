extends Node3D

# Original detailed sedan surfaces are flattened once. After structural damage,
# their vertices and normals are mapped to the simulated frame and crush nodes.
# Four split source wheels follow the independent soft-body wheel nodes.
static var prepared_cache := {}
var prepared_parts: Array = []
const MODEL_PATHS := ["res://assets/sedan.glb", "res://assets/rally_coupe_basalto.glb", "res://assets/rally_pickup_cuscuz.glb"]
var draw_enabled := DisplayServer.get_name() != "headless"
var mesh_instance: Node3D
var wheel_instances: Array[Node3D] = []
var points := PackedVector3Array()
var target := PackedVector3Array()
var velocity := PackedVector3Array()
var state_age := 0.0
var wheel_angle := 0.0
var variant := -1
var steering_angles := Vector2.ZERO
var headlights := false
var braking := false
var beams: Array[SpotLight3D] = []
var brake_lights: Array[OmniLight3D] = []
var deform_parts: Array = []
var deformer: RefCounted
var structural_damage := 0.0
var deformation_active := false
var deform_clock := 0.0
var previous_offsets := PackedVector3Array()

func _ready() -> void:
	mesh_instance = Node3D.new()
	add_child(mesh_instance)
	for i in 4:
		var wheel := Node3D.new()
		add_child(wheel)
		wheel_instances.append(wheel)
	if draw_enabled:
		deformer = ClassDB.instantiate("FlexVehicle")
		install_variant(0)
	for i in 2:
		var light := SpotLight3D.new()
		light.light_color = Color(1.0, 0.93, 0.78)
		light.light_energy = 2.0
		light.spot_range = 25.0
		light.spot_angle = 32.0
		light.visible = false
		add_child(light)
		beams.append(light)
		var tail := OmniLight3D.new()
		tail.light_color = Color(1.0, 0.035, 0.015)
		tail.omni_range = 2.0
		tail.light_energy = 0.0
		add_child(tail)
		brake_lights.append(tail)

# Flatten the source hierarchy into vehicle-local coordinates. Wheel triangles
# in the source are combined into four meshes; split them by wheel centre,
# so their poses follow independent simulated suspension nodes.
func prepare_model(kind: int) -> void:
	var scene: PackedScene = load(MODEL_PATHS[kind])
	if scene == null:
		push_error("Detailed sedan model could not be loaded")
		return
	var source := scene.instantiate() as Node3D
	source.visible = false
	add_child(source)
	for node in source.find_children("*", "MeshInstance3D", true, false):
		var item := node as MeshInstance3D
		if item.mesh == null or String(item.name).to_lower() == "shadow": continue
		var is_wheel := "wheel" in String(item.name).to_lower()
		var transform_to_vehicle: Transform3D = global_transform.affine_inverse() * item.global_transform
		var normal_basis: Basis = transform_to_vehicle.basis.inverse().transposed()
		for surface_index in item.mesh.get_surface_count():
			if item.mesh.surface_get_primitive_type(surface_index) != Mesh.PRIMITIVE_TRIANGLES: continue
			var arrays: Array = item.mesh.surface_get_arrays(surface_index)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL] if arrays[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
			for i in vertices.size(): vertices[i] = transform_to_vehicle * vertices[i]
			for i in normals.size(): normals[i] = (normal_basis * normals[i]).normalized()
			arrays[Mesh.ARRAY_VERTEX] = vertices
			if not normals.is_empty(): arrays[Mesh.ARRAY_NORMAL] = normals
			# Transform tangent directions along with vertices so the imported
			# normal maps remain in the correct coordinate system.
			if arrays[Mesh.ARRAY_TANGENT] != null:
				var tangents: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT]
				for i in range(0, tangents.size(), 4):
					var tangent := (transform_to_vehicle.basis * Vector3(tangents[i], tangents[i + 1], tangents[i + 2])).normalized()
					tangents[i] = tangent.x
					tangents[i + 1] = tangent.y
					tangents[i + 2] = tangent.z
					if transform_to_vehicle.basis.determinant() < 0.0: tangents[i + 3] = -tangents[i + 3]
				arrays[Mesh.ARRAY_TANGENT] = tangents
			# Godot's imported custom channels have format flags that are not
			# retained by surface_get_arrays(). They are not used by this mesh.
			for channel in range(Mesh.ARRAY_CUSTOM0, Mesh.ARRAY_CUSTOM3 + 1): arrays[channel] = null
			arrays[Mesh.ARRAY_BONES] = null
			arrays[Mesh.ARRAY_WEIGHTS] = null
			var material := item.get_active_material(surface_index)
			if not is_wheel:
				add_prepared_part(arrays, material, -1, item.name)
				continue
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
			if indices.is_empty():
				for i in vertices.size(): indices.append(i)
			var grouped: Array[PackedInt32Array] = [PackedInt32Array(), PackedInt32Array(), PackedInt32Array(), PackedInt32Array()]
			for i in range(0, indices.size() - 2, 3):
				var mid: Vector3 = (vertices[indices[i]] + vertices[indices[i + 1]] + vertices[indices[i + 2]]) / 3.0
				var wheel_id := (2 if mid.z >= 0.0 else 0) + (1 if mid.x >= 0.0 else 0)
				grouped[wheel_id].append(indices[i])
				grouped[wheel_id].append(indices[i + 1])
				grouped[wheel_id].append(indices[i + 2])
			for i in 4:
				if grouped[i].is_empty(): continue
				var wheel_arrays: Array = arrays.duplicate()
				var wheel_vertices := vertices.duplicate()
				var pivot := wheel_pivot(kind, i)
				for v in wheel_vertices.size(): wheel_vertices[v] -= pivot
				wheel_arrays[Mesh.ARRAY_VERTEX] = wheel_vertices
				wheel_arrays[Mesh.ARRAY_INDEX] = grouped[i]
				add_prepared_part(wheel_arrays, material, i, item.name)
	source.queue_free()
	if prepared_parts.is_empty(): push_error("Detailed sedan contains no drawable meshes")

func wheel_pivot(kind: int, i: int) -> Vector3:
	var sign_x := 1.0 if i % 2 else -1.0
	var sign_z := 1.0 if i >= 2 else -1.0
	if kind == 1: return Vector3((0.745 if i >= 2 else 0.735) * sign_x, 0.31, 1.20 * sign_z)
	if kind == 2: return Vector3((0.705 if i >= 2 else 0.695) * sign_x, 0.305, 1.32 * sign_z)
	return Vector3(0.714 * sign_x, 0.303, 1.253 * sign_z)

func install_variant(kind: int) -> void:
	for child in mesh_instance.get_children():
		mesh_instance.remove_child(child)
		child.queue_free()
	for wheel in wheel_instances:
		for child in wheel.get_children():
			wheel.remove_child(child)
			child.queue_free()
	deform_parts.clear()
	previous_offsets.clear()
	deformation_active = false
	if not prepared_cache.has(kind):
		prepared_parts = []
		prepare_model(kind)
		prepared_cache[kind] = prepared_parts
	prepared_parts = prepared_cache[kind]
	for part in prepared_parts:
		var instance := MeshInstance3D.new()
		instance.name = String(part.name)
		instance.mesh = part.mesh
		if part.wheel >= 0:
			wheel_instances[part.wheel].add_child(instance)
		else:
			mesh_instance.add_child(instance)
			deform_parts.append({"instance": instance, "source": part})

func add_prepared_part(arrays: Array, material: Material, wheel: int, name: StringName) -> void:
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	if material != null: mesh.surface_set_material(0, material)
	prepared_parts.append({"mesh": mesh, "arrays": arrays, "material": material, "wheel": wheel, "name": name})

# Preserve imported UVs, materials, indices and normal-map tangents. The C++
# mapper applies the frame field to real vertices and its inverse-transpose
# Jacobian to smooth source normals. Bodies are per-car, not shared resources.
func set_damage(value: float) -> void:
	structural_damage = maxf(0.0, value)

func update_deformation(orientation: Basis, origin: Vector3, force := false) -> void:
	if not draw_enabled or deformer == null: return
	if structural_damage <= 0.000001:
		if deformation_active:
			for part in deform_parts: part.instance.mesh = part.source.mesh
			deformation_active = false
			previous_offsets.clear()
		return
	var half_width := 0.68 if variant == 1 else (0.84 if variant == 2 else 0.72)
	var half_length := 1.35 if variant == 1 else (1.65 if variant == 2 else 1.45)
	var inverse := orientation.inverse()
	var offsets := PackedVector3Array()
	for i in 8:
		var rest := Vector3(half_width if i % 2 else -half_width, 0.72 + 0.65 * (i >> 2), half_length if (i % 4) >= 2 else -half_length)
		offsets.append(inverse * (points[i] - origin) - rest)
	# Solver tip ordering: rear then front, each bottom/top and left/right.
	for i in 8:
		var end := i >> 2
		var layer := (i % 4) >> 1
		var side := i % 2
		var rest := Vector3((0.86 * half_width) if side else (-0.86 * half_width), 0.84 + 0.65 * layer, (half_length + 0.57) if end else (-half_length - 0.57))
		offsets.append(inverse * (points[12 + i] - origin) - rest)
	var max_change := 1.0 if previous_offsets.size() != 16 else 0.0
	if previous_offsets.size() == 16:
		for i in 16: max_change = maxf(max_change, offsets[i].distance_to(previous_offsets[i]))
	if not force and max_change < 0.001: return
	for part in deform_parts:
		var arrays: Array = deformer.deform_surface(part.source.arrays, offsets)
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		if part.source.material != null: mesh.surface_set_material(0, part.source.material)
		part.instance.mesh = mesh
	previous_offsets = offsets
	deformation_active = true

func set_lamps(head: bool, brake: bool) -> void:
	headlights = head
	braking = brake
	var lit := head
	for light in beams: light.visible = lit
	for light in brake_lights: light.light_energy = 0.7 if brake else 0.0

func set_cockpit(_enabled: bool) -> void:
	# Unlike the old box, the real model has an interior; do not hide it.
	mesh_instance.visible = true

func set_variant(kind: int) -> void:
	kind = clampi(kind, 0, 2)
	if variant == kind: return
	variant = kind
	if draw_enabled and is_instance_valid(mesh_instance):
		deformer.set_variant(kind)
		install_variant(kind)

func set_state(p: PackedVector3Array, immediate := false, v := PackedVector3Array()) -> void:
	if p.size() != 20: return
	target = p
	velocity = v
	state_age = 0.0
	if points.size() != 20 or immediate: points = p.duplicate()

func _process(delta: float) -> void:
	if points.size() != 20 or target.size() != 20: return
	var blend := minf(delta * 15.0, 1.0)
	state_age = minf(state_age + delta, 0.1)
	for i in 20:
		var predicted: Vector3 = target[i]
		if velocity.size() == 20: predicted += velocity[i] * state_age
		points[i] = points[i].lerp(predicted, blend)
	if not draw_enabled: return
	var f := forward()
	var right: Vector3 = (points[1] + points[3] - points[0] - points[2]).normalized()
	var up: Vector3 = f.cross(right).normalized()
	var orientation := Basis(right, up, f).orthonormalized()
	var origin: Vector3 = center() - orientation.y * 0.72
	mesh_instance.global_transform = Transform3D(orientation, origin)
	deform_clock += delta
	if deform_clock >= 0.15 or (deformation_active and structural_damage <= 0.000001):
		deform_clock = 0.0
		update_deformation(orientation, origin)
	if velocity.size() == 20:
		var wheel_speed := 0.0
		for i in 4: wheel_speed += velocity[8 + i].dot(f) * 0.25
		wheel_angle = fposmod(wheel_angle + wheel_speed * delta / 0.31, TAU)
	for i in 4:
		# Steering angles are positive for driver-right. Godot +Y yaw
		# turns local +Z toward +X (driver-left), so the visual yaw is negated.
		var yaw := -(steering_angles.x if i == 2 else steering_angles.y) if i >= 2 else 0.0
		# The source wheel centres and solver masses have different rest
		# dimensions. Keep the imported tyre centred in its arch while carrying
		# through the individual suspension mass's movement.
		var half_width := 0.68 if variant == 1 else (0.84 if variant == 2 else 0.72)
		var half_length := 1.35 if variant == 1 else (1.65 if variant == 2 else 1.45)
		var pivot := wheel_pivot(variant, i)
		var offset := Vector3(pivot.x - (half_width + 0.18) * (1.0 if i % 2 else -1.0), pivot.y - 0.38, pivot.z - (half_length - 0.35) * (1.0 if i >= 2 else -1.0))
		wheel_instances[i].global_transform = Transform3D(orientation * Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, wheel_angle), points[8 + i] + orientation * offset)
	for i in 2:
		beams[i].global_position = origin + orientation * Vector3(-0.65 if i == 0 else 0.65, 0.70, 1.95)
		brake_lights[i].global_position = origin + orientation * Vector3(-0.65 if i == 0 else 0.65, 0.70, -2.05)
		if beams[i].visible: beams[i].look_at(beams[i].global_position + f, up)

func cockpit_position() -> Vector3:
	if points.size() != 20: return Vector3.ZERO
	var right: Vector3 = (points[1] + points[3] - points[0] - points[2]).normalized()
	var up: Vector3 = forward().cross(right).normalized()
	return center() + right * 0.35 + up * 0.36 + forward() * 0.16

func center() -> Vector3:
	if points.size() != 20: return Vector3.ZERO
	return (points[0] + points[1] + points[2] + points[3]) / 4.0

func forward() -> Vector3:
	if points.size() != 20: return Vector3.FORWARD
	var f: Vector3 = (points[2] + points[3] - points[0] - points[1]).normalized()
	return f if f.length_squared() > 0.01 else Vector3.FORWARD
