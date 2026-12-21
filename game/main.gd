extends Node3D

const CarView = preload("res://car_view.gd")
const MobileControls = preload("res://mobile_controls.gd")
const OrbitInput = preload("res://orbit_input.gd")
const PORT := 24844
const DISCOVERY_PORT := 24845
const MAX_PLAYERS := 8
var player_limit := 8
var game_port := PORT
var port_input: SpinBox
var cars := {}
var controls := {}
var lights := {}
var headlights_on := false
var first_person := false
var camera_mode := 0 # chase, cockpit, hood, orbit
var orbit_input: Control
var orbit_yaw := 0.0
var orbit_pitch := 0.3
var orbit_distance := 7.0
var camera_sensitivity := 1.0
var inspecting := false
var inspection_yaw := 0.0
var inspection_pitch := 0.35
var inspection_distance := 6.0
var inspection_label: Label
var inspection_button: Button
var paused := false
var pause_menu: Control
var pause_button: Button
var mobile_controls: Control
var mobile_deadzone := 0.08
var mobile_displacement := 1.0
var mobile_scale := 1.0
var mobile_opacity := 0.78
var mobile_layout := {}
var mobile_actions: Control
var interface_theme: Theme
var engine_player: AudioStreamPlayer
var engine_playback: AudioStreamGeneratorPlayback
var audio_phase := 0.0
var collision_envelope := 0.0
var previous_speed := 0.0
var physics_quality := 2
var steering_sensitivity := 1.0
var audio_volume := 0.125
var frame_limit := 60
var selected_vehicle := 0
var selected_map := 0
var map_root: Node3D
var map_select: OptionButton
var vehicle_kinds := {}
var sun: DirectionalLight3D
var last_input := {}
var local_controls := Vector3.ZERO # steer, throttle, brake
var touch_controls := {"left": false, "right": false, "forward": false, "reverse": false, "brake": false}
var camera: Camera3D
var hud: Label
var status_label: Label
var menu: Control
var address: LineEdit
var discovery: PacketPeerUDP
var discovery_clock := 0.0
var snapshot_clock := 0.0
var input_clock := 0.0
var mode := "menu"
var local_id := 1
var awaiting_connection := false

func _ready() -> void:
	load_settings()
	build_world()
	build_ui()
	build_audio()
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)

func _exit_tree() -> void:
	if is_instance_valid(engine_player): engine_player.stop()
	engine_playback = null

func load_settings() -> void:
	var config := ConfigFile.new()
	if config.load("user://settings.cfg") == OK:
		physics_quality = clampi(int(config.get_value("game", "quality", 2)), 0, 3)
		camera_sensitivity = clampf(float(config.get_value("game", "camera_sensitivity", 1.0)), 0.25, 3.0)
		steering_sensitivity = clampf(float(config.get_value("game", "steering", 1.0)), 0.3, 2.0)
		mobile_deadzone = clampf(float(config.get_value("mobile", "deadzone", 0.08)), 0.0, 0.45)
		mobile_displacement = clampf(float(config.get_value("mobile", "displacement", 1.0)), 0.5, 1.5)
		mobile_scale = clampf(float(config.get_value("mobile", "scale", 1.0)), 0.7, 1.3)
		mobile_opacity = clampf(float(config.get_value("mobile", "opacity", 0.78)), 0.25, 1.0)
		var saved_layout = config.get_value("mobile", "layout", {})
		if saved_layout is Dictionary: mobile_layout = saved_layout
		audio_volume = clampf(float(config.get_value("game", "volume", 0.125)), 0.0, 1.0)
		frame_limit = int(config.get_value("game", "fps", 60))
		if frame_limit not in [0, 30, 60]: frame_limit = 60
	Engine.max_fps = frame_limit

func save_settings() -> void:
	var config := ConfigFile.new()
	config.set_value("game", "quality", physics_quality)
	config.set_value("game", "steering", steering_sensitivity)
	config.set_value("game", "camera_sensitivity", camera_sensitivity)
	config.set_value("mobile", "deadzone", mobile_deadzone)
	config.set_value("mobile", "displacement", mobile_displacement)
	config.set_value("mobile", "scale", mobile_scale)
	config.set_value("mobile", "opacity", mobile_opacity)
	config.set_value("mobile", "layout", mobile_layout)
	config.set_value("game", "volume", audio_volume)
	config.set_value("game", "fps", frame_limit)
	var error := config.save("user://settings.cfg")
	if error != OK: push_warning("Could not save settings: %d" % error)

func set_steering_sensitivity(value: float) -> void:
	steering_sensitivity = clampf(value, 0.3, 2.0)
	save_settings()

func update_mobile_settings() -> void:
	if is_instance_valid(mobile_controls):
		mobile_controls.configure(mobile_deadzone, mobile_displacement, mobile_scale, mobile_opacity, mobile_layout)
	save_settings()

func save_mobile_layout(value: Dictionary) -> void:
	mobile_layout = value.duplicate()
	save_settings()

func toggle_mobile_layout() -> void:
	if not is_instance_valid(mobile_controls) or not mobile_controls.active: return
	mobile_controls.set_editing(not mobile_controls.editing)
	if is_instance_valid(orbit_input): orbit_input.set_enabled(camera_mode == 3 and not mobile_controls.editing)
	if not mobile_controls.editing: save_mobile_layout(mobile_controls.layout)

