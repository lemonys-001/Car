extends SceneTree

# A real render of the unreviewed offline partition. This is asset review,
# not a detachment simulation or a claim that the selection is a bumper.
func _initialize() -> void:
	call_deferred("run_test")

func capture(name: String) -> bool:
	await RenderingServer.frame_post_draw
	var folder := OS.get_environment("FLEXDRIVE_SHOTS_DIR")
	if folder.is_empty(): return false
	var image := root.get_texture().get_image()
	return not image.is_empty() and image.save_png(folder.path_join(name + ".png")) == OK

func run_test() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Asset review requires a graphical renderer")
		quit(1)
		return
	var world := Node3D.new()
	root.add_child(world)
	var environment := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.035, 0.06, 0.08)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.8, 0.86, 0.9)
	env.ambient_light_energy = 0.9
	environment.environment = env
	world.add_child(environment)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-42, -35, 0)
	light.light_energy = 1.4
	world.add_child(light)
	var camera := Camera3D.new()
	camera.current = true
	camera.fov = 33.0
	world.add_child(camera)
	camera.position = Vector3(5.3, 2.65, 6.2)
	camera.look_at(Vector3(0, 0.65, 0), Vector3.UP)
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var path := ProjectSettings.globalize_path("res://").path_join("../art/sedan/sedan_fascia_candidate.glb").simplify_path()
	if doc.append_from_file(path, state) != OK:
		push_error("Could not load the candidate source GLB")
		quit(1)
		return
	var model := doc.generate_scene(state) as Node3D
	if model == null:
		push_error("Could not instantiate the candidate")
		quit(1)
		return
	world.add_child(model)
	await process_frame
	if not await capture("13-candidate-assembled"):
		push_error("Could not capture assembled candidate")
		quit(1)
		return
	var candidates := 0
	for node in model.find_children("*", "MeshInstance3D", true, false):
		if String(node.name).begins_with("UNREVIEWED_FASCIA_"):
			candidates += 1
		else:
			node.visible = false
	if candidates != 5:
		push_error("Expected five candidate material meshes, found %d" % candidates)
		quit(1)
		return
	# A close front view makes the actual triangle selection reviewable rather
	# than inferring its shape from a tiny full-car thumbnail.
	camera.position = Vector3(0, 1.10, 5.1)
	camera.look_at(Vector3(0, 0.53, 1.95), Vector3.UP)
	await process_frame
	if not await capture("14-candidate-isolated"):
		push_error("Could not capture isolated candidate")
		quit(1)
		return
	for node in model.find_children("*", "MeshInstance3D", true, false):
		node.visible = not String(node.name).begins_with("UNREVIEWED_FASCIA_")
	await process_frame
	if not await capture("15-candidate-remainder"):
		push_error("Could not capture the remaining body")
		quit(1)
		return
	print("Rendered unreviewed sedan fascia and remaining body")
	world.queue_free()
	await process_frame
	quit(0)
