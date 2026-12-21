extends Node3D

var mesh_instance: MeshInstance3D
var draw_enabled := DisplayServer.get_name() != "headless"
var surface := ImmediateMesh.new()
var wheel_instances: Array[MeshInstance3D] = []
var points := PackedVector3Array()
var target := PackedVector3Array()
var velocity := PackedVector3Array()
var state_age := 0.0
var paint: StandardMaterial3D
var tire: StandardMaterial3D
var glass: StandardMaterial3D
var wheel_angle := 0.0
var variant := -1
var steering_angles := Vector2.ZERO
var front_lamps: Array[MeshInstance3D] = []
var rear_lamps: Array[MeshInstance3D] = []
var beams: Array[SpotLight3D] = []
var front_material: StandardMaterial3D
var rear_material: StandardMaterial3D
var headlights := false
var braking := false

func _ready() -> void:
	paint = StandardMaterial3D.new()
	paint.albedo_color = Color(0.16, 0.55, 0.82)
	paint.metallic = 0.45
	paint.roughness = 0.3
	paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	glass = StandardMaterial3D.new()
	glass.albedo_color = Color(0.08, 0.18, 0.22)
	glass.metallic = 0.25
	glass.roughness = 0.18
	glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	tire = StandardMaterial3D.new()
	tire.albedo_color = Color(0.035, 0.04, 0.05)
	tire.roughness = 0.9
	mesh_instance = MeshInstance3D.new()
	add_child(mesh_instance)
	if draw_enabled: mesh_instance.mesh = surface
	for i in 4:
		var wheel := MeshInstance3D.new()
		var cylinder := CylinderMesh.new()
		cylinder.top_radius = 0.36
		cylinder.bottom_radius = 0.36
		cylinder.height = 0.24
		cylinder.radial_segments = 16
		if draw_enabled: wheel.mesh = cylinder
		wheel.material_override = tire
		wheel.rotation.z = PI / 2.0
		add_child(wheel)
		wheel_instances.append(wheel)
	front_material = lamp_material(Color(1.0, 0.92, 0.7))
	rear_material = lamp_material(Color(0.9, 0.02, 0.01))
	for i in 2:
		front_lamps.append(make_lamp(front_material))
		rear_lamps.append(make_lamp(rear_material))
		var beam := SpotLight3D.new()
		beam.light_color = Color(1.0, 0.93, 0.75)
		beam.light_energy = 2.0
		beam.spot_range = 25.0
		beam.spot_angle = 32.0
		beam.visible = false
		add_child(beam)
		beams.append(beam)
	set_lamps(false, false)

func lamp_material(color: Color) -> StandardMaterial3D:
	var result := StandardMaterial3D.new()
	result.albedo_color = color
	result.emission_enabled = true
	result.emission = color
	result.emission_energy_multiplier = 0.1
	return result

func make_lamp(mat: StandardMaterial3D) -> MeshInstance3D:
	var lamp := MeshInstance3D.new()
	var shape := SphereMesh.new()
	shape.radius = 0.10
	shape.height = 0.20
	if draw_enabled: lamp.mesh = shape
	lamp.material_override = mat
	add_child(lamp)
	return lamp

func set_lamps(head: bool, brake: bool) -> void:
	headlights = head
	braking = brake
	front_material.emission_energy_multiplier = 2.5 if head else 0.1
	rear_material.emission_energy_multiplier = 2.0 if brake else 0.15
	for beam in beams: beam.visible = head

func set_cockpit(enabled: bool) -> void:
	mesh_instance.visible = not enabled

func set_variant(kind: int) -> void:
	if kind == variant: return
	variant = kind
	paint.albedo_color = [Color(0.16, 0.55, 0.82), Color(0.83, 0.24, 0.18), Color(0.84, 0.63, 0.2)][clampi(kind, 0, 2)]

func set_state(p: PackedVector3Array, immediate := false, v := PackedVector3Array()) -> void:
	if p.size() != 12:
		return
	target = p
	velocity = v
	state_age = 0.0
	if points.size() != 12 or immediate:
		points = p.duplicate()