func mobile_slider(column: VBoxContainer, title: String, lo: float, hi: float, value: float, callback: Callable) -> void:
	var caption := Label.new()
	caption.text = title
	column.add_child(caption)
	var slider := HSlider.new()
	slider.min_value = lo
	slider.max_value = hi
	slider.step = 0.05
	slider.value = value
	slider.value_changed.connect(callback)
	column.add_child(slider)

func set_audio_volume(value: float) -> void:
	audio_volume = clampf(value, 0.0, 1.0)
	if is_instance_valid(engine_player): engine_player.volume_db = linear_to_db(maxf(audio_volume, 0.0001))
	save_settings()

func set_frame_limit(index: int) -> void:
	frame_limit = [30, 60, 0][clampi(index, 0, 2)]
	Engine.max_fps = frame_limit
	save_settings()

func material(color: Color, roughness := 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	return m

func box(pos: Vector3, size: Vector3, color: Color, angle := 0.0) -> void:
	if DisplayServer.get_name() == "headless": return
	var instance := MeshInstance3D.new()
	var shape := BoxMesh.new()
	shape.size = size
	instance.mesh = shape
	instance.material_override = material(color)
	instance.position = pos
	instance.rotation.x = angle
	map_root.add_child(instance)

# Camera-only colliders mirror native arena obstacles. They do not replace or
# participate in the native soft-body collision solver.
func camera_blocker(pos: Vector3, extent: Vector3, angle := 0.0) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 128
	body.collision_mask = 0
	body.position = pos
	body.rotation.x = angle
	var shape := CollisionShape3D.new()
	var box_shape := BoxShape3D.new()
	box_shape.size = extent
	shape.shape = box_shape
	body.add_child(shape)
	map_root.add_child(body)

func build_world() -> void:
	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, -35, 0)
	sun.shadow_enabled = physics_quality >= 2
	add_child(sun)
	var environment := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.55, 0.72, 0.83)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.72, 0.78, 0.85)
	env.ambient_light_energy = 0.8
	environment.environment = env
	add_child(environment)
	rebuild_map(0)
	camera = Camera3D.new()
	camera.current = true
	camera.fov = 65
	camera.position = Vector3(0, 7, -12)
	add_child(camera)
	camera.look_at(Vector3.ZERO)

func terrain_height(x: float, z: float) -> float:
	return 0.6 + 0.45 * sin(x * 0.12) * cos(z * 0.13)

