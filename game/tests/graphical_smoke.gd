extends SceneTree

var failures := 0

func _initialize() -> void:
	call_deferred("run_test")

func check(condition: bool, message: String) -> void:
	if not condition:
		push_error("GRAPHICS TEST: " + message)
		failures += 1

func capture(stage: String) -> void:
	await RenderingServer.frame_post_draw
	var image: Image = root.get_texture().get_image()
	check(not image.is_empty(), stage + " framebuffer is readable")
	if image.is_empty(): return
	var screenshot := OS.get_environment("FLEXDRIVE_SCREENSHOT")
	if not screenshot.is_empty():
		var path := screenshot.get_base_dir().path_join(stage + ".png")
		check(image.save_png(path) == OK, stage + " screenshot saved")

func run_test() -> void:
	check(DisplayServer.get_name() != "headless", "a real display server is required")
	check(ClassDB.class_exists("FlexVehicle"), "native extension loaded")
	var scene = load("res://main.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	if not scene.has_method("start_solo"):
		push_error("GRAPHICS TEST: main script did not load")
		quit(1)
		return
	scene.start_solo()
	if not scene.cars.has(1):
		push_error("GRAPHICS TEST: vehicle did not spawn")
		quit(1)
		return
	var car = scene.cars[1]
	check(car.view.draw_enabled, "3D vehicle rendering is enabled")
	# Low graphics preset is used to make this reproducible on software renderers.
	scene.sun.shadow_enabled = false
	car.sim.set_quality(0)
	var start: Vector3 = car.sim.positions()[0]
	await process_frame
	check(car.view.mesh_instance.get_child_count() > 10, "detailed sedan body meshes are loaded")
	check(car.view.body_materials.size() > 10, "sedan mesh uses deformation materials")
	var has_dashboard := false
	for child in car.view.mesh_instance.get_children():
		if "dashboard" in String(child.name).to_lower(): has_dashboard = true
	check(has_dashboard, "imported cockpit dashboard is present")
	check(not car.view.front_lamp_materials.is_empty(), "imported headlights have an emissive material")
	scene.toggle_headlights()
	check(car.view.headlights and car.view.beams[0].visible, "headlight control enables actual lamps")
	scene.toggle_headlights()
	for wheel in car.view.wheel_instances:
		check(wheel.get_child_count() > 0, "wheel has imported sedan geometry")
	scene.toggle_inspection()
	await create_timer(1.0).timeout
	scene._process(1.0)
	await capture("01-intact")
	scene.toggle_inspection()
	var initial_positions: PackedVector3Array = car.sim.positions().duplicate()
	var initial_span: float = initial_positions[0].distance_to(initial_positions[7])
	var initial_wheel_angle: float = car.view.wheel_angle
	var initial_gap: float = car.sim.positions()[0].y - car.sim.positions()[8].y
	var max_gap_change := 0.0
	var wheel_rotated := false
	scene.toggle_headlights()
	scene.touch_controls.forward = true
	await create_timer(1.0).timeout
	await capture("02-driving")
	var deadline := Time.get_ticks_msec() + 12000
	while car.sim.damage() <= 0.03 and Time.get_ticks_msec() < deadline:
		await process_frame
		var positions: PackedVector3Array = car.sim.positions()
		max_gap_change = maxf(max_gap_change, absf(positions[0].y - positions[8].y - initial_gap))
		wheel_rotated = wheel_rotated or absf(car.view.wheel_angle - initial_wheel_angle) > 0.05
	scene.touch_controls.forward = false
	check(car.sim.positions()[0].distance_to(start) > 1.0, "driving input moved the vehicle")
	check(car.sim.damage() > 0.03, "wall crash produced damage")
	await capture("03-impact")
	check(wheel_rotated, "wheel rotation follows driving")
	# Reverse away from the wall using actual controls so the crushed nose is
	# visible from the inspection camera rather than hidden inside the barrier.
	scene.touch_controls.reverse = true
	await create_timer(0.8).timeout
	scene.touch_controls.reverse = false
	print("Suspension travel during flat-road driving: ", max_gap_change)
	scene.toggle_inspection()
	check(scene.inspecting and scene.inspection_label.visible, "damage inspection opens")
	await process_frame
	scene._process(1.0)
	check("FAILED BEAMS" in scene.inspection_label.text, "damage inspector reports beam state")
	check(car.view.front_lamp_failed and not car.view.beams[0].visible, "front crush disables damaged headlights")
	await capture("04-inspection")
	var damage_after_impact: float = car.sim.damage()
	await create_timer(0.3).timeout
	check(car.sim.damage() >= damage_after_impact - 0.00001, "damage persists without repair")
	var damaged_positions: PackedVector3Array = car.sim.positions()
	var max_span_change := 0.0
	for a in range(8):
		for b in range(a + 1, 8):
			max_span_change = maxf(max_span_change, absf(initial_positions[a].distance_to(initial_positions[b]) - damaged_positions[a].distance_to(damaged_positions[b])))
	check(car.view.last_offsets.size() == 16, "physics node displacements reach visual mesh")
	if car.view.last_offsets.size() == 16:
		var front_offset := 0.0
		var rear_offset := 0.0
		for i in range(4):
			rear_offset += car.view.last_offsets[8 + i].length()
			front_offset += car.view.last_offsets[12 + i].length()
		print("Rear/front end displacement sums: ", rear_offset, " / ", front_offset)
		check(front_offset > rear_offset + 0.03, "front impact moves front visual control nodes more than rear")
		var uploaded: PackedVector3Array = car.view.body_materials[0].get_shader_parameter("offsets")
		check(uploaded.size() == 16 and uploaded[12].distance_to(car.view.last_offsets[12]) < 0.001, "render material receives simulated displacements")
	print("Maximum frame span change after impact: ", max_span_change)
	check(max_span_change > 0.0003, "impact changes the simulated frame geometry")
	scene.reset_local_car()
	await create_timer(0.15).timeout
	check(not car.view.front_lamp_failed and car.view.beams[0].visible, "repair restores headlights")
	check(car.sim.damage() == 0.0 and car.sim.broken_beams() == 0, "repair restores beam state")
	var repaired_span: float = car.sim.positions()[0].distance_to(car.sim.positions()[7])
	check(absf(repaired_span - initial_span) < 0.08, "repair restores frame geometry")
	await capture("05-repaired")
	# Controlled rear-wall and side-wall impacts use the same physics API as
	# gameplay. They verify directionality; they are not pre-baked damage.
	scene.toggle_inspection()
	car.sim.reset(Vector3(0, 0, -74.5))
	car.sim.apply_impulse(Vector3(0, 0, -15.0 * car.sim.mass()))
	await create_timer(1.5).timeout
	scene.toggle_inspection()
	scene._process(1.0)
	check(car.sim.damage() > 0.01, "rear wall impact damages the vehicle")
	if car.view.last_offsets.size() == 16:
		var rear := 0.0
		var front := 0.0
		for i in range(4):
			rear += car.view.last_offsets[8 + i].length()
			front += car.view.last_offsets[12 + i].length()
		check(rear > front + 0.03, "rear impact moves rear visual controls more than front")
	await capture("06-rear-impact")
	scene.toggle_inspection()
	car.sim.reset(Vector3(75.5, 0, 0))
	car.sim.apply_impulse(Vector3(15.0 * car.sim.mass(), 0, 0))
	await create_timer(1.5).timeout
	scene.toggle_inspection()
	scene._process(1.0)
	check(car.sim.damage() > 0.0001, "side-wall impact affects the simulated structure")
	await capture("07-side-impact")
	# The flat road is intentionally smooth. Exercise suspension travel on the
	# actual ramp rather than requiring bouncing during straight-line driving.
	scene.toggle_inspection()
	car.sim.reset(Vector3(-6, 0, -21))
	scene.touch_controls.forward = true
	var min_gap := 10.0
	var max_gap := -10.0
	var ramp_deadline := Time.get_ticks_msec() + 3500
	while Time.get_ticks_msec() < ramp_deadline:
		await process_frame
		var ramp_nodes: PackedVector3Array = car.sim.positions()
		var gap: float = ramp_nodes[0].y - ramp_nodes[8].y
		min_gap = minf(min_gap, gap)
		max_gap = maxf(max_gap, gap)
	scene.touch_controls.forward = false
	print("Suspension travel on ramp: ", max_gap - min_gap)
	check(max_gap - min_gap > 0.02, "independent suspension moves on the ramp")
	await capture("08-ramp")
	scene.reset_local_car()
	scene.toggle_camera()
	await process_frame
	scene._process(1.0)
	check(scene.first_person and car.view.mesh_instance.visible, "cockpit camera retains the modeled interior")
	await capture("09-cockpit")
	scene.leave_game()
	scene.queue_free()
	await process_frame
	if failures == 0: print("Graphical driving and deformation smoke test passed")
	quit(1 if failures else 0)
