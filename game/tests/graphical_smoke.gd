extends SceneTree

var failures := 0

func _initialize() -> void:
	call_deferred("run_test")

func check(condition: bool, message: String) -> void:
	if not condition:
		push_error("GRAPHICS TEST: " + message)
		failures += 1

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
	var initial_arrays: Array = car.view.surface.surface_get_arrays(0)
	var initial_vertices: PackedVector3Array = initial_arrays[Mesh.ARRAY_VERTEX]
	var initial_positions: PackedVector3Array = car.sim.positions().duplicate()
	var initial_span: float = initial_positions[0].distance_to(initial_positions[7])
	var initial_wheel_angle: float = car.view.wheel_angle
	var initial_gap: float = car.sim.positions()[0].y - car.sim.positions()[8].y
	var max_gap_change := 0.0
	var wheel_rotated := false
	scene.touch_controls.forward = true
	var deadline := Time.get_ticks_msec() + 12000
	while car.sim.damage() <= 0.001 and Time.get_ticks_msec() < deadline:
		await process_frame
		var positions: PackedVector3Array = car.sim.positions()
		max_gap_change = maxf(max_gap_change, absf(positions[0].y - positions[8].y - initial_gap))
		wheel_rotated = wheel_rotated or absf(car.view.wheel_angle - initial_wheel_angle) > 0.05
	scene.touch_controls.forward = false
	check(car.sim.positions()[0].distance_to(start) > 1.0, "driving input moved the vehicle")
	check(car.sim.damage() > 0.001, "wall crash produced damage")
	check(wheel_rotated, "wheel rotation follows driving")
	check(max_gap_change > 0.01, "wheel suspension moves relative to the chassis")
	scene.toggle_inspection()
	check(scene.inspecting and scene.inspection_label.visible, "damage inspection opens")
	await process_frame
	check("FAILED BEAMS" in scene.inspection_label.text, "damage inspector reports beam state")
	check(car.view.surface.get_surface_count() >= 1, "deformable chassis mesh has surfaces")
	if car.view.surface.get_surface_count() >= 1:
		var arrays: Array = car.view.surface.surface_get_arrays(0)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		check(vertices.size() == initial_vertices.size() and vertices.size() > 0, "rendered chassis vertex count remains stable")
		if vertices.size() == initial_vertices.size() and vertices.size() > 0:
			check(vertices[0].distance_to(initial_vertices[0]) > 1.0, "rendered chassis follows the moving simulation")
	await RenderingServer.frame_post_draw
	var image: Image = root.get_texture().get_image()
	check(not image.is_empty(), "framebuffer is readable")
	if not image.is_empty():
		var min_luma := 1.0
		var max_luma := 0.0
		for y in range(0, image.get_height(), maxi(1, int(image.get_height() / 24.0))):
			for x in range(0, image.get_width(), maxi(1, int(image.get_width() / 24.0))):
				var luma: float = image.get_pixel(x, y).get_luminance()
				min_luma = minf(min_luma, luma)
				max_luma = maxf(max_luma, luma)
		check(max_luma - min_luma > 0.05, "rendered frame is not blank")
		var screenshot := OS.get_environment("FLEXDRIVE_SCREENSHOT")
		if not screenshot.is_empty(): check(image.save_png(screenshot) == OK, "screenshot saved")
	var damage_after_impact: float = car.sim.damage()
	await create_timer(0.3).timeout
	check(car.sim.damage() >= damage_after_impact - 0.00001, "damage persists without repair")
	var damaged_positions: PackedVector3Array = car.sim.positions()
	var max_span_change := 0.0
	for a in range(8):
		for b in range(a + 1, 8):
			max_span_change = maxf(max_span_change, absf(initial_positions[a].distance_to(initial_positions[b]) - damaged_positions[a].distance_to(damaged_positions[b])))
	print("Maximum frame span change after impact: ", max_span_change)
	check(max_span_change > 0.0003, "impact changes the simulated frame geometry")
	scene.reset_local_car()
	await process_frame
	check(car.sim.damage() == 0.0 and car.sim.broken_beams() == 0, "repair restores beam state")
	var repaired_span: float = car.sim.positions()[0].distance_to(car.sim.positions()[7])
	check(absf(repaired_span - initial_span) < 0.08, "repair restores frame geometry")
	scene.leave_game()
	scene.queue_free()
	await process_frame
	if failures == 0: print("Graphical driving and deformation smoke test passed")
	quit(1 if failures else 0)