func make_terrain() -> void:
	if DisplayServer.get_name() == "headless": return
	const CELLS := 64
	const STEP := 160.0 / CELLS
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	for iz in range(CELLS + 1):
		for ix in range(CELLS + 1):
			var x: float = -80.0 + ix * STEP
			var z: float = -80.0 + iz * STEP
			var dx := 0.054 * cos(x * 0.12) * cos(z * 0.13)
			var dz := -0.0585 * sin(x * 0.12) * sin(z * 0.13)
			vertices.append(Vector3(x, terrain_height(x, z), z))
			normals.append(Vector3(-dx, 1.0, -dz).normalized())
	for iz in CELLS:
		for ix in CELLS:
			var a := iz * (CELLS + 1) + ix
			var b := a + 1
			var c := a + CELLS + 1
			var d := c + 1
			indices.append_array(PackedInt32Array([a, c, b, b, c, d]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var ground := MeshInstance3D.new()
	ground.mesh = mesh
	var ground_material := material(Color(0.31, 0.37, 0.22))
	ground_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	ground.material_override = ground_material
	map_root.add_child(ground)

func rebuild_map(kind: int) -> void:
	selected_map = clampi(kind, 0, 1)
	if is_instance_valid(map_root):
		remove_child(map_root)
		map_root.queue_free()
	map_root = Node3D.new()
	add_child(map_root)
	if selected_map == 0:
		camera_blocker(Vector3(0, -0.1, 0), Vector3(160, 0.2, 160))
		camera_blocker(Vector3(0, 2, 24.5), Vector3(8, 4, 1))
		camera_blocker(Vector3(-15, 1.5, 10), Vector3(2, 3, 6))
		camera_blocker(Vector3(14, 1.5, -7), Vector3(2, 3, 6))
		camera_blocker(Vector3(-6, 0.9, -15), Vector3(8, 0.2, 10.2), -atan(0.2))
		camera_blocker(Vector3(-6, 1.9, -6.5), Vector3(8, 0.2, 7))
		for side in [-1, 1]:
			camera_blocker(Vector3(side * 78, 0.5, 0), Vector3(0.5, 1, 156))
			camera_blocker(Vector3(0, 0.5, side * 78), Vector3(156, 1, 0.5))
		box(Vector3(0, -0.12, 0), Vector3(160, 0.2, 160), Color(0.28, 0.38, 0.27))
		box(Vector3(0, -0.01, 0), Vector3(14, 0.025, 150), Color(0.19, 0.21, 0.23))
		box(Vector3(0, 0.005, 0), Vector3(150, 0.02, 14), Color(0.19, 0.21, 0.23))
		for i in range(-7, 8):
			box(Vector3(0, 0.025, i * 10), Vector3(0.18, 0.025, 4), Color(0.88, 0.84, 0.64))
		box(Vector3(0, 2, 24.5), Vector3(8, 4, 1), Color(0.55, 0.58, 0.58))
		box(Vector3(-15, 1.5, 10), Vector3(2, 3, 6), Color(0.67, 0.35, 0.25))
		box(Vector3(14, 1.5, -7), Vector3(2, 3, 6), Color(0.67, 0.35, 0.25))
		# Ramp collision is handled by the native simulation.
		box(Vector3(-6, 0.9, -15), Vector3(8, 0.2, 10.2), Color(0.43, 0.45, 0.45), -atan(0.2))
		box(Vector3(-6, 1.9, -6.5), Vector3(8, 0.2, 7), Color(0.43, 0.45, 0.45))
		for n in [-1, 1]:
			box(Vector3(n * 78, 0.5, 0), Vector3(0.5, 1, 156), Color(0.72, 0.7, 0.62))
			box(Vector3(0, 0.5, n * 78), Vector3(156, 1, 0.5), Color(0.72, 0.7, 0.62))
	else:
		make_terrain()
		for n in [-1, 1]:
			box(Vector3(n * 78, 1.0, 0), Vector3(0.5, 2, 156), Color(0.5, 0.45, 0.32))
			box(Vector3(0, 1.0, n * 78), Vector3(156, 2, 0.5), Color(0.5, 0.45, 0.32))
	if is_instance_valid(map_select): map_select.select(selected_map)

func select_map(kind: int) -> void:
	if mode == "menu": rebuild_map(kind)

func spawn_for(id: int) -> Vector3:
	return Vector3(float(cars.keys().find(id)) * 4.0, 1.0 if selected_map == 1 else 0.0, -8.0)

func button(parent: Control, text: String, callback: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(180, 48)
	b.pressed.connect(callback)
	parent.add_child(b)
	return b

func panel_style(background: Color, border: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(10.0)
	return style

func make_theme() -> Theme:
	var theme := Theme.new()
	var normal := panel_style(Color(0.09, 0.15, 0.20, 0.96), Color(0.20, 0.31, 0.38))
	var hover := panel_style(Color(0.13, 0.29, 0.36), Color(0.30, 0.75, 0.82))
	var pressed := panel_style(Color(0.08, 0.40, 0.46), Color(0.46, 0.90, 0.92))
	for kind in ["Button", "OptionButton"]:
		theme.set_stylebox("normal", kind, normal)
		theme.set_stylebox("hover", kind, hover)
		theme.set_stylebox("pressed", kind, pressed)
		theme.set_color("font_color", kind, Color(0.86, 0.94, 0.96))
		theme.set_color("font_hover_color", kind, Color.WHITE)
		theme.set_font_size("font_size", kind, 17)
	theme.set_stylebox("normal", "LineEdit", normal)
	theme.set_stylebox("focus", "LineEdit", hover)
	theme.set_color("font_color", "LineEdit", Color(0.9, 0.96, 0.98))
	theme.set_font_size("font_size", "LineEdit", 17)
	theme.set_color("font_color", "Label", Color(0.86, 0.93, 0.95))
	return theme

func build_ui() -> void:
	interface_theme = make_theme()
	var layer := CanvasLayer.new()
	add_child(layer)
	menu = Control.new()
	menu.theme = interface_theme
	menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(menu)
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.02, 0.04, 0.06, 0.78)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	menu.add_child(backdrop)
	var scroller := ScrollContainer.new()
	scroller.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scroller.offset_left = 30
	scroller.offset_top = 20
	scroller.offset_right = -600
	scroller.offset_bottom = -20
	scroller.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	menu.add_child(scroller)
	var column := VBoxContainer.new()
	column.custom_minimum_size.x = 510
	column.add_theme_constant_override("separation", 10)
	scroller.add_child(column)
	var title := Label.new()
	title.text = "FLEXDRIVE"
	title.add_theme_font_size_override("font_size", 40)
	column.add_child(title)
	var subtitle := Label.new()
	subtitle.text = "SOFT-BODY TEST ARENA"
	column.add_child(subtitle)
	var vehicle_select := OptionButton.new()
	for label in ["SEDAN · STANDARD PHYSICS", "SEDAN · SPORT PHYSICS", "SEDAN · HEAVY PHYSICS"]:
		vehicle_select.add_item("VEHICLE: " + label)
	vehicle_select.item_selected.connect(func(index: int): selected_vehicle = index)
	column.add_child(vehicle_select)
	map_select = OptionButton.new()
	map_select.add_item("MAP: TEST ARENA")
	map_select.add_item("MAP: OFF ROAD")
	map_select.item_selected.connect(select_map)
	column.add_child(map_select)
	button(column, "DRIVE SOLO", start_solo)
	var limit_row := HBoxContainer.new()
	var limit_label := Label.new()
	limit_label.text = "MAX PLAYERS"
	limit_row.add_child(limit_label)
	var limit := SpinBox.new()
	limit.min_value = 2
	limit.max_value = MAX_PLAYERS
	limit.value = player_limit
	limit.value_changed.connect(func(value: float): player_limit = int(value))
	limit_row.add_child(limit)
	column.add_child(limit_row)
	button(column, "HOST LAN", host_game)
	address = LineEdit.new()
	address.placeholder_text = "Host IP address"
	address.text = "127.0.0.1"
	address.custom_minimum_size = Vector2(200, 44)
	var connection_row := HBoxContainer.new()
	connection_row.add_child(address)
	port_input = SpinBox.new()
	port_input.min_value = 1024
	port_input.max_value = 65535
	port_input.value = game_port
	port_input.custom_minimum_size = Vector2(110, 44)
	port_input.value_changed.connect(func(value: float): game_port = int(value))
	connection_row.add_child(port_input)
	column.add_child(connection_row)
	button(column, "JOIN LAN", join_game)
	button(column, "DISCOVER LAN", discover_games)
	var quality := OptionButton.new()
	for label in ["LOW", "MEDIUM", "HIGH", "ULTRA"]:
		quality.add_item("QUALITY: " + label)
	quality.select(physics_quality)
	quality.item_selected.connect(set_quality)
	column.add_child(quality)
	var sensitivity_label := Label.new()
	sensitivity_label.text = "STEERING SENSITIVITY"
	column.add_child(sensitivity_label)
	var sensitivity := HSlider.new()
	sensitivity.min_value = 0.3
	sensitivity.max_value = 2.0
	sensitivity.step = 0.05
	sensitivity.value = steering_sensitivity
	sensitivity.value_changed.connect(set_steering_sensitivity)
	column.add_child(sensitivity)
	mobile_slider(column, "ORBIT CAMERA SENSITIVITY", 0.25, 3.0, camera_sensitivity, func(v: float): camera_sensitivity = v; save_settings())
	if OS.has_feature("mobile"):
		mobile_slider(column, "JOYSTICK DEADZONE", 0.0, 0.45, mobile_deadzone, func(v: float): mobile_deadzone = v; update_mobile_settings())
		mobile_slider(column, "JOYSTICK TRAVEL", 0.5, 1.5, mobile_displacement, func(v: float): mobile_displacement = v; update_mobile_settings())
		mobile_slider(column, "MOBILE CONTROL SIZE", 0.7, 1.3, mobile_scale, func(v: float): mobile_scale = v; update_mobile_settings())
		mobile_slider(column, "MOBILE CONTROL OPACITY", 0.25, 1.0, mobile_opacity, func(v: float): mobile_opacity = v; update_mobile_settings())
	var volume_label := Label.new()
	volume_label.text = "AUDIO VOLUME"
	column.add_child(volume_label)
	var volume := HSlider.new()
	volume.min_value = 0.0
	volume.max_value = 1.0
	volume.step = 0.025
	volume.value = audio_volume
	volume.value_changed.connect(set_audio_volume)
	column.add_child(volume)
	var fps := OptionButton.new()
	for label in ["FRAME LIMIT: 30 FPS", "FRAME LIMIT: 60 FPS", "FRAME LIMIT: UNLIMITED"]: fps.add_item(label)
	fps.select(0 if frame_limit == 30 else (1 if frame_limit == 60 else 2))
	fps.item_selected.connect(set_frame_limit)
	column.add_child(fps)
	status_label = Label.new()
	status_label.text = "W/S DRIVE   A/D STEER   SPACE BRAKE\nR REPAIR   C CAMERA   H LIGHTS   I INSPECT   ESC PAUSE"
	column.add_child(status_label)
	hud = Label.new()
	hud.position = Vector2(24, 18)
	hud.add_theme_font_size_override("font_size", 20)
	hud.visible = false
	layer.add_child(hud)
	inspection_label = Label.new()
	inspection_label.position = Vector2(24, 92)
	inspection_label.add_theme_font_size_override("font_size", 17)
	inspection_label.visible = false
	layer.add_child(inspection_label)
	inspection_button = Button.new()
	inspection_button.theme = interface_theme
	inspection_button.text = "INSPECT"
	inspection_button.position = Vector2(350, 18)
	inspection_button.size = Vector2(110, 45)
	inspection_button.pressed.connect(toggle_inspection)
	inspection_button.visible = false
	layer.add_child(inspection_button)
	var leave := Button.new()
	leave.theme = interface_theme
	pause_button = leave
	leave.visible = false
	leave.text = "PAUSE"
	leave.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	leave.position = Vector2(-120, 15)
	leave.size = Vector2(100, 45)
	leave.pressed.connect(toggle_pause)
	layer.add_child(leave)
	mobile_controls = MobileControls.new()
	mobile_controls.visible = false
	layer.add_child(mobile_controls)
	mobile_controls.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mobile_controls.configure(mobile_deadzone, mobile_displacement, mobile_scale, mobile_opacity, mobile_layout)
	mobile_controls.layout_changed.connect(save_mobile_layout)
	orbit_input = OrbitInput.new()
	layer.add_child(orbit_input)
	orbit_input.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	orbit_input.mobile_controls = mobile_controls
	orbit_input.rotated.connect(orbit_rotate)
	orbit_input.zoomed.connect(orbit_zoom)
	if OS.has_feature("mobile"):
		var actions := HBoxContainer.new()
		mobile_actions = actions
		actions.theme = interface_theme
		actions.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		actions.offset_left = -540
		actions.offset_right = -24
		actions.offset_top = 24
		actions.offset_bottom = 68
		actions.add_theme_constant_override("separation", 6)
		actions.visible = false
		layer.add_child(actions)
		for spec in [["CAM", toggle_camera], ["REPAIR", reset_local_car], ["LIGHTS", toggle_headlights], ["INSPECT", toggle_inspection], ["LAYOUT", toggle_mobile_layout], ["PAUSE", toggle_pause]]:
			var action_button := Button.new()
			action_button.text = spec[0]
			action_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			action_button.pressed.connect(spec[1])
			actions.add_child(action_button)
	pause_menu = Control.new()
	pause_menu.theme = interface_theme
	pause_menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pause_menu.visible = false
	layer.add_child(pause_menu)
	var shade := ColorRect.new()
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.color = Color(0.015, 0.025, 0.04, 0.8)
	pause_menu.add_child(shade)
	var pause_column := VBoxContainer.new()
	pause_column.position = Vector2(40, 40)
	pause_column.add_theme_constant_override("separation", 12)
	pause_menu.add_child(pause_column)
	var heading := Label.new()
	heading.text = "PAUSED"
	heading.add_theme_font_size_override("font_size", 36)
	pause_column.add_child(heading)
	button(pause_column, "RESUME", toggle_pause)
	button(pause_column, "RESET & REPAIR", reset_local_car)
	button(pause_column, "SWITCH CAMERA", toggle_camera)
	button(pause_column, "HEADLIGHTS", toggle_headlights)
	button(pause_column, "LEAVE SESSION", leave_game)

func build_audio() -> void:
	if DisplayServer.get_name() == "headless": return
	engine_player = AudioStreamPlayer.new()
	var generator := AudioStreamGenerator.new()
	generator.mix_rate = 22050.0
	generator.buffer_length = 0.12
	engine_player.stream = generator
	engine_player.volume_db = linear_to_db(maxf(audio_volume, 0.0001))
	add_child(engine_player)
	engine_player.play()
	engine_playback = engine_player.get_stream_playback()

func fill_audio(_delta: float) -> void:
	if engine_playback == null or not cars.has(local_id): return
	var speed: float = cars[local_id].speed
	if previous_speed - speed > 2.5: collision_envelope = minf(1.0, (previous_speed - speed) / 12.0)
	previous_speed = speed
	var frames := mini(engine_playback.get_frames_available(), 4096)
	if frames <= 0: return
	var samples := PackedVector2Array()
	samples.resize(frames)
	var rpm: float = cars[local_id].rpm
	var frequency := clampf(rpm / 30.0, 30.0, 240.0)
	var gain := 0.12 + absf(local_controls.y) * 0.08
	for i in frames:
		audio_phase = fposmod(audio_phase + TAU * frequency / 22050.0, TAU)
		var sample := (sin(audio_phase) + 0.25 * sin(audio_phase * 2.0)) * gain
		if collision_envelope > 0.001:
			sample += randf_range(-1.0, 1.0) * collision_envelope * 0.45
			collision_envelope *= 0.998
		samples[i] = Vector2(sample, sample)
	engine_playback.push_buffer(samples)

func set_quality(level: int) -> void:
	physics_quality = clampi(level, 0, 3)
	sun.shadow_enabled = physics_quality >= 2
	save_settings()
	for car in cars.values():
		if car.sim != null:
			car.sim.set_quality(physics_quality)

func create_car(id: int) -> void:
	if cars.has(id): return
	var view := CarView.new()
	add_child(view)
	var sim = null
	if mode == "solo" or multiplayer.is_server():
		sim = ClassDB.instantiate("FlexVehicle")
		if sim == null:
			status_label.text = "Native vehicle extension missing for this platform."
			view.queue_free()
			return
		sim.set_quality(physics_quality)
		sim.set_variant(selected_vehicle if id == local_id else 0)
		sim.set_map(selected_map)
		sim.reset(Vector3(float(cars.size()) * 4.0, 1.0 if selected_map == 1 else 0.0, -8))
		view.set_state(sim.positions(), true)
	vehicle_kinds[id] = selected_vehicle if id == local_id and mode != "client" else 0
	view.set_variant(vehicle_kinds[id])
	view.set_cockpit(first_person and id == local_id)
	cars[id] = {"view": view, "sim": sim, "speed": 0.0, "damage": 0.0, "rpm": 900.0, "gear": 1}
	lights[id] = false
	controls[id] = Vector3.ZERO
	last_input[id] = Time.get_ticks_msec()

func extension_available() -> bool:
	if ClassDB.class_exists("FlexVehicle"): return true
	status_label.text = "Native FlexDrive extension is unavailable for this platform."
	return false

func set_driving_ui(visible_now: bool) -> void:
	pause_button.visible = visible_now and not OS.has_feature("mobile")
	inspection_button.visible = visible_now and not OS.has_feature("mobile")
	if is_instance_valid(mobile_actions): mobile_actions.visible = visible_now
	if is_instance_valid(mobile_controls): mobile_controls.set_active(visible_now and OS.has_feature("mobile"))

func start_solo() -> void:
	if not extension_available(): return
	mode = "solo"
	local_id = 1
	menu.visible = false
	hud.visible = true
	set_driving_ui(true)
	create_car(1)

func host_game() -> void:
	if not extension_available(): return
	if game_port == DISCOVERY_PORT:
		status_label.text = "The game port must differ from the discovery port %d." % DISCOVERY_PORT
		return
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(game_port, player_limit - 1)
	if err != OK:
		status_label.text = "Could not host on UDP port %d (error %d)." % [game_port, err]
		return
	multiplayer.multiplayer_peer = peer
	mode = "host"
	local_id = 1
	menu.visible = false
	hud.visible = true
	set_driving_ui(true)
	create_car(1)
	start_discovery(true)

func join_game() -> void:
	var host := address.text.strip_edges()
	if host.is_empty():
		status_label.text = "Enter a host IP address."
		return
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(host, game_port)
	if err != OK:
		status_label.text = "Unable to connect (error %d)." % err
		return
	multiplayer.multiplayer_peer = peer
	mode = "client"
	awaiting_connection = true
	status_label.text = "Connecting to %s…" % host

func start_discovery(host: bool) -> void:
	if discovery: discovery.close()
	discovery = PacketPeerUDP.new()
	discovery.set_broadcast_enabled(true)
	var err := discovery.bind(DISCOVERY_PORT if host else 0, "*")
	if err != OK:
		status_label.text = "LAN discovery could not bind UDP: %d" % err
		discovery = null

func discover_games() -> void:
	start_discovery(false)
	if discovery:
		status_label.text = "Searching LAN… allow UDP ports %d and %d through the firewall." % [game_port, DISCOVERY_PORT]
		discovery.set_dest_address("255.255.255.255", DISCOVERY_PORT)
		discovery.put_packet("FLEXDRIVE_DISCOVER_1".to_utf8_buffer())

func process_discovery() -> void:
	if not discovery: return
	while discovery.get_available_packet_count() > 0:
		var packet := discovery.get_packet().get_string_from_utf8()
		var ip := discovery.get_packet_ip()
		var port := discovery.get_packet_port()
		if mode == "host" and packet == "FLEXDRIVE_DISCOVER_1":
			discovery.set_dest_address(ip, port)
			discovery.put_packet(("FLEXDRIVE_HOST_1:%d/%d:%d" % [cars.size(), player_limit, game_port]).to_utf8_buffer())
		elif mode == "menu" and packet.begins_with("FLEXDRIVE_HOST_1:"):
			var fields := packet.trim_prefix("FLEXDRIVE_HOST_1:").split(":")
			if fields.size() != 2 or not fields[1].is_valid_int(): continue
			var found_port := int(fields[1])
			if found_port < 1024 or found_port > 65535: continue
			address.text = ip
			game_port = found_port
			port_input.value = found_port
			status_label.text = "Found %s:%d (%s players). Press JOIN LAN." % [ip, found_port, fields[0]]

func _on_connected() -> void:
	if mode != "client": return
	awaiting_connection = false
	local_id = multiplayer.get_unique_id()
	var server_peer = multiplayer.multiplayer_peer.get_peer(1)
	if server_peer: server_peer.set_timeout(8, 3000, 8000)
	request_vehicle.rpc_id(1, selected_vehicle)
	menu.visible = false
	hud.visible = true
	set_driving_ui(true)

func _on_connection_failed() -> void:
	awaiting_connection = false
	leave_game()
	status_label.text = "Connection failed. Check IP, LAN, and firewall."

func _on_server_disconnected() -> void:
	leave_game()
	status_label.text = "Host disconnected."

func _on_peer_connected(id: int) -> void:
	if mode == "host":
		var peer = multiplayer.multiplayer_peer.get_peer(id)
		if peer: peer.set_timeout(8, 3000, 8000)
		create_car(id)

func _on_peer_disconnected(id: int) -> void:
	remove_car(id)

func remove_car(id: int) -> void:
	if cars.has(id):
		cars[id].view.queue_free()
		cars.erase(id)
	controls.erase(id)
	last_input.erase(id)
	vehicle_kinds.erase(id)
	lights.erase(id)

func leave_game() -> void:
	for id in cars.keys(): remove_car(id)
	if discovery: discovery.close()
	discovery = null
	if multiplayer.multiplayer_peer: multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = null
	mode = "menu"
	paused = false
	first_person = false
	camera_mode = 0
	if is_instance_valid(orbit_input): orbit_input.set_enabled(false)
	inspecting = false
	inspection_label.visible = false
	headlights_on = false
	pause_menu.visible = false
	previous_speed = 0.0
	collision_envelope = 0.0
	menu.visible = true
	hud.visible = false
	set_driving_ui(false)
	for key in touch_controls: touch_controls[key] = false
	if is_instance_valid(mobile_controls): mobile_controls.set_active(false)

@rpc("any_peer", "call_remote", "unreliable_ordered")
func send_controls(v: Vector3) -> void:
	if mode != "host": return
	var id := multiplayer.get_remote_sender_id()
	if not cars.has(id) or not v.is_finite(): return
	controls[id] = Vector3(clampf(v.x, -1, 1), clampf(v.y, -1, 1), clampf(v.z, 0, 1))
	last_input[id] = Time.get_ticks_msec()

@rpc("authority", "call_remote", "unreliable_ordered")
func receive_snapshot(states: Dictionary, world_map: int) -> void:
	if mode != "client": return
	if selected_map != clampi(world_map, 0, 1): rebuild_map(world_map)
	for id in states:
		if not cars.has(id): create_car(id)
		if cars.has(id):
			var s: Array = states[id]
			if s.size() == 10 and s[0] is PackedVector3Array and s[3] is PackedVector3Array and s[4] is Vector3 and s[9] is Vector2:
				cars[id].view.set_state(s[0], false, s[3])
				cars[id].view.steering_angles = s[9]
				cars[id].view.set_variant(int(s[5]))
				cars[id].speed = s[1]
				cars[id].damage = s[2]
				cars[id].view.set_damage(float(s[2]))
				cars[id].rpm = s[6]
				cars[id].gear = s[7]
				lights[id] = bool(s[8])
				cars[id].view.set_lamps(lights[id], s[4].z > 0.1)
	for id in cars.keys():
		if not states.has(id): remove_car(id)

@rpc("any_peer", "call_remote", "reliable")
func request_headlights(enabled: bool) -> void:
	if mode != "host": return
	var id := multiplayer.get_remote_sender_id()
	if cars.has(id): lights[id] = enabled

@rpc("any_peer", "call_remote", "reliable")
func request_vehicle(kind: int) -> void:
	if mode != "host": return
	var id := multiplayer.get_remote_sender_id()
	if not cars.has(id): create_car(id)
	if not cars.has(id): return
	vehicle_kinds[id] = clampi(kind, 0, 2)
	cars[id].sim.set_variant(vehicle_kinds[id])
	cars[id].sim.reset(spawn_for(id))
	cars[id].view.set_variant(vehicle_kinds[id])

@rpc("any_peer", "call_remote", "reliable")
func request_reset() -> void:
	if mode != "host": return
	var id := multiplayer.get_remote_sender_id()
	if cars.has(id): cars[id].sim.reset(spawn_for(id))

func reset_local_car() -> void:
	if mode == "client": request_reset.rpc_id(1)
	elif cars.has(local_id): cars[local_id].sim.reset(spawn_for(local_id))

func toggle_pause() -> void:
	if mode == "menu": return
	paused = not paused
	if is_instance_valid(orbit_input): orbit_input.set_enabled(not paused and camera_mode == 3 and not inspecting)
	pause_menu.visible = paused
	for key in touch_controls: touch_controls[key] = false
	if is_instance_valid(mobile_controls): mobile_controls.set_active(not paused and not inspecting and OS.has_feature("mobile"))

func toggle_inspection() -> void:
	if mode == "menu": return
	inspecting = not inspecting
	if is_instance_valid(orbit_input): orbit_input.set_enabled(not inspecting and not paused and camera_mode == 3)
	inspection_label.visible = inspecting
	if inspecting:
		first_person = false
		for key in touch_controls: touch_controls[key] = false
	if is_instance_valid(mobile_controls): mobile_controls.set_active(not inspecting and not paused and OS.has_feature("mobile"))
	if cars.has(local_id): cars[local_id].view.set_cockpit(first_person)

func orbit_rotate(relative: Vector2) -> void:
	orbit_yaw -= relative.x * 0.006 * camera_sensitivity
	orbit_pitch = clampf(orbit_pitch - relative.y * 0.006 * camera_sensitivity, -0.15, 1.25)

func orbit_zoom(factor: float) -> void:
	orbit_distance = clampf(orbit_distance * factor, 3.0, 18.0)

func toggle_camera() -> void:
	if mode == "menu": return
	if inspecting: toggle_inspection()
	camera_mode = (camera_mode + 1) % 4
	first_person = camera_mode == 1
	if is_instance_valid(orbit_input): orbit_input.set_enabled(camera_mode == 3 and not paused)
	if cars.has(local_id): cars[local_id].view.set_cockpit(first_person)

func toggle_headlights() -> void:
	if mode == "menu": return
	headlights_on = not headlights_on
	if mode == "client": request_headlights.rpc_id(1, headlights_on)
	else: lights[local_id] = headlights_on
	if cars.has(local_id): cars[local_id].view.set_lamps(headlights_on, local_controls.z > 0.1)

func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo: return
	if event.keycode == KEY_ESCAPE and mode != "menu": toggle_pause()
	elif event.keycode == KEY_R and mode != "menu": reset_local_car()
	elif event.keycode == KEY_C: toggle_camera()
	elif event.keycode == KEY_H: toggle_headlights()
	elif event.keycode == KEY_I: toggle_inspection()

func _physics_process(delta: float) -> void:
	process_discovery()
	if mode == "menu" or awaiting_connection: return
	if paused and mode == "solo": return
	var steer := float(Input.is_key_pressed(KEY_D) or touch_controls.right) - float(Input.is_key_pressed(KEY_A) or touch_controls.left)
	var throttle := float(Input.is_key_pressed(KEY_W) or touch_controls.forward) - float(Input.is_key_pressed(KEY_S) or touch_controls.reverse)
	var braking := float(Input.is_key_pressed(KEY_SPACE) or touch_controls.brake)
	if is_instance_valid(mobile_controls) and mobile_controls.active:
		var mobile: Vector3 = mobile_controls.values()
		if mobile_controls.has_owner("steer") or absf(mobile.x) > 0.001: steer = mobile.x
		if mobile_controls.has_owner("throttle") or mobile_controls.has_owner("reverse"): throttle = mobile.y
		braking = maxf(braking, mobile.z)
	if Input.get_connected_joypads().size() > 0:
		var joy := Input.get_connected_joypads()[0]
		var axis := Input.get_joy_axis(joy, JOY_AXIS_LEFT_X)
		if absf(axis) > 0.15: steer = axis
		var accelerator := maxf(0.0, Input.get_joy_axis(joy, JOY_AXIS_TRIGGER_RIGHT))
		var reverse := maxf(0.0, Input.get_joy_axis(joy, JOY_AXIS_TRIGGER_LEFT))
		if accelerator > 0.05 or reverse > 0.05: throttle = accelerator - reverse
		if Input.is_joy_button_pressed(joy, JOY_BUTTON_A): braking = 1.0
	local_controls = Vector3(clampf(steer * steering_sensitivity, -1.0, 1.0), throttle, braking)
	if paused or inspecting or (is_instance_valid(mobile_controls) and mobile_controls.editing): local_controls = Vector3(0, 0, 1)
	if mode == "client":
		input_clock += delta
		if input_clock >= 1.0 / 30.0:
			input_clock = 0
			send_controls.rpc_id(1, local_controls)
		return
	controls[local_id] = local_controls
	for id in cars:
		var sim = cars[id].sim
		var input: Vector3 = controls.get(id, Vector3.ZERO)
		if id != local_id and Time.get_ticks_msec() - int(last_input.get(id, 0)) > 500:
			input = Vector3.ZERO
		sim.set_controls(input.x, input.y, input.z)
		sim.advance(delta)
	var ids := cars.keys()
	for i in ids.size():
		for j in range(i + 1, ids.size()):
			cars[ids[i]].sim.collide(cars[ids[j]].sim)
	for id in cars:
		var sim = cars[id].sim
		cars[id].view.set_state(sim.positions(), true, sim.velocities())
		cars[id].view.steering_angles = Vector2(sim.steering_angle(2), sim.steering_angle(3))
		cars[id].speed = sim.speed()
		cars[id].damage = sim.damage()
		cars[id].view.set_damage(cars[id].damage)
		cars[id].rpm = sim.rpm()
		cars[id].gear = sim.gear()
		cars[id].view.set_lamps(lights.get(id, false), controls[id].z > 0.1)
	if mode == "host":
		snapshot_clock += delta
		if snapshot_clock >= 1.0 / 20.0:
			snapshot_clock = 0
			var states := {}
			for id in cars:
				states[id] = [cars[id].sim.positions(), cars[id].speed, cars[id].damage, cars[id].sim.velocities(), controls[id], vehicle_kinds[id], cars[id].rpm, cars[id].gear, lights[id], cars[id].view.steering_angles]
			receive_snapshot.rpc(states, selected_map)

func _process(delta: float) -> void:
	if mode == "menu" or not cars.has(local_id): return
	var view = cars[local_id].view
	var target: Vector3 = view.center()
	var forward: Vector3 = view.forward()
	var desired: Vector3 = target - forward * 8.0 + Vector3.UP * 4.2
	if camera_mode == 1:
		desired = view.cockpit_position()
	elif camera_mode == 2:
		desired = target + forward * 1.45 + Vector3.UP * 1.05
	elif camera_mode == 3:
		var offset := Vector3(sin(orbit_yaw) * cos(orbit_pitch), sin(orbit_pitch), -cos(orbit_yaw) * cos(orbit_pitch))
		desired = target + Vector3.UP * 0.5 + offset * orbit_distance
	if inspecting:
		inspection_yaw += (float(Input.is_key_pressed(KEY_RIGHT)) - float(Input.is_key_pressed(KEY_LEFT))) * delta * 1.5
		inspection_pitch = clampf(inspection_pitch + (float(Input.is_key_pressed(KEY_UP)) - float(Input.is_key_pressed(KEY_DOWN))) * delta, 0.1, 1.2)
		var orbit := Vector3(sin(inspection_yaw) * cos(inspection_pitch), sin(inspection_pitch), -cos(inspection_yaw) * cos(inspection_pitch))
		desired = target + orbit * inspection_distance
		var label := "DAMAGE INSPECTION  ·  ARROW KEYS ORBIT  ·  R REPAIR  ·  I EXIT\n"
		if mode == "client":
			label += "STRUCTURAL DAMAGE %d%%  (host estimate)" % int(cars[local_id].damage * 100)
		else:
			label += "STRUCTURAL DAMAGE %d%%  ·  FAILED BEAMS %d / %d" % [int(cars[local_id].sim.damage() * 100), cars[local_id].sim.broken_beams(), cars[local_id].sim.beam_count()]
		inspection_label.text = label
	if camera_mode == 3 or inspecting:
		var focus: Vector3 = target + Vector3.UP * 0.6
		var query := PhysicsRayQueryParameters3D.create(focus, desired)
		query.collision_mask = 128
		var hit := get_world_3d().direct_space_state.intersect_ray(query)
		if not hit.is_empty(): desired = hit.position + hit.normal * 0.25
		var ground_height := terrain_height(desired.x, desired.z) if selected_map == 1 else 0.0
		desired.y = maxf(desired.y, ground_height + 0.35)
	camera.position = desired if camera_mode in [1, 2] and not inspecting else camera.position.lerp(desired, minf(delta * 5, 1.0))
	var look_target: Vector3 = desired + forward * 15.0 if camera_mode in [1, 2] and not inspecting else target + Vector3.UP * 0.6
	if camera.position.distance_to(look_target) > 0.1:
		var direction := (look_target - camera.position).normalized()
		var up := Vector3.FORWARD if absf(direction.dot(Vector3.UP)) > 0.98 else Vector3.UP
		camera.look_at(look_target, up)
	var gear: int = cars[local_id].gear
	var gear_label := "R" if gear < 0 else str(gear)
	hud.text = "%03d km/h    %04d RPM    GEAR %s\nDAMAGE %d%%   %s  ·  %d PLAYER(S)" % [int(cars[local_id].speed * 3.6), int(cars[local_id].rpm), gear_label, int(cars[local_id].damage * 100), mode.to_upper(), cars.size()]
	fill_audio(delta)
