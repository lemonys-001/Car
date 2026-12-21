extends SceneTree

func _initialize() -> void:
	call_deferred("run_test")

func fail(message: String) -> void:
	push_error("LAN smoke test: " + message)
	quit(1)

func run_test() -> void:
	var host := OS.get_cmdline_user_args().has("host")
	var scene = load("res://main.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	if not scene.has_method("start_solo"):
		push_error("Main game script failed to load")
		quit(1)
		return
	if host:
		scene.host_game()
		if scene.mode != "host":
			fail("host could not start")
			return
		var deadline := Time.get_ticks_msec() + 15000
		while scene.cars.size() < 3 and Time.get_ticks_msec() < deadline:
			await create_timer(0.1).timeout
		if scene.cars.size() < 3:
			fail("two clients did not join")
			return
		var remotes: Array = []
		for id in scene.cars:
			if id != 1: remotes.append(id)
		# Place one remote in front of the real test wall so its transmitted
		# throttle produces a crash and persistent, replicated deformation.
		scene.cars[remotes[0]].sim.reset(Vector3(0, 0, 12))
		var starts: Array[Vector3] = []
		for id in remotes: starts.append(scene.cars[id].sim.positions()[0])
		var saw_steering := false
		var saw_throttle := false
		var sample_until := Time.get_ticks_msec() + 4000
		while Time.get_ticks_msec() < sample_until:
			for id in remotes:
				if scene.controls.has(id):
					if absf(scene.controls[id].x) > 0.1: saw_steering = true
					if scene.controls[id].y > 0.1: saw_throttle = true
			await create_timer(0.05).timeout
		if not saw_steering or not saw_throttle:
			fail("steering and throttle were not received by host")
			return
		for i in remotes.size():
			if not scene.cars.has(remotes[i]):
				fail("client disconnected prematurely")
				return
			var finish: Vector3 = scene.cars[remotes[i]].sim.positions()[0]
			if finish.distance_to(starts[i]) < 1.0:
				fail("remote controls did not move host-authoritative vehicle")
				return
		if scene.cars[remotes[0]].damage <= 0.001:
			fail("remote wall crash did not cause damage")
			return
		print("LAN host received two clients, controls, and crash damage")
		deadline = Time.get_ticks_msec() + 16000
		while scene.cars.size() > 1 and Time.get_ticks_msec() < deadline:
			await create_timer(0.1).timeout
		if scene.cars.size() != 1:
			fail("disconnected clients were not removed")
			return
		print("LAN host removed disconnected clients")
	else:
		# One client tests direct IP; the other exercises UDP broadcast discovery.
		var manual := OS.get_cmdline_user_args().has("manual")
		if manual:
			scene.address.text = "127.0.0.1"
		else:
			scene.discover_games()
			var discovery_deadline := Time.get_ticks_msec() + 6000
			while not scene.status_label.text.begins_with("Found ") and Time.get_ticks_msec() < discovery_deadline:
				await create_timer(0.1).timeout
			if not scene.status_label.text.begins_with("Found "):
				fail("LAN broadcast discovery did not find the host")
				return
		scene.join_game()
		var deadline := Time.get_ticks_msec() + 10000
		while (scene.awaiting_connection or not scene.cars.has(scene.local_id) or scene.cars.size() < 3) and Time.get_ticks_msec() < deadline:
			await create_timer(0.1).timeout
		if scene.mode != "client" or not scene.cars.has(scene.local_id) or scene.cars.size() < 3:
			fail("client did not receive all three vehicles")
			return
		scene.touch_controls.forward = true
		await create_timer(1.0).timeout
		scene.touch_controls.right = true
		await create_timer(0.25).timeout
		scene.touch_controls.right = false
		var earliest_exit := Time.get_ticks_msec() + 5000
		deadline = Time.get_ticks_msec() + 8000
		var saw_damage := false
		var saw_motion := false
		while Time.get_ticks_msec() < deadline and (not saw_damage or not saw_motion or Time.get_ticks_msec() < earliest_exit):
			for car in scene.cars.values():
				if car.damage > 0.001: saw_damage = true
				if car.speed > 0.1: saw_motion = true
			await create_timer(0.1).timeout
		if not saw_motion or not saw_damage:
			fail("client did not receive moving and damaged vehicle states")
			return
		print("LAN client joined and received movement and damage; manual=", manual)
		if OS.get_cmdline_user_args().has("abort"):
			print("LAN client terminating without a disconnect handshake")
			OS.kill(OS.get_process_id())
			return
	scene.leave_game()
	scene.queue_free()
	await process_frame
	quit(0)
