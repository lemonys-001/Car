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
	scene.touch_controls.forward = true
	var deadline := Time.get_ticks_msec() + 12000
	while car.sim.damage() <= 0.001 and Time.get_ticks_msec() < deadline:
		await process_frame
	scene.touch_controls.forward = false
	check(car.sim.positions()[0].distance_to(start) > 1.0, "driving input moved the vehicle")
	check(car.sim.damage() > 0.001, "wall crash produced persistent damage")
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
	scene.leave_game()
	scene.queue_free()
	await process_frame
	if failures == 0: print("Graphical driving and deformation smoke test passed")
	quit(1 if failures else 0)
