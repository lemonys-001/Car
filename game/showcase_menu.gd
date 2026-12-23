extends Control

const Showcase = preload("res://showcase.gd")
var game: Node
var pages := {}
var page_title: Label
var preview: Control
var current_page := "PLAY"
var nav_buttons := {}

func section_label(text: String, font_size := 14) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label

func create_page(name: String, title: String, description: String) -> VBoxContainer:
	var page := VBoxContainer.new()
	page.name = name.capitalize() + "Page"
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.add_theme_constant_override("separation", 12)
	page.visible = false
	var title_label := section_label(title, 38 if name == "PLAY" else 30)
	page.add_child(title_label)
	var desc := section_label(description, 15)
	desc.modulate = Color(0.68, 0.71, 0.67)
	page.add_child(desc)
	pages[name] = page
	return page

func show_page(name: String) -> void:
	if not pages.has(name): return
	current_page = name
	for key in pages: pages[key].visible = key == name
	for key in nav_buttons: nav_buttons[key].modulate = Color.WHITE if key == name else Color(0.67, 0.71, 0.67)
	if is_instance_valid(page_title): page_title.text = "FLEXDRIVE  /  " + name

func select_vehicle(index: int) -> void:
	game.selected_vehicle = clampi(index, 0, 2)
	if is_instance_valid(preview): preview.set_vehicle(game.selected_vehicle)

