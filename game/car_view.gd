extends Node3D

# Geometry is flattened once from the attributed sedan source; original
# material references are kept. Each car receives its own deform uniforms.
const DEFORM_SHADER = preload("res://sedan_deform.gdshader")
static var prepared_parts: Array = []
static var opaque_shader: Shader
static var transparent_shader: Shader
var draw_enabled := DisplayServer.get_name() != "headless"
var mesh_instance: Node3D
var wheel_instances: Array[Node3D] = []
var body_materials: Array[ShaderMaterial] = []
var front_lamp_materials: Array[ShaderMaterial] = []
var points := PackedVector3Array()
var target := PackedVector3Array()
var velocity := PackedVector3Array()
var state_age := 0.0
var wheel_angle := 0.0
var variant := -1
var steering := 0.0
var headlights := false
var braking := false
var front_lamp_failed := false
var beams: Array[SpotLight3D] = []
var brake_lights: Array[OmniLight3D] = []
var last_offsets := PackedVector3Array()

func _ready() -> void:
	mesh_instance = Node3D.new()
	add_child(mesh_instance)
	for i in 4:
		var wheel := Node3D.new()
		add_child(wheel)
		wheel_instances.append(wheel)
	if draw_enabled:
		if prepared_parts.is_empty(): prepare_sedan()
		for part in prepared_parts:
			var instance := MeshInstance3D.new()
			instance.name = String(part.name)
			instance.mesh = part.mesh
			if part.wheel >= 0:
				wheel_instances[part.wheel].add_child(instance)
			else:
				var mat := make_body_material(part.material)
				instance.material_override = mat
				body_materials.append(mat)
				if "frontlights_klosz" in String(part.name).to_lower(): front_lamp_materials.append(mat)
				mesh_instance.add_child(instance)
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
func prepare_sedan() -> void:
	var scene: PackedScene = load("res://assets/sedan.glb")
	if scene == null:
		push_error("Detailed sedan model could not be loaded")
		return
	var source := scene.instantiate() as Node3D
	source.visible = false
	add_child(source)
	for node in source.find_children("*", "MeshInstance3D", true, false):
		var item := node as MeshInstance3D
		if item.mesh == null: continue
		var is_wheel := "wheels" in String(item.name).to_lower()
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
			# retained by surface_get_arrays(). None are used by this shader.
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
				var pivot := Vector3(0.714 if i % 2 else -0.714, 0.303, 1.253 if i >= 2 else -1.253)
				for v in wheel_vertices.size(): wheel_vertices[v] -= pivot
				wheel_arrays[Mesh.ARRAY_VERTEX] = wheel_vertices
				wheel_arrays[Mesh.ARRAY_INDEX] = grouped[i]
				add_prepared_part(wheel_arrays, material, i, item.name)
	source.queue_free()
	if prepared_parts.is_empty(): push_error("Detailed sedan contains no drawable meshes")

func add_prepared_part(arrays: Array, material: Material, wheel: int, name: StringName) -> void:
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	if material != null: mesh.surface_set_material(0, material)
	prepared_parts.append({"mesh": mesh, "material": material, "wheel": wheel, "name": name})

func make_body_material(source: Material) -> ShaderMaterial:
	if opaque_shader == null:
		var code := DEFORM_SHADER.code
		opaque_shader = DEFORM_SHADER
		transparent_shader = Shader.new()
		transparent_shader.code = code.replace("//ALPHA_CODE", "ALPHA = color.a;")
	var result := ShaderMaterial.new()
	var standard := source as BaseMaterial3D
	var transparent := standard != null and standard.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED
	result.shader = transparent_shader if transparent else opaque_shader
	if standard != null:
		result.set_shader_parameter("base_color", standard.albedo_color)
		result.set_shader_parameter("base_metallic", standard.metallic)
		result.set_shader_parameter("base_roughness", standard.roughness)
		if standard.albedo_texture != null:
			result.set_shader_parameter("has_color_texture", true)
			result.set_shader_parameter("color_texture", standard.albedo_texture)
		if standard.normal_enabled and standard.normal_texture != null:
			result.set_shader_parameter("has_normal_texture", true)
			result.set_shader_parameter("normal_texture", standard.normal_texture)
			result.set_shader_parameter("normal_strength", standard.normal_scale)
	return result

func set_lamps(head: bool, brake: bool) -> void:
	headlights = head
	braking = brake
	# A sufficiently crushed front structure disables the two front lamps.
	# This uses measured node separation, not a random or pre-baked event.
	front_lamp_failed = false
	if points.size() == 20:
		var separation := 0.0
		for layer in 2:
			for side in 2:
				separation += points[2 + 4 * layer + side].distance_to(points[16 + 2 * layer + side])
		front_lamp_failed = separation / 4.0 < 0.49
	var lit := head and not front_lamp_failed
	for mat in front_lamp_materials: mat.set_shader_parameter("emission_strength", 1.8 if lit else 0.0)
	for light in beams: light.visible = lit
	for light in brake_lights: light.light_energy = 0.7 if brake else 0.0

func set_cockpit(_enabled: bool) -> void:
	# Unlike the old box, the real model has an interior; do not hide it.
	mesh_instance.visible = true

func set_variant(kind: int) -> void:
	variant = kind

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
	last_offsets = PackedVector3Array()
	for i in 8:
		var rest := Vector3(0.72 if i % 2 else -0.72, 0.72 + 0.65 * (i >> 2), 1.45 if (i % 4) >= 2 else -1.45)
		last_offsets.append(orientation.inverse() * (points[i] - origin) - rest)
	for i in 8:
		var end := (i >> 2)
		var layer := ((i % 4) >> 1)
		var side := i % 2
		var rest := Vector3(0.6192 if side else -0.6192, 0.84 + 0.65 * layer, 2.02 if end else -2.02)
		last_offsets.append(orientation.inverse() * (points[12 + i] - origin) - rest)
	for mat in body_materials: mat.set_shader_parameter("offsets", last_offsets)
	if velocity.size() == 20:
		var wheel_speed := 0.0
		for i in 4: wheel_speed += velocity[8 + i].dot(f) * 0.25
		wheel_angle = fposmod(wheel_angle + wheel_speed * delta / 0.31, TAU)
	for i in 4:
		var yaw := steering * 0.55 if i >= 2 else 0.0
		wheel_instances[i].global_transform = Transform3D(orientation * Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, wheel_angle), points[8 + i])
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
