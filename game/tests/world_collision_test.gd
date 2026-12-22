extends SceneTree

const WORLD_LAYER := 64
var failures := 0

func _initialize() -> void:
	call_deferred("run_test")

func check(condition: bool, message: String) -> void:
	if not condition:
		push_error("WORLD COLLISION TEST: " + message)
		failures += 1

func cast(scene: Node3D, from: Vector3, to: Vector3) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(from, to, WORLD_LAYER)
	return scene.get_world_3d().direct_space_state.intersect_ray(query)

func create_test_body(scene: Node3D, at: Vector3, velocity: Vector3, gravity: float) -> RigidBody3D:
	var body := RigidBody3D.new()
	body.name = "CollisionProbe"
	body.mass = 10.0
	body.gravity_scale = gravity
	body.collision_layer = 1
	body.collision_mask = WORLD_LAYER
	body.continuous_cd = true
	var surface := PhysicsMaterial.new()
	surface.bounce = 0.5
	surface.friction = 0.5
	body.physics_material_override = surface
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.5, 0.5, 0.5)
	shape.shape = box
	body.add_child(shape)
	scene.add_child(body)
	body.global_position = at
	body.linear_velocity = velocity
	return body

func run_test() -> void:
	var scene: Node3D = load("res://main.tscn").instantiate()
	root.add_child(scene)
	await physics_frame
	await physics_frame
	var ground := cast(scene, Vector3(30, 5, -30), Vector3(30, -5, -30))
	check(not ground.is_empty() and absf(ground.position.y) < 0.01, "arena ground is on physical world layer")
	var wall := cast(scene, Vector3(0, 2, 20), Vector3(0, 2, 30))
	check(not wall.is_empty() and absf(wall.position.z - 24.0) < 0.02, "arena wall collision matches native wall")
	var ramp := cast(scene, Vector3(-6, 5, -15), Vector3(-6, -3, -15))
	check(not ramp.is_empty() and absf(ramp.position.y - 1.0) < 0.15, "ramp has physical collision")
	var drop := create_test_body(scene, Vector3(30, 3, -30), Vector3(2, 0, 0), 1.0)
	var barrier_probe := create_test_body(scene, Vector3(0, 2, 20), Vector3(0, 0, 10), 0.0)
	var bounced := false
	for i in 240:
		await physics_frame
		if drop.linear_velocity.y > 0.2: bounced = true
	check(bounced, "falling rigid body bounces on the ground")
	check(drop.global_position.y >= 0.22 and drop.global_position.y < 0.6, "rigid body falls and rests above ground")
	check(drop.global_position.x > 30.05, "rigid body retains horizontal motion")
	check(barrier_probe.global_position.z < 24.05, "rigid body cannot pass through wall")
	drop.queue_free()
	barrier_probe.queue_free()
	scene.rebuild_map(1)
	await physics_frame
	await physics_frame
	var terrain := cast(scene, Vector3(0, 5, 0), Vector3(0, -5, 0))
	print("Off-road collision ray: ", terrain)
	check(not terrain.is_empty() and absf(terrain.position.y - 0.6) < 0.03, "off-road height field has collision")
	var uneven := cast(scene, Vector3(12.7, 5, -27.1), Vector3(12.7, -5, -27.1))
	check(not uneven.is_empty() and absf(uneven.position.y - scene.terrain_height(12.7, -27.1)) < 0.02, "off-road mesh approximates native heightfield between vertices")
	var boundary := cast(scene, Vector3(75, 1, 0), Vector3(80, 1, 0))
	check(not boundary.is_empty() and absf(boundary.position.x - 78.0) < 0.05, "off-road boundary has collision")
	var offroad_probe := create_test_body(scene, Vector3(0, 3, 0), Vector3.ZERO, 1.0)
	for i in 240: await physics_frame
	# The probe can roll down the sloped surface. Compare against the terrain
	# at its final position rather than assuming it remains at the spawn point.
	var probe_position: Vector3 = offroad_probe.global_position
	var clearance: float = probe_position.y - scene.terrain_height(probe_position.x, probe_position.z)
	print("Off-road probe: ", probe_position, " clearance: ", clearance)
	check(clearance > 0.20 and clearance < 0.65, "rigid body lands on off-road terrain")
	offroad_probe.queue_free()
	scene.queue_free()
	await process_frame
	if failures == 0: print("World collision test passed")
	quit(1 if failures else 0)