func build(owner_game: Node) -> void:
	game = owner_game
	name = "MainMenu"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.043, 0.059, 0.055)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(backdrop)
	# Render the real vehicle behind the interface, not in a bordered tile.
	preview = Showcase.new()
	preview.name = "VehicleShowcase"
	preview.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(preview)
	var frame := MarginContainer.new()
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame.add_theme_constant_override("margin_left", 20)
	frame.add_theme_constant_override("margin_top", 16)
	frame.add_theme_constant_override("margin_right", 20)
	frame.add_theme_constant_override("margin_bottom", 16)
	add_child(frame)
	# A compact horizontal masthead leaves the vehicle as the visual focal point.
	var layout := VBoxContainer.new()
	layout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layout.add_theme_constant_override("separation", 18)
	frame.add_child(layout)
	var header := HBoxContainer.new()
	header.name = "Navigation"
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_theme_constant_override("separation", 6)
	layout.add_child(header)
	var brand := section_label("FLEXDRIVE", 24)
	brand.add_theme_color_override("font_color", Color(0.80, 1.0, 0.22))
	brand.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(brand)
	for nav_name in ["PLAY", "GARAGE", "MULTIPLAYER", "SETTINGS"]:
		var b: Button = game.button(header, nav_name, Callable(self, "show_page").bind(nav_name))
		b.name = nav_name.capitalize() + "Navigation"
		b.custom_minimum_size = Vector2(72, 42)
		b.add_theme_font_size_override("font_size", 12)
		nav_buttons[nav_name] = b
	var quit_button: Button = game.button(header, "EXIT", func(): get_tree().quit())
	quit_button.custom_minimum_size = Vector2(52, 42)
	quit_button.add_theme_font_size_override("font_size", 12)
	var stage := VBoxContainer.new()
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stage.add_theme_constant_override("separation", 10)
	layout.add_child(stage)
	page_title = section_label("FLEXDRIVE  /  PLAY", 13)
	page_title.modulate = Color(0.80, 1.0, 0.22)
	stage.add_child(page_title)
	var content := HBoxContainer.new()
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 14)
	stage.add_child(content)
	var page_panel := PanelContainer.new()
	page_panel.custom_minimum_size.x = 330
	page_panel.add_theme_stylebox_override("panel", game.panel_style(Color(0.043, 0.059, 0.055, 0.94), Color(0.19, 0.23, 0.20)))
	content.add_child(page_panel)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page_panel.add_child(scroll)
	var page_stack := VBoxContainer.new()
	page_stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page_stack.custom_minimum_size.x = 300
	scroll.add_child(page_stack)
	var play := create_page("PLAY", "DRIVE.\nDEFORM.\nREPEAT.", "Choose a map and take the current vehicle onto the test course.")
	page_stack.add_child(play)
	game.map_select = OptionButton.new()
	game.map_select.add_item("TEST ARENA")
	game.map_select.add_item("OFF ROAD")
	game.map_select.select(game.selected_map)
	game.map_select.item_selected.connect(game.select_map)
	play.add_child(game.map_select)
	var start_button: Button = game.button(play, "START SOLO DRIVE  →", game.start_solo)
	var primary: StyleBoxFlat = game.panel_style(Color(0.80, 1.0, 0.22), Color(0.80, 1.0, 0.22))
	var primary_hover: StyleBoxFlat = game.panel_style(Color(0.88, 1.0, 0.45), Color(0.88, 1.0, 0.45))
	start_button.add_theme_stylebox_override("normal", primary)
	start_button.add_theme_stylebox_override("hover", primary_hover)
	start_button.add_theme_color_override("font_color", Color(0.06, 0.08, 0.03))
	start_button.add_theme_color_override("font_hover_color", Color(0.06, 0.08, 0.03))
	var hint := section_label("W / S DRIVE   ·   A / D STEER\nSPACE BRAKE   ·   C CAMERA", 13)
	hint.modulate = Color(0.68, 0.71, 0.67)
	play.add_child(hint)
	var garage := create_page("GARAGE", "VEHICLES", "Choose a vehicle. Drag the live preview to rotate it.")
	page_stack.add_child(garage)
	for entry in [
		["STREET SEDAN", "916 kg  /  AWD  /  standard", 0],
		["SPORT COUPE", "716 kg  /  AWD  /  sport", 1],
		["PICKUP", "1276 kg  /  AWD  /  heavy", 2],
	]:
		var card: Button = game.button(garage, entry[0] + "\n" + entry[1], Callable(self, "select_vehicle").bind(entry[2]))
		card.name = "VehicleCard%d" % entry[2]
		card.alignment = HORIZONTAL_ALIGNMENT_LEFT
		card.custom_minimum_size.y = 66
	garage.add_child(section_label("Masses represent the simulated node masses; power is not yet calibrated in horsepower.", 12))
	game.button(garage, "DRIVE THIS VEHICLE  →", game.start_solo)
	var multi := create_page("MULTIPLAYER", "LOCAL MULTIPLAYER", "Host or join a session on your local network.")
	page_stack.add_child(multi)
	var limit_row := HBoxContainer.new()
	limit_row.add_child(section_label("MAX PLAYERS", 13))
	var limit := SpinBox.new()
	limit.min_value = 2
	limit.max_value = game.MAX_PLAYERS
	limit.value = game.player_limit
	limit.value_changed.connect(func(value: float): game.player_limit = int(value))
	limit_row.add_child(limit)
	multi.add_child(limit_row)
	game.button(multi, "HOST LAN", game.host_game)
	game.address = LineEdit.new()
	game.address.placeholder_text = "Host IP address"
	game.address.text = "127.0.0.1"
	game.address.custom_minimum_size.y = 44
	multi.add_child(game.address)
	game.port_input = SpinBox.new()
	game.port_input.min_value = 1024
	game.port_input.max_value = 65535
	game.port_input.value = game.game_port
	game.port_input.value_changed.connect(func(value: float): game.game_port = int(value))
	multi.add_child(game.port_input)
	game.button(multi, "JOIN LAN", game.join_game)
	game.button(multi, "DISCOVER LAN", game.discover_games)
	var settings := create_page("SETTINGS", "SETTINGS", "Adjust performance, input and audio.")
	page_stack.add_child(settings)
	var quality := OptionButton.new()
	for label in ["QUALITY: LOW", "QUALITY: MEDIUM", "QUALITY: HIGH", "QUALITY: ULTRA"]: quality.add_item(label)
	quality.select(game.physics_quality)
	quality.item_selected.connect(game.set_quality)
	settings.add_child(quality)
	var lighting := OptionButton.new()
	lighting.name = "LightingPreset"
	lighting.add_item("LIGHTING: CLEAR DAY")
	lighting.add_item("LIGHTING: OVERCAST")
	lighting.select(game.lighting_preset)
	lighting.item_selected.connect(game.apply_lighting)
	settings.add_child(lighting)
	var abs_toggle := CheckButton.new()
	abs_toggle.name = "ABSSetting"
	abs_toggle.text = "ABS (HOST SETTING IN LAN)"
	abs_toggle.button_pressed = game.abs_enabled
	abs_toggle.toggled.connect(game.set_abs_enabled)
	settings.add_child(abs_toggle)
	game.mobile_slider(settings, "STEERING SENSITIVITY", 0.3, 2.0, game.steering_sensitivity, game.set_steering_sensitivity)
	game.mobile_slider(settings, "ORBIT CAMERA SENSITIVITY", 0.25, 3.0, game.camera_sensitivity, func(v: float): game.camera_sensitivity = v; game.save_settings())
	if OS.has_feature("mobile"):
		game.mobile_slider(settings, "JOYSTICK DEADZONE", 0.0, 0.45, game.mobile_deadzone, func(v: float): game.mobile_deadzone = v; game.update_mobile_settings())
		game.mobile_slider(settings, "JOYSTICK TRAVEL", 0.5, 1.5, game.mobile_displacement, func(v: float): game.mobile_displacement = v; game.update_mobile_settings())
		game.mobile_slider(settings, "MOBILE CONTROL SIZE", 0.7, 1.3, game.mobile_scale, func(v: float): game.mobile_scale = v; game.update_mobile_settings())
		game.mobile_slider(settings, "MOBILE CONTROL OPACITY", 0.25, 1.0, game.mobile_opacity, func(v: float): game.mobile_opacity = v; game.update_mobile_settings())
	game.mobile_slider(settings, "AUDIO VOLUME", 0.0, 1.0, game.audio_volume, game.set_audio_volume)
	var fps := OptionButton.new()
	for label in ["FRAME LIMIT: 30 FPS", "FRAME LIMIT: 60 FPS", "FRAME LIMIT: UNLIMITED"]: fps.add_item(label)
	fps.select(0 if game.frame_limit == 30 else (1 if game.frame_limit == 60 else 2))
	fps.item_selected.connect(game.set_frame_limit)
	settings.add_child(fps)
	# Empty transparent region leaves the backdrop visible and draggable.
	var preview_space := Control.new()
	preview_space.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview_space.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_child(preview_space)
	game.status_label = section_label("READY", 12)
	game.status_label.name = "SessionStatus"
	game.status_label.modulate = Color(0.68, 0.71, 0.67)
	stage.add_child(game.status_label)
	show_page("PLAY")
