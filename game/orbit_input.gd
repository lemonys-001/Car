extends Control

signal rotated(relative: Vector2)
signal zoomed(factor: float)
var enabled := false
var fingers := {}
var mobile_controls: Control
var mouse_dragging := false
var previous_pinch := 0.0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func set_enabled(value: bool) -> void:
	enabled = value
	fingers.clear()
	mouse_dragging = false
	previous_pinch = 0.0
	queue_redraw()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		fingers.clear()
		mouse_dragging = false
		previous_pinch = 0.0

func camera_area() -> Rect2:
	return Rect2(size * Vector2(0.32, 0.24), size * Vector2(0.34, 0.50))

func reserved_for_driving(pos: Vector2) -> bool:
	if not is_instance_valid(mobile_controls) or not mobile_controls.active: return false
	for control in ["steer", "reverse", "brake", "throttle"]:
		if pos.distance_to(mobile_controls.control_center(control)) <= mobile_controls.control_radius(control): return true
	return false

func _input(event: InputEvent) -> void:
	if not enabled: return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT: mouse_dragging = event.pressed
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP: zoomed.emit(0.88)
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN: zoomed.emit(1.0 / 0.88)
	elif event is InputEventMouseMotion and mouse_dragging:
		rotated.emit(event.relative)
	elif event is InputEventScreenTouch:
		var p: Vector2 = get_global_transform_with_canvas().affine_inverse() * event.position
		if event.canceled or not event.pressed:
			fingers.erase(event.index)
			previous_pinch = 0.0
		elif camera_area().has_point(p) and not reserved_for_driving(p) and fingers.size() < 2:
			fingers[event.index] = p
			previous_pinch = 0.0
	elif event is InputEventScreenDrag and fingers.has(event.index):
		var p: Vector2 = get_global_transform_with_canvas().affine_inverse() * event.position
		var old: Vector2 = fingers[event.index]
		fingers[event.index] = p
		if fingers.size() == 1:
			rotated.emit(p - old)
		elif fingers.size() == 2:
			var positions := fingers.values()
			var distance: float = positions[0].distance_to(positions[1])
			if previous_pinch > 1.0 and distance > 1.0: zoomed.emit(clampf(previous_pinch / distance, 0.8, 1.25))
			previous_pinch = distance

func _draw() -> void:
	if enabled and OS.has_feature("mobile"):
		var area := camera_area()
		draw_rect(area, Color(0.2, 0.8, 1.0, 0.22), false, 2.0)
		draw_string(ThemeDB.fallback_font, area.position + Vector2(10, 22), "ORBIT · DRAG / PINCH", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.8, 0.95, 1.0, 0.65))
