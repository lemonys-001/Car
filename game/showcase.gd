extends SubViewportContainer

# The showcase instantiates the same attributed source model used by the game.
# It is presentation only: dragging rotates this preview, not the player's car.
var preview_root: Node3D
var model: Node3D
var drag_index := -1
var mouse_dragging := false
var auto_rotation := true

func _ready() -> void:
	stretch = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	gui_input.connect(handle_input)
	# Dedicated/headless servers have no renderer and need no preview world.
	if DisplayServer.get_name() == "headless": return
	var viewport := SubViewport.new()
	viewport.name = "ShowcaseViewport"
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.size = Vector2i(960, 720)
	add_child(viewport)
	preview_root = Node3D.new()
	viewport.add_child(preview_root)
	var world := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.043, 0.059, 0.055)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.75, 0.80, 0.70)
	env.ambient_light_energy = 0.85
	world.environment = env
	preview_root.add_child(world)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-42, -35, 0)
	key.light_energy = 1.3
	key.shadow_enabled = false
	preview_root.add_child(key)
	var platform := MeshInstance3D.new()
	var disk := CylinderMesh.new()
	disk.top_radius = 5.0
	disk.bottom_radius = 5.0
	disk.height = 0.08
	disk.radial_segments = 48
	platform.mesh = disk
	var floor_mat := StandardMaterial3D.new()
	floor_mat.albedo_color = Color(0.075, 0.10, 0.08)
	floor_mat.metallic = 0.32
	floor_mat.roughness = 0.52
	platform.material_override = floor_mat
	platform.position.y = -0.05
	preview_root.add_child(platform)
	var camera := Camera3D.new()
	camera.current = true
	camera.fov = 33.0
	# Leave the vehicle unobstructed by the navigation and page panel.
	camera.h_offset = -0.9
	preview_root.add_child(camera)
	camera.position = Vector3(5.3, 2.65, 6.2)
	camera.look_at(Vector3(0, 0.75, 0), Vector3.UP)
	set_vehicle(0)

func set_vehicle(kind: int) -> void:
	if not is_instance_valid(preview_root): return
	var paths := ["res://assets/sedan.glb", "res://assets/rally_coupe_basalto.glb", "res://assets/rally_pickup_cuscuz.glb"]
	var resource: PackedScene = load(paths[clampi(kind, 0, 2)])
	if resource == null:
		push_error("Showcase vehicle model could not be loaded")
		return
	if is_instance_valid(model):
		preview_root.remove_child(model)
		model.queue_free()
	model = resource.instantiate() as Node3D
	model.name = "VehiclePreview"
	preview_root.add_child(model)

func handle_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		mouse_dragging = event.pressed
		if mouse_dragging: auto_rotation = false
	elif event is InputEventMouseMotion and mouse_dragging:
		rotate_preview(event.relative.x)
	elif event is InputEventScreenTouch:
		if event.pressed and drag_index < 0:
			drag_index = event.index
			auto_rotation = false
		elif (not event.pressed or event.canceled) and event.index == drag_index:
			drag_index = -1
	elif event is InputEventScreenDrag and event.index == drag_index:
		rotate_preview(event.relative.x)

func rotate_preview(pixels: float) -> void:
	if is_instance_valid(model): model.rotation.y += pixels * 0.008

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		drag_index = -1
		mouse_dragging = false

func _process(delta: float) -> void:
	if is_instance_valid(model) and auto_rotation and is_visible_in_tree():
		model.rotate_y(delta * 0.10)