func _process(delta: float) -> void:
	if points.size() != 12 or target.size() != 12:
		return
	var blend := minf(delta * 15.0, 1.0)
	state_age = minf(state_age + delta, 0.1)
	for i in 12:
		var predicted: Vector3 = target[i]
		if velocity.size() == 12: predicted += velocity[i] * state_age
		points[i] = points[i].lerp(predicted, blend)
	# A dedicated host has no display; keep simulation/replication active without
	# allocating and rebuilding GPU geometry in Godot's dummy renderer.
	if not draw_enabled: return
	surface.clear_surfaces()
	surface.surface_begin(Mesh.PRIMITIVE_TRIANGLES, paint)
	# Each chassis face is drawn from the solver's actual simulated frame nodes.
	for face in [[0, 1, 3, 2], [4, 6, 7, 5], [0, 4, 5, 1], [2, 3, 7, 6], [0, 2, 6, 4], [1, 5, 7, 3]]:
		for tri in [[0, 1, 2], [0, 2, 3]]:
			var a: Vector3 = points[face[tri[0]]]
			var b: Vector3 = points[face[tri[1]]]
			var c: Vector3 = points[face[tri[2]]]
			var normal := (b - a).cross(c - a).normalized()
			surface.surface_set_normal(normal)
			surface.surface_add_vertex(a)
			surface.surface_add_vertex(b)
			surface.surface_add_vertex(c)
	surface.surface_end()
	# The passenger compartment is constructed from the same eight frame nodes,
	# so its roof and glass deform with the chassis instead of a damage swap.
	var up: Vector3 = ((points[4] + points[5] + points[6] + points[7]) - (points[0] + points[1] + points[2] + points[3])).normalized()
	var back_l: Vector3 = points[4].lerp(points[6], 0.28)
	var back_r: Vector3 = points[5].lerp(points[7], 0.28)
	var front_l: Vector3 = points[4].lerp(points[6], 0.72)
	var front_r: Vector3 = points[5].lerp(points[7], 0.72)
	var roof_bl: Vector3 = back_l.lerp(back_r, 0.15).lerp(front_l, 0.10) + up * 0.48
	var roof_br: Vector3 = back_r.lerp(back_l, 0.15).lerp(front_r, 0.10) + up * 0.48
	var roof_fl: Vector3 = front_l.lerp(front_r, 0.15).lerp(back_l, 0.18) + up * 0.48
	var roof_fr: Vector3 = front_r.lerp(front_l, 0.15).lerp(back_r, 0.18) + up * 0.48
	surface.surface_begin(Mesh.PRIMITIVE_TRIANGLES, glass)
	draw_quad(back_l, back_r, roof_br, roof_bl)
	draw_quad(front_r, front_l, roof_fl, roof_fr)
	draw_quad(front_l, back_l, roof_bl, roof_fl)
	draw_quad(back_r, front_r, roof_fr, roof_br)
	surface.surface_end()
	surface.surface_begin(Mesh.PRIMITIVE_TRIANGLES, paint)
	draw_quad(roof_bl, roof_br, roof_fr, roof_fl)
	surface.surface_end()
	if velocity.size() == 12:
		var wheel_speed := 0.0
		for i in 4: wheel_speed += velocity[8 + i].dot(forward()) * 0.25
		wheel_angle = fposmod(wheel_angle + wheel_speed * delta / 0.36, TAU)
	for i in 4:
		wheel_instances[i].position = points[8 + i]
		wheel_instances[i].rotation.x = wheel_angle
		wheel_instances[i].rotation.y = (steering_angles.x if i == 2 else steering_angles.y) if i >= 2 else 0.0
	var f := forward()
	for i in 2:
		front_lamps[i].position = points[2 + i].lerp(points[6 + i], 0.22) + f * 0.10
		rear_lamps[i].position = points[i].lerp(points[4 + i], 0.30) - f * 0.10
		beams[i].position = front_lamps[i].position + f * 0.1
		if beams[i].visible:
			var beam_up := Vector3.FORWARD if absf(f.dot(Vector3.UP)) > 0.98 else Vector3.UP
			beams[i].look_at(beams[i].global_position + f, beam_up)

func draw_quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	var normal := (b - a).cross(c - a).normalized()
	for vertex in [a, b, c, a, c, d]:
		surface.surface_set_normal(normal)
		surface.surface_add_vertex(vertex)

func cockpit_position() -> Vector3:
	if points.size() != 12: return Vector3.ZERO
	var up: Vector3 = ((points[4] + points[5] + points[6] + points[7]) - (points[0] + points[1] + points[2] + points[3])).normalized()
	return (points[4] + points[5] + points[6] + points[7]) / 4.0 + up * 0.3 + forward() * 0.15

func center() -> Vector3:
	if points.size() != 12:
		return Vector3.ZERO
	return (points[0] + points[1] + points[2] + points[3]) / 4.0

func forward() -> Vector3:
	if points.size() != 12:
		return Vector3.FORWARD
	var f: Vector3 = (points[2] + points[3] - points[0] - points[1]).normalized()
	return f if f.length_squared() > 0.01 else Vector3.FORWARD
