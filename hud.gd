extends Control
# Round touch button or joystick, drawn in code.

var kind := "jump"
var label := ""
var accent := Color(1, 1, 1)
var active := false
var knob := Vector2.ZERO

func _init(k: String, text: String, radius: float, color := Color.WHITE) -> void:
	kind = k
	label = text
	accent = color
	custom_minimum_size = Vector2(radius, radius) * 2.0
	size = custom_minimum_size
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func hit(p: Vector2) -> bool:
	return visible and p.distance_to(global_position + size / 2) < size.x / 2 + 12

func _draw() -> void:
	var c := size / 2
	var r := size.x / 2
	if kind == "stick":
		draw_circle(c, r, Color(0, 0, 0, 0.22))
		draw_arc(c, r - 2, 0, TAU, 64, Color(1, 1, 1, 0.45), 3.0, true)
		draw_circle(c + knob * r * 0.6, r * 0.38, Color(1, 1, 1, 0.75))
		return
	draw_circle(c, r, Color(accent.r, accent.g, accent.b, 0.85) if active else Color(0.03, 0.07, 0.06, 0.55))
	draw_arc(c, r - 2, 0, TAU, 64, accent, 4.0, true)
	var ink := Color(0.05, 0.08, 0.07) if active else Color.WHITE
	var u := r * 0.28
	var m := c - Vector2(0, r * 0.14)
	match kind:
		"jump":
			draw_polyline(PackedVector2Array([m + Vector2(-u, 0), m + Vector2(0, -u), m + Vector2(u, 0)]), ink, 7.0, true)
			draw_line(m + Vector2(0, -u), m + Vector2(0, u), ink, 7.0, true)
		"crouch":
			for dy in [-u * 0.55, u * 0.35]:
				draw_polyline(PackedVector2Array([m + Vector2(-u, dy - u * 0.35), m + Vector2(0, dy + u * 0.35), m + Vector2(u, dy - u * 0.35)]), ink, 7.0, true)
		"tag":
			draw_arc(m, u, 0, TAU, 32, ink, 6.0, true)
			draw_circle(m, u * 0.3, ink)
	var font := ThemeDB.fallback_font
	var fs := int(r * 0.26)
	var w := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_string(font, c + Vector2(-w / 2, r * 0.66), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, ink)
