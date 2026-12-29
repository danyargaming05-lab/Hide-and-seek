extends RefCounted
# Adult (30) man and woman. Body data: MakeHuman, CC0 (see CREDITS.md).

const SHADER := """
shader_type spatial;
render_mode cull_disabled;
uniform vec3 tint : source_color;
uniform float rough = 0.7;
uniform float weave = 0.0;
uniform float swing = 0.0;
uniform vec2 hip; uniform vec2 knee; uniform vec2 shoulder;
varying vec3 local;
vec3 turn(vec3 p, vec2 pivot, float a) {
	vec2 q = p.yz - pivot;
	q = vec2(q.x * cos(a) - q.y * sin(a), q.x * sin(a) + q.y * cos(a));
	return vec3(p.x, q + pivot);
}
void vertex() {
	local = VERTEX;
	float s = CUSTOM0.w;
	if (CUSTOM0.y > 0.001) {
		float bend = -max(0.0, -swing * s) * 1.3 * CUSTOM0.z;
		VERTEX = turn(VERTEX, knee, bend);
		VERTEX = turn(VERTEX, hip, swing * s * CUSTOM0.y);
		NORMAL = turn(NORMAL, vec2(0.0), swing * s * CUSTOM0.y);
	}
	if (CUSTOM0.x > 0.001) {
		VERTEX = turn(VERTEX, shoulder, -swing * s * 0.8 * CUSTOM0.x);
		NORMAL = turn(NORMAL, vec2(0.0), -swing * s * 0.8 * CUSTOM0.x);
	}
}
float grain(vec3 p) { return fract(sin(dot(floor(p * 260.0), vec3(12.9898, 78.233, 37.719))) * 43758.5453); }
void fragment() {
	ALBEDO = tint * COLOR.rgb * (1.0 - weave * grain(local));
	ROUGHNESS = rough;
	SPECULAR = 0.35;
}
"""

static var cache := {}
static var shader: Shader

static func _load(female: bool) -> Dictionary:
	var id := "female" if female else "male"
	if cache.has(id):
		return cache[id]
	var f := FileAccess.open("res://" + id + ".bin", FileAccess.READ)
	var pivots: Array = []
	for i in 3:
		var py := f.get_float()
		var pz := f.get_float()
		pivots.append(Vector2(py, pz))
	var mesh := ArrayMesh.new()
	var names: Array = []
	for s in f.get_32():
		var title := f.get_buffer(f.get_32()).get_string_from_ascii()
		var count := f.get_32()
		var indices := f.get_32()
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		var pos := PackedVector3Array()
		var nor := PackedVector3Array()
		var col := PackedColorArray()
		for i in count:
			var x := f.get_float()
			var y := f.get_float()
			pos.append(Vector3(x, y, f.get_float()))
		for i in count:
			var x := f.get_float()
			var y := f.get_float()
			nor.append(Vector3(x, y, f.get_float()))
		for i in count:
			var r := f.get_float()
			var g := f.get_float()
			col.append(Color(r, g, f.get_float()))
		var custom := f.get_buffer(count * 16).to_float32_array()
		arr[Mesh.ARRAY_VERTEX] = pos
		arr[Mesh.ARRAY_NORMAL] = nor
		arr[Mesh.ARRAY_COLOR] = col
		arr[Mesh.ARRAY_CUSTOM0] = custom
		arr[Mesh.ARRAY_INDEX] = f.get_buffer(indices * 4).to_int32_array()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
		names.append(title)
	cache[id] = {"mesh": mesh, "names": names, "pivots": pivots}
	return cache[id]

# The character faces -Z.
static func build(female: bool) -> Node3D:
	var data := _load(female)
	if shader == null:
		shader = Shader.new()
		shader.code = SHADER
	# colour, roughness, fabric grain
	var looks := {
		"skin": [Color(0.78, 0.57, 0.45), 0.55, 0.06],
		"shirt": [Color(0.62, 0.12, 0.18) if female else Color(0.12, 0.27, 0.5), 0.9, 0.22],
		"trousers": [Color(0.13, 0.15, 0.2) if female else Color(0.27, 0.23, 0.17), 0.9, 0.25],
		"shoes": [Color(0.035, 0.035, 0.04), 0.3, 0.05],
		"hair": [Color(0.16, 0.08, 0.045), 0.45, 0.55],
		"eyewhite": [Color(0.86, 0.84, 0.82), 0.15, 0.0],
		"iris": [Color(0.23, 0.33, 0.1), 0.1, 0.2],
		"pupil": [Color(0.015, 0.015, 0.015), 0.05, 0.0]}
	var root := Node3D.new()
	var body := MeshInstance3D.new()
	body.name = "Body"
	body.mesh = data.mesh
	var mats: Array = []
	for i in data.names.size():
		var m := ShaderMaterial.new()
		m.shader = shader
		var look: Array = looks[data.names[i]]
		m.set_shader_parameter("tint", look[0])
		m.set_shader_parameter("rough", look[1])
		m.set_shader_parameter("weave", look[2])
		m.set_shader_parameter("hip", data.pivots[0])
		m.set_shader_parameter("knee", data.pivots[1])
		m.set_shader_parameter("shoulder", data.pivots[2])
		body.set_surface_override_material(i, m)
		mats.append(m)
	root.add_child(body)
	root.set_meta("mats", mats)
	var mark := MeshInstance3D.new()
	mark.name = "Mark"
	var ball := SphereMesh.new()
	ball.radius = 0.07
	ball.height = 0.14
	mark.mesh = ball
	var red := StandardMaterial3D.new()
	red.albedo_color = Color(1, 0.1, 0.05)
	red.emission_enabled = true
	red.emission = Color(1, 0.1, 0.05)
	red.emission_energy_multiplier = 4.0
	mark.material_override = red
	mark.position.y = 2.05
	mark.visible = false
	root.add_child(mark)
	return root

static func animate(root: Node3D, moving: float, time: float) -> void:
	var swing := sin(time * 8.0) * 0.55 * moving
	for m in root.get_meta("mats"):
		m.set_shader_parameter("swing", swing)
