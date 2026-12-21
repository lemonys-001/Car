extends SceneTree

var failures := 0
var scene: Node
var overlay: Control

func _initialize() -> void:
	call_deferred("run_tests")

func check(condition: bool, message: String) -> void:
	if not condition:
		push_error("MULTITOUCH: " + message)
		failures += 1

func touch(index: int, position: Vector2, pressed: bool, canceled := false) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = overlay.get_global_transform_with_canvas() * position
	event.pressed = pressed
	event.canceled = canceled
	root.push_input(event, true)

func drag(index: int, position: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = overlay.get_global_transform_with_canvas() * position
	root.push_input(event, true)

func run_tests() -> void:
	check(ClassDB.class_exists("FlexVehicle"), "native extension loads")
	if not ClassDB.class_exists("FlexVehicle"):
		quit(1)
		return
	scene = load("res://main.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	scene.start_solo()
	overlay = scene.mobile_controls
	overlay.set_active(true) # Exercise real mobile event path on headless CI.
	await process_frame
	# Layout geometry remains inside safe areas and non-overlapping over common
	# landscape phone and tablet aspect ratios.
	var original_size: Vector2 = overlay.size
	for dimensions in [Vector2(1280, 720), Vector2(1600, 720), Vector2(1560, 720), Vector2(1024, 768)]:
		overlay.size = dimensions
		for control in ["steer", "reverse", "brake", "throttle"]:
			var center: Vector2 = overlay.control_center(control)
			var extent: float = overlay.control_radius(control)
			check(center.x - extent >= 15.0 and center.x + extent <= dimensions.x - 15.0 and center.y - extent >= 15.0 and center.y + extent <= dimensions.y - 15.0, "control stays in safe viewport")
		for a in ["steer", "reverse", "brake"]:
			for b in ["reverse", "brake", "throttle"]:
				if a == b: continue
				check(overlay.control_center(a).distance_to(overlay.control_center(b)) > overlay.control_radius(a) + overlay.control_radius(b), "control hit areas do not overlap")
	overlay.size = original_size
	var steering: Vector2 = overlay.control_center("steer")
	var gas: Vector2 = overlay.control_center("throttle")
	var brake: Vector2 = overlay.control_center("brake")
	var reverse: Vector2 = overlay.control_center("reverse")
	var radius: float = overlay.control_radius("steer")
	check(radius > 10, "responsive joystick has a useful size")

	# Steering alone, deadzone, analog range and dragging beyond original hitbox.
	touch(11, steering, true)
	drag(11, steering + Vector2(radius * 0.04, 0))
	check(absf(overlay.values().x) < 0.001, "deadzone")
	drag(11, steering + Vector2(radius * 0.5, 0))
	var analog: float = overlay.values().x
	check(analog > 0.3 and analog < 0.6, "half travel is analog, not binary")
	drag(11, steering + Vector2(-radius * 2.0, radius))
	check(overlay.values().x < -0.99, "drag beyond the base retains ownership and reaches left limit")
	drag(11, steering + Vector2(radius * 2.0, 0))
	check(overlay.values().x > 0.99, "right steering limit")
	touch(11, steering, false)
	overlay._process(0.5)
	check(absf(overlay.values().x) < 0.001, "released joystick returns to centre")

	# Individual pedals and independent ownership, including duplicate owners.
	touch(21, gas, true)
	check(overlay.values().y == 1.0, "throttle alone")
	touch(22, brake, true)
	check(overlay.values().y == 1.0 and overlay.values().z == 1.0, "throttle and brake together")
	touch(23, gas, true)
	touch(21, gas, false)
	check(overlay.values().y == 1.0 and overlay.values().z == 1.0, "releasing one throttle owner leaves other inputs held")
	touch(23, gas, false)
	check(overlay.values().y == 0.0 and overlay.values().z == 1.0, "brake alone survives throttle release")
	touch(22, brake, false)
	touch(31, reverse, true)
	check(overlay.values().y == -1.0, "reverse alone")
	touch(31, reverse, false)

	# Three simultaneous inputs and independent movement/release/cancellation.
	touch(41, steering, true)
	drag(41, steering + Vector2(radius * 0.6, 0))
	touch(42, gas, true)
	touch(43, brake, true)
	check(overlay.values().x > 0.4 and overlay.values().y == 1.0 and overlay.values().z == 1.0, "steering plus throttle plus brake")
	drag(41, steering + Vector2(-radius * 0.5, 0))
	check(overlay.values().x < -0.3 and overlay.values().y == 1.0 and overlay.values().z == 1.0, "joystick drag does not cancel pedals")
	drag(42, steering)
	check(overlay.values().y == 1.0 and overlay.values().x < -0.3, "pedal drag cannot steal joystick")
	touch(43, brake, false)
	check(overlay.values().z == 0 and overlay.values().y == 1.0 and overlay.values().x < -0.3, "releasing brake preserves steering and throttle")
	# Verify the real host-authoritative C++ vehicle receives analog input.
	var vehicle = scene.cars[1].sim
	var before: Vector3 = vehicle.positions()[0]
	for i in 90: scene._physics_process(1.0 / 60.0)
	check(scene.local_controls.x < -0.3 and scene.local_controls.x > -0.9 and scene.local_controls.y == 1.0, "analog touch reaches vehicle control pipeline")
	check(vehicle.steering_angle(2) < -0.02 and vehicle.positions()[0].distance_to(before) > 0.5, "vehicle actually steers and moves")
	touch(42, gas, false, true)
	check(overlay.values().y == 0 and overlay.values().x < -0.3, "canceling one finger preserves another")
	touch(41, steering, false)
	overlay._process(0.5)
	check(overlay.values() == Vector3.ZERO, "all released inputs clear")

	touch(51, steering, true)
	drag(51, steering + Vector2(radius * 0.5, 0))
	touch(52, reverse, true)
	check(overlay.values().x > 0 and overlay.values().y == -1.0, "steering plus reverse")
	touch(52, reverse, false)
	touch(53, brake, true)
	check(overlay.values().x > 0 and overlay.values().z == 1.0, "steering plus brake")
	overlay.notification(Control.NOTIFICATION_APPLICATION_FOCUS_OUT)
	check(overlay.owners.is_empty() and overlay.values() == Vector3.ZERO, "focus loss clears every pointer")

	# Layout edit never supplies driving controls and can be moved/saved.
	var original_steer_layout: Vector2 = overlay.layout.steer
	overlay.set_editing(true)
	touch(61, steering, true)
	drag(61, steering + Vector2(30, -30))
	check(overlay.values() == Vector3.ZERO and overlay.layout.steer != original_steer_layout, "layout drag cannot drive")
	touch(61, steering, false)
	overlay.set_editing(false)
	check(overlay.owners.is_empty(), "layout exit clears ownership")
	# Orbit is a separate mode and responds to mouse as well as dedicated
	# touch gestures while the driving overlay remains active.
	scene.toggle_camera() # cockpit
	scene.toggle_camera() # hood
	scene.toggle_camera() # orbit
	check(scene.camera_mode == 3 and scene.orbit_input.enabled, "dedicated orbit camera mode")
	var yaw_before: float = scene.orbit_yaw
	var mouse_button := InputEventMouseButton.new()
	mouse_button.button_index = MOUSE_BUTTON_RIGHT
	mouse_button.pressed = true
	root.push_input(mouse_button, true)
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(40, -10)
	root.push_input(motion, true)
	mouse_button = InputEventMouseButton.new()
	mouse_button.button_index = MOUSE_BUTTON_RIGHT
	mouse_button.pressed = false
	root.push_input(mouse_button, true)
	check(absf(scene.orbit_yaw - yaw_before) > 0.1, "right mouse drag rotates orbit")
	var original_nodes: PackedVector3Array = scene.cars[1].sim.positions().duplicate()
	var original_yaw: float = scene.orbit_yaw
	for i in 8:
		scene.orbit_rotate(Vector2(-TAU / (8.0 * 0.006 * scene.camera_sensitivity), 0))
		scene._process(0.1)
	check(absf(scene.orbit_yaw - original_yaw - TAU) < 0.01, "orbit permits a full 360-degree rotation")
	check(scene.cars[1].sim.positions() == original_nodes, "orbit does not rotate or reset the simulated vehicle")
	var draws_camera_border := false
	for method in scene.orbit_input.get_script().get_script_method_list():
		if method.name == "_draw": draws_camera_border = true
	check(not draws_camera_border, "camera interaction has no visible debug border")
	var distance_before: float = scene.orbit_distance
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	root.push_input(wheel, true)
	check(scene.orbit_distance < distance_before, "mouse wheel zooms orbit")
	var area: Rect2 = scene.orbit_input.camera_area()
	var a := area.position + area.size * Vector2(0.35, 0.5)
	var b := area.position + area.size * Vector2(0.65, 0.5)
	yaw_before = scene.orbit_yaw
	touch(81, a, true)
	drag(81, a + Vector2(25, 0))
	check(absf(scene.orbit_yaw - yaw_before) > 0.05, "one-finger camera drag orbits")
	touch(82, b, true)
	drag(82, b + Vector2(10, 0)) # initialize pinch distance
	distance_before = scene.orbit_distance
	drag(82, b + Vector2(50, 0))
	check(scene.orbit_distance < distance_before, "two-finger pinch zooms")
	check(overlay.values() == Vector3.ZERO, "camera gestures do not drive")
	touch(81, a, false)
	touch(82, b, false)
	touch(83, gas, true)
	check(overlay.values().y == 1.0 and scene.orbit_input.fingers.is_empty(), "driving touch is not captured by camera")
	touch(83, gas, false)
	scene.toggle_camera()
	check(scene.camera_mode == 0 and not scene.orbit_input.enabled, "orbit exits to chase")
	# Menu transitions cannot leave an active or stuck touch.
	touch(71, gas, true)
	scene.leave_game()
	check(not overlay.active and overlay.owners.is_empty() and overlay.values() == Vector3.ZERO, "leaving gameplay clears touches")
	scene.start_solo()
	overlay.set_active(true)
	check(overlay.values() == Vector3.ZERO, "re-entering gameplay starts neutral")
	scene.leave_game()
	scene.queue_free()
	await process_frame
	if failures == 0: print("Mobile multitouch tests passed")
	quit(1 if failures else 0)

