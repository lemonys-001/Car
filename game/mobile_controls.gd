extends Control

# A touch index owns exactly one control until release/cancel. The overlay
# never infers finger identity from mouse/button signals.
signal layout_changed(layout: Dictionary)

const DEFAULT_LAYOUT := {
	"steer": Vector2(0.16, 0.76),
	"reverse": Vector2(0.69, 0.82),
	"brake": Vector2(0.80, 0.78),
	"throttle": Vector2(0.91, 0.74),
}
const CONTROL_ORDER := ["steer", "reverse", "brake", "throttle"]
var layout := DEFAULT_LAYOUT.duplicate()
var owners: Dictionary = {} # touch index -> control name
var active := false
var editing := false
var deadzone := 0.08
var displacement := 1.0
var control_scale := 1.0
var opacity := 0.78
var steer_value := 0.0
var steer_target := 0.0
var knob_offset := Vector2.ZERO

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process_input(true)

func configure(new_deadzone: float, new_displacement: float, new_scale: float, new_opacity: float, new_layout: Dictionary) -> void:
	deadzone = clampf(new_deadzone, 0.0, 0.45)
	displacement = clampf(new_displacement, 0.5, 1.5)
	control_scale = clampf(new_scale, 0.7, 1.3)
	opacity = clampf(new_opacity, 0.25, 1.0)
	for key in CONTROL_ORDER:
		var point = new_layout.get(key, DEFAULT_LAYOUT[key])
		layout[key] = Vector2(clampf(point.x, 0.08, 0.92), clampf(point.y, 0.30, 0.92)) if point is Vector2 and point.is_finite() else DEFAULT_LAYOUT[key]
	queue_redraw()

func set_active(value: bool) -> void:
	if not value:
		cancel_all()
		editing = false
	active = value
	visible = value
	queue_redraw()

func set_editing(value: bool) -> void:
	cancel_all()
	editing = value
	queue_redraw()

func cancel_all() -> void:
	owners.clear()
	steer_target = 0.0
	steer_value = 0.0
	knob_offset = Vector2.ZERO
	queue_redraw()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		cancel_all()

func control_radius(name: String) -> float:
	var unit := minf(size.x / 16.0, size.y / 9.0)
	return unit * control_scale * (1.20 if name == "steer" else (0.77 if name == "throttle" else 0.62))

func control_center(name: String) -> Vector2:
	var radius := control_radius(name)
	var p: Vector2 = layout[name] * size
	# Keep all touch targets away from display edges and system gesture areas.
	return Vector2(clampf(p.x, radius + 16.0, size.x - radius - 16.0), clampf(p.y, radius + 16.0, size.y - radius - 16.0))

func has_owner(name: String) -> bool:
	return owners.values().has(name)

func values() -> Vector3:
	if not active or editing: return Vector3.ZERO
	return Vector3(steer_value, float(has_owner("throttle")) - float(has_owner("reverse")), float(has_owner("brake")))

func _input(event: InputEvent) -> void:
	if not active: return
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		var position_local: Vector2 = get_global_transform_with_canvas().affine_inverse() * touch.position
		if touch.canceled or not touch.pressed:
			if owners.has(touch.index):
				var owned: String = owners[touch.index]
				owners.erase(touch.index)
				if owned == "steer": steer_target = 0.0
				if editing: layout_changed.emit(layout.duplicate())
				queue_redraw()
			return
		if owners.has(touch.index): return
		for name in CONTROL_ORDER:
			if position_local.distance_to(control_center(name)) <= control_radius(name):
				if name == "steer" and has_owner(name): return
				owners[touch.index] = name
				if name == "steer" and not editing: update_steering(position_local)
				queue_redraw()
				return
	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		if not owners.has(drag.index): return
		var position_local: Vector2 = get_global_transform_with_canvas().affine_inverse() * drag.position
		var owned: String = owners[drag.index]
		if editing:
			layout[owned] = Vector2(clampf(position_local.x / size.x, 0.08, 0.92), clampf(position_local.y / size.y, 0.30, 0.92))
		elif owned == "steer":
			update_steering(position_local)
		queue_redraw()

func update_steering(position_local: Vector2) -> void:
	var radius := control_radius("steer") * displacement
	var raw := clampf((position_local.x - control_center("steer").x) / radius, -1.0, 1.0)
	var magnitude := maxf(0.0, (absf(raw) - deadzone) / (1.0 - deadzone))
	steer_target = signf(raw) * magnitude
	# Preserve the full analog value immediately while a finger is down.
	steer_value = steer_target
	knob_offset = Vector2(clampf(position_local.x - control_center("steer").x, -radius, radius), 0.0)

func _process(delta: float) -> void:
	if not active: return
	if not has_owner("steer"):
		steer_value = move_toward(steer_value, 0.0, delta * 4.5)
		knob_offset = knob_offset.move_toward(Vector2.ZERO, delta * control_radius("steer") * 4.5)
		queue_redraw()

func _draw() -> void:
	if not active: return
	var center := control_center("steer")
	var radius := control_radius("steer")
	var cyan := Color(0.35, 0.88, 1.0, opacity)
	draw_circle(center, radius, Color(0.025, 0.055, 0.08, opacity * 0.82))
	draw_arc(center, radius, 0, TAU, 64, Color(0.55, 0.86, 0.95, opacity * 0.7), 2.5, true)
	draw_arc(center, radius * 0.72, PI * 0.20, PI * 0.80, 32, Color(0.35, 0.8, 0.9, opacity * 0.38), 2.0, true)
	draw_circle(center + knob_offset, radius * 0.42, Color(0.14, 0.27, 0.31, opacity))
	draw_arc(center + knob_offset, radius * 0.42, 0, TAU, 40, cyan, 2.0, true)
	for name in ["reverse", "brake", "throttle"]:
		var p := control_center(name)
		var r := control_radius(name)
		var held := has_owner(name)
		var box := StyleBoxFlat.new()
		box.bg_color = Color(0.10, 0.30, 0.35, opacity * 0.95) if held else Color(0.025, 0.055, 0.08, opacity * 0.9)
		box.set_corner_radius_all(int(r * 0.52))
		box.set_border_width_all(2)
		box.border_color = cyan if held else Color(0.6, 0.84, 0.9, opacity * 0.72)
		draw_style_box(box, Rect2(p - Vector2(r * 0.78, r), Vector2(r * 1.56, r * 2)))
		var label := "R" if name == "reverse" else ("BRAKE" if name == "brake" else "GO")
		draw_string(ThemeDB.fallback_font, p + Vector2(-r, 6), label, HORIZONTAL_ALIGNMENT_CENTER, r * 2, maxi(14, int(r * 0.34)), Color(0.94, 0.98, 1.0, opacity))
	if editing:
		draw_string(ThemeDB.fallback_font, Vector2(24, size.y * 0.34), "DRAG CONTROLS TO REPOSITION · TAP LAYOUT TO FINISH", HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color.WHITE)
