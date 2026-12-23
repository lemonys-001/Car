extends PanelContainer

var speed_label: Label
var gear_label: Label
var rpm_bar: ProgressBar
var rpm_label: Label
var damage_label: Label
var status_label: Label

func _ready() -> void:
	name = "DrivingHUD"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	position = Vector2(18, 16)
	custom_minimum_size = Vector2(300, 0)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.043, 0.059, 0.055, 0.90)
	style.border_color = Color(0.30, 0.36, 0.27, 0.85)
	style.set_border_width_all(1)
	style.set_corner_radius_all(0)
	style.set_content_margin_all(12)
	add_theme_stylebox_override("panel", style)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 3)
	add_child(column)
	var top := HBoxContainer.new()
	column.add_child(top)
	speed_label = Label.new()
	speed_label.text = "000"
	speed_label.add_theme_font_size_override("font_size", 39)
	speed_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(speed_label)
	var speed_info := VBoxContainer.new()
	top.add_child(speed_info)
	var unit := Label.new()
	unit.text = "KM/H"
	unit.modulate = Color(0.80, 1.0, 0.22)
	unit.add_theme_font_size_override("font_size", 13)
	speed_info.add_child(unit)
	gear_label = Label.new()
	gear_label.text = "GEAR  1"
	gear_label.add_theme_font_size_override("font_size", 19)
	speed_info.add_child(gear_label)
	rpm_bar = ProgressBar.new()
	rpm_bar.min_value = 0
	rpm_bar.max_value = 7200
	rpm_bar.show_percentage = false
	rpm_bar.custom_minimum_size.y = 7
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.16, 0.19, 0.16)
	bg.set_corner_radius_all(3)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.80, 1.0, 0.22)
	fill.set_corner_radius_all(3)
	rpm_bar.add_theme_stylebox_override("background", bg)
	rpm_bar.add_theme_stylebox_override("fill", fill)
	column.add_child(rpm_bar)
	rpm_label = Label.new()
	rpm_label.add_theme_font_size_override("font_size", 12)
	rpm_label.modulate = Color(0.75, 0.78, 0.72)
	column.add_child(rpm_label)
	damage_label = Label.new()
	damage_label.add_theme_font_size_override("font_size", 13)
	column.add_child(damage_label)
	status_label = Label.new()
	status_label.add_theme_font_size_override("font_size", 12)
	status_label.modulate = Color(0.68, 0.71, 0.67)
	column.add_child(status_label)

func update_values(speed: float, rpm: float, gear: int, damage: float, lights: bool, players: int, mode: String) -> void:
	speed_label.text = "%03d" % int(speed * 3.6)
	gear_label.text = "GEAR  " + ("R" if gear < 0 else str(gear))
	rpm_bar.value = rpm
	rpm_label.text = "%04d RPM" % int(rpm)
	damage_label.text = "STRUCTURAL DAMAGE  %d%%" % int(damage * 100)
	damage_label.modulate = Color(1.0, 0.58, 0.37) if damage > 0.1 else Color(0.90, 0.93, 0.87)
	status_label.text = "%s   ·   LIGHTS %s   ·   %d PLAYER(S)" % [mode.to_upper(), "ON" if lights else "OFF", players]
