extends Node3D
# Procedural forest. Fixed seed, so every phone builds the same map.

const HALF := 30.0
var rng := RandomNumberGenerator.new()
var hills := FastNoiseLite.new()
var obstacles: Array = [] # Vector4(x, z, radius, top)
var walls: Array = [] # [Rect2, bottom, top]
var spots: Array = [] # good hiding places
var bushes: Array = []
var nav := AStarGrid2D.new()

const WATER := -0.7
const HOUSES := [Vector2(-17, -5), Vector2(-3, 19), Vector2(-20, 15)]
const CAVE := Vector2(-15, -21)
const BRIDGE_Z := 0.0

func river_x(z: float) -> float:
	return 19.0 + sin(z * 0.09) * 4.0

func height(x: float, z: float) -> float:
	var h := hills.get_noise_2d(x, z) * 4.0
	var p := Vector2(x, z)
	for site in [HOUSES[0], HOUSES[1], HOUSES[2], CAVE, Vector2.ZERO]:
		h = lerpf(0.0, h, smoothstep(7.0, 13.0, p.distance_to(site)))
	var d := absf(x - river_x(z))
	h = lerpf(0.0, h, smoothstep(6.0, 14.0, d))
	return h - 2.0 * (1.0 - smoothstep(2.5, 6.0, d))

func build() -> void:
	rng.seed = 20261228
	hills.seed = 7
	hills.frequency = 0.025
	_sky()
	_terrain()
	var bark := pbr(Color(0.13, 0.08, 0.05), Color(0.36, 0.25, 0.16), 0.06, 0.9, 8.0, Vector3(1, 6, 1))
	var rock := pbr(Color(0.18, 0.19, 0.19), Color(0.46, 0.45, 0.42), 0.03, 0.75, 6.0)
	_trees(bark)
	_rocks(rock)
	_logs(bark)
	_grass()
	_river()
	_bridge()
	var wood := world_pbr(Color(0.25, 0.14, 0.07), Color(0.55, 0.36, 0.2), 0.02, 0.7, 4.0, Vector3(0.3, 1.6, 0.3))
	var roof := world_pbr(Color(0.25, 0.07, 0.05), Color(0.5, 0.18, 0.1), 0.08, 0.8, 8.0, Vector3(0.5, 0.5, 0.5))
	for i in HOUSES.size():
		_house(HOUSES[i], wood, roof, i != 1)
		var h: Vector2 = HOUSES[i]
		spots.append(h + Vector2(-3.3, 1.25))
		spots.append(h + (Vector2(2.0, -4.3) if i != 1 else Vector2(3.0, -2.0)))
	_cave(world_pbr(Color(0.2, 0.2, 0.2), Color(0.5, 0.48, 0.44), 0.03, 0.85, 8.0, Vector3(0.35, 0.35, 0.35)))
	_play_area(wood)
	_build_nav()

func _sky() -> void:
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.16, 0.38, 0.78)
	sm.sky_horizon_color = Color(0.62, 0.76, 0.92)
	sm.ground_horizon_color = Color(0.45, 0.50, 0.42)
	sm.ground_bottom_color = Color(0.12, 0.14, 0.08)
	var sky := Sky.new()
	sky.sky_material = sm
	var e := Environment.new()
	e.background_mode = Environment.BG_SKY
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.ambient_light_energy = 0.9
	e.tonemap_mode = Environment.TONE_MAPPER_ACES
	e.fog_enabled = true
	e.fog_light_color = Color(0.66, 0.76, 0.86)
	e.fog_density = 0.006
	e.fog_sky_affect = 0.3
	e.glow_enabled = true
	e.glow_intensity = 0.9
	e.glow_bloom = 0.05
	e.glow_hdr_threshold = 1.3
	var we := WorldEnvironment.new()
	we.environment = e
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-72, 35, 0)
	sun.light_color = Color(1.0, 0.96, 0.88)
	sun.light_energy = 1.3
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 45.0
	add_child(sun)

# Albedo, normal and roughness maps generated from noise.
func pbr(dark: Color, light: Color, freq: float, rough: float, bump: float, uv := Vector3.ONE) -> StandardMaterial3D:
	var n := FastNoiseLite.new()
	n.seed = rng.randi()
	n.frequency = freq
	n.fractal_octaves = 4
	var src := n.get_seamless_image(256, 256)
	var albedo := Image.create(256, 256, false, Image.FORMAT_RGB8)
	var roughness := Image.create(256, 256, false, Image.FORMAT_RGB8)
	for y in 256:
		for x in 256:
			var v := src.get_pixel(x, y).r
			albedo.set_pixel(x, y, dark.lerp(light, v))
			var r := clampf(rough + (0.5 - v) * 0.3, 0.0, 1.0)
			roughness.set_pixel(x, y, Color(r, r, r))
	var normal: Image = src.duplicate()
	normal.convert(Image.FORMAT_RGBA8)
	normal.bump_map_to_normal_map(bump)
	for img in [albedo, roughness, normal]:
		img.generate_mipmaps()
	var m := StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(albedo)
	m.roughness_texture = ImageTexture.create_from_image(roughness)
	m.normal_enabled = true
	m.normal_texture = ImageTexture.create_from_image(normal)
	m.uv1_scale = uv
	return m

func _finish(st: SurfaceTool) -> ArrayMesh:
	st.generate_normals()
	st.generate_tangents()
	return st.commit()

func _terrain() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 90
	var step := (HALF * 2.0 + 20.0) / n
	for j in n + 1:
		for i in n + 1:
			var x: float = -HALF - 10.0 + i * step
			var z: float = -HALF - 10.0 + j * step
			st.set_uv(Vector2(x, z) * 0.18)
			st.add_vertex(Vector3(x, height(x, z), z))
	for j in n:
		for i in n:
			var a: int = j * (n + 1) + i
			var c: int = a + n + 1
			for k in [a, a + 1, c, a + 1, c + 1, c]:
				st.add_index(k)
	var mi := MeshInstance3D.new()
	mi.mesh = _finish(st)
	mi.material_override = pbr(Color(0.07, 0.06, 0.03), Color(0.22, 0.24, 0.10), 0.04, 0.95, 5.0)
	add_child(mi)

# Tapered, slightly crooked tube used for trunks, branches and logs.
func _tube(st: SurfaceTool, from: Vector3, to: Vector3, r0: float, r1: float, base: int) -> int:
	var sides := 9
	var rings := 6
	var dir := (to - from).normalized()
	var side := dir.cross(Vector3.RIGHT if absf(dir.x) < 0.9 else Vector3.FORWARD).normalized()
	var other := side.cross(dir).normalized()
	for j in rings + 1:
		var t := float(j) / rings
		var centre := from.lerp(to, t) + side * sin(t * 5.0) * r0 * 0.25
		var r := lerpf(r0, r1, t) * (1.0 + 0.6 * pow(1.0 - t, 8.0))
		for k in sides + 1:
			var a: float = TAU * k / sides
			var bumpy := 1.0 + 0.09 * sin(a * 5.0 + j)
			if k == sides:
				bumpy = 1.0 + 0.09 * sin(float(j))
			st.set_uv(Vector2(float(k) / sides, t))
			st.add_vertex(centre + (side * cos(a) + other * sin(a)) * r * bumpy)
	for j in rings:
		for k in sides:
			var a0: int = base + j * (sides + 1) + k
			var c: int = a0 + sides + 1
			for idx in [a0, a0 + 1, c, a0 + 1, c + 1, c]:
				st.add_index(idx)
	return base + (rings + 1) * (sides + 1)

func _leaf_material() -> StandardMaterial3D:
	var img := Image.create(128, 128, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.1, 0.18, 0.06, 0.0))
	for i in 90:
		var c := Vector2(rng.randf_range(16, 112), rng.randf_range(16, 112))
		var angle := rng.randf() * TAU
		var col := Color(0.07, 0.16, 0.05).lerp(Color(0.25, 0.38, 0.12), rng.randf())
		for y in range(-12, 13):
			for x in range(-12, 13):
				var p := Vector2(x, y).rotated(angle)
				if p.x * p.x / 110.0 + p.y * p.y / 18.0 <= 1.0:
					img.set_pixel(int(c.x) + x, int(c.y) + y, col * (0.8 if absf(p.y) < 0.7 else 1.0))
	img.generate_mipmaps()
	var m := StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(img)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	m.alpha_scissor_threshold = 0.4
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 0.8
	m.backlight_enabled = true
	m.backlight = Color(0.12, 0.18, 0.05)
	return m

func _card(st: SurfaceTool, p: Vector3, size: float) -> void:
	var b := Basis.from_euler(Vector3(rng.randf_range(-0.9, 0.9), rng.randf() * TAU, rng.randf_range(-0.5, 0.5)))
	var q := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 0), Vector2(1, 1), Vector2(0, 1)]
	for uv in q:
		st.set_uv(uv)
		st.set_normal(Vector3.UP)
		st.add_vertex(p + b * Vector3((uv.x - 0.5) * size, (0.5 - uv.y) * size, 0))

func _tree_mesh(bark: Material, leaves: Material) -> ArrayMesh:
	var h := rng.randf_range(9.0, 14.0)
	var wood := SurfaceTool.new()
	wood.begin(Mesh.PRIMITIVE_TRIANGLES)
	var crown := SurfaceTool.new()
	crown.begin(Mesh.PRIMITIVE_TRIANGLES)
	var base := _tube(wood, Vector3.ZERO, Vector3(0, h, 0), 0.42, 0.08, 0)
	for i in 9:
		var y := h * rng.randf_range(0.42, 0.95)
		var a := rng.randf() * TAU
		var reach := rng.randf_range(1.6, 3.4) * (1.15 - y / h * 0.6)
		var start := Vector3(0, y, 0)
		var tip := start + Vector3(cos(a) * reach, rng.randf_range(0.3, 1.4), sin(a) * reach)
		base = _tube(wood, start, tip, 0.12, 0.025, base)
		for c in 8:
			var spread := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.5, 0.8), rng.randf_range(-1, 1))
			_card(crown, start.lerp(tip, rng.randf_range(0.55, 1.05)) + spread * 0.7, rng.randf_range(1.0, 1.6))
	for c in 20:
		_card(crown, Vector3(rng.randf_range(-1, 1), h + rng.randf_range(-0.8, 0.8), rng.randf_range(-1, 1)), 1.4)
	var mesh := _finish(wood)
	mesh.surface_set_material(0, bark)
	crown.commit(mesh)
	mesh.surface_set_material(1, leaves)
	return mesh

func _reserved(p: Vector2, margin: float) -> bool:
	for site in [HOUSES[0], HOUSES[1], HOUSES[2], CAVE]:
		if p.distance_to(site) < 7.0 + margin:
			return true
	if absf(p.y - BRIDGE_Z) < 2.0 + margin and absf(p.x - river_x(BRIDGE_Z)) < 10.0:
		return true
	return absf(p.x - river_x(p.y)) < 5.0 + margin

func _spot(clear: float) -> Vector3:
	var p := Vector2.ZERO
	while p.length() < clear or _reserved(p, 1.0):
		p = Vector2(rng.randf_range(-HALF, HALF), rng.randf_range(-HALF, HALF))
	return Vector3(p.x, height(p.x, p.y), p.y)

func _multi(mesh: Mesh, transforms: Array, far := 0.0) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = transforms.size()
	for i in transforms.size():
		mm.set_instance_transform(i, transforms[i])
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	if far > 0.0:
		node.visibility_range_end = far
	add_child(node)
	return node

func _trees(bark: Material) -> void:
	var leaves := _leaf_material()
	for v in 4:
		var list: Array = []
		for i in 20:
			var p := _spot(9.0)
			var s := rng.randf_range(0.75, 1.25)
			list.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s, s)), p - Vector3(0, 0.15, 0)))
			obstacles.append(Vector4(p.x, p.z, 0.5 * s, p.y + 20.0))
		_multi(_tree_mesh(bark, leaves), list)

func _rocks(mat: Material) -> void:
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = 28
	sphere.rings = 18
	var arr := sphere.get_mesh_arrays()
	var n := FastNoiseLite.new()
	n.frequency = 0.9
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
	for i in verts.size():
		st.set_uv(uvs[i] * 3.0)
		st.add_vertex(verts[i] * (1.0 + n.get_noise_3dv(verts[i]) * 0.45))
	for i in arr[Mesh.ARRAY_INDEX]:
		st.add_index(i)
	var mesh := _finish(st)
	mesh.surface_set_material(0, mat)
	var list: Array = []
	for i in 18:
		var p := _spot(7.0)
		var s := rng.randf_range(0.6, 2.0)
		list.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * 0.8, s)), p))
		obstacles.append(Vector4(p.x, p.z, s * 0.9, p.y + s * 0.8))
	_multi(mesh, list)

func _logs(bark: Material) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_tube(st, Vector3(-3, 0, 0), Vector3(3, 0, 0), 0.5, 0.4, 0)
	var mesh := _finish(st)
	mesh.surface_set_material(0, bark)
	var list: Array = []
	for i in 8:
		var p := _spot(8.0)
		var yaw := rng.randf() * TAU
		list.append(Transform3D(Basis(Vector3.UP, yaw), p + Vector3(0, 0.35, 0)))
		for k in range(-2, 3):
			var q := p + Basis(Vector3.UP, yaw) * Vector3(k * 1.3, 0, 0)
			obstacles.append(Vector4(q.x, q.z, 0.55, p.y + 0.8))
	_multi(mesh, list)

func _grass() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for b in 14:
		var root := Vector3(rng.randf_range(-0.4, 0.4), 0, rng.randf_range(-0.4, 0.4))
		var yaw := Basis(Vector3.UP, rng.randf() * TAU)
		var h := rng.randf_range(0.55, 1.15)
		var lean := rng.randf_range(0.15, 0.55)
		var pts: Array = []
		for s in 5:
			var t := float(s) / 4.0
			var w := 0.028 * (1.0 - t * 0.95)
			var mid := Vector3(0, h * t, lean * t * t)
			pts.append([root + yaw * (mid + Vector3(-w, 0, 0)), root + yaw * (mid + Vector3(w, 0, 0)), t])
		for s in 4:
			var a: Array = pts[s]
			var c: Array = pts[s + 1]
			for v in [[a[0], a[2]], [c[0], c[2]], [a[1], a[2]], [a[1], a[2]], [c[0], c[2]], [c[1], c[2]]]:
				st.set_uv(Vector2(0, v[1]))
				st.set_normal(Vector3.UP)
				st.add_vertex(v[0])
	var mesh := st.commit()
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode cull_disabled;
void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float sway = sin(TIME * 1.7 + w.x * 0.35 + w.z * 0.5) * 0.16 + sin(TIME * 3.9 + w.x * 1.3) * 0.04;
	VERTEX.x += sway * UV.y * UV.y;
}
void fragment() {
	ALBEDO = mix(vec3(0.015, 0.035, 0.008), vec3(0.22, 0.34, 0.07), UV.y);
	ROUGHNESS = 0.85;
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	BACKLIGHT = vec3(0.10, 0.14, 0.03);
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mesh.surface_set_material(0, mat)
	# Split into tiles so far grass is skipped on phones.
	var tile := 16.0
	for gx in 4:
		for gz in 4:
			var origin := Vector3(-32.0 + gx * tile + tile / 2, 0, -32.0 + gz * tile + tile / 2)
			var list: Array = []
			for i in 200:
				var x := rng.randf_range(-tile / 2, tile / 2)
				var z := rng.randf_range(-tile / 2, tile / 2)
				var s := rng.randf_range(0.7, 1.35)
				var here := Vector2(origin.x + x, origin.z + z)
				if _reserved(here, -0.3):
					continue
				var y := height(here.x, here.y)
				list.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s, s)), Vector3(x, y, z)))
			var node := _multi(mesh, list, 45.0)
			node.position = origin
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func glow(color: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	return m

func ball(radius: float, mat: Material) -> MeshInstance3D:
	var s := SphereMesh.new()
	s.radius = radius
	s.height = radius * 2.0
	s.radial_segments = 8
	s.rings = 4
	var mi := MeshInstance3D.new()
	mi.mesh = s
	mi.material_override = mat
	return mi

# The base (where hiders run to be safe), bushes to hide in and the border fence.
func _play_area(wood: Material) -> void:
	box(Vector3(0, 1.6, 0), Vector3(0.14, 3.2, 0.14), wood, false)
	box(Vector3(0.55, 2.85, 0), Vector3(0.95, 0.6, 0.04), glow(Color(1.0, 0.75, 0.1), 2.0), false)
	var ring := TorusMesh.new()
	ring.inner_radius = 2.0
	ring.outer_radius = 2.2
	var mi := MeshInstance3D.new()
	mi.mesh = ring
	mi.material_override = glow(Color(1.0, 0.75, 0.1), 2.5)
	mi.position = Vector3(0, 0.05, 0)
	mi.scale.y = 0.2
	add_child(mi)
	var leaves := _leaf_material()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for c in 34:
		_card(st, Vector3(rng.randf_range(-0.9, 0.9), rng.randf_range(0.2, 1.2), rng.randf_range(-0.9, 0.9)), 0.85)
	var mesh := st.commit()
	mesh.surface_set_material(0, leaves)
	var list: Array = []
	for i in 16:
		var p := _spot(9.0)
		bushes.append(Vector2(p.x, p.z))
		spots.append(Vector2(p.x, p.z))
		list.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU), p))
	_multi(mesh, list)
	spots.append(CAVE + Vector2(-1.5, -1.2))
	spots.append(CAVE + Vector2(1.5, -1.2))
	spots.append(Vector2(river_x(BRIDGE_Z) + 1.5, BRIDGE_Z))
	var edge := HALF + 0.6
	for k in range(-15, 16):
		var t := k * 2.0
		for p in [Vector2(t, -edge), Vector2(t, edge), Vector2(-edge, t), Vector2(edge, t)]:
			var y := height(p.x, p.y)
			box(Vector3(p.x, y + 0.6, p.y), Vector3(0.18, 1.3, 0.18), wood, false)
			var along := Vector3(2.0, 0.1, 0.08) if absf(p.y) > HALF else Vector3(0.08, 0.1, 2.0)
			box(Vector3(p.x, y + 0.95, p.y), along, wood, false)

func in_bush(p: Vector2) -> bool:
	for b in bushes:
		if p.distance_to(b) < 1.3:
			return true
	return false

func _cell(p: Vector2) -> Vector2i:
	var c := Vector2i(((p + Vector2(HALF, HALF)) * 2.0).round())
	c = c.clamp(Vector2i.ZERO, nav.region.size - Vector2i.ONE)
	for r in 8:
		for dx in range(-r, r + 1):
			for dz in range(-r, r + 1):
				var q := c + Vector2i(dx, dz)
				if nav.region.has_point(q) and not nav.is_point_solid(q):
					return q
	return c

func _build_nav() -> void:
	var size := int(HALF * 4) + 1
	nav.region = Rect2i(0, 0, size, size)
	nav.cell_size = Vector2(0.5, 0.5)
	nav.offset = Vector2(-HALF, -HALF)
	nav.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	nav.update()
	for x in size:
		for z in size:
			var p := nav.offset + Vector2(x, z) * 0.5
			if collide(p, height(p.x, p.y)).distance_to(p) > 0.05:
				nav.set_point_solid(Vector2i(x, z))

func path(from: Vector2, to: Vector2) -> PackedVector2Array:
	return nav.get_point_path(_cell(from), _cell(to))

func world_pbr(dark: Color, light: Color, freq: float, rough: float, bump: float, scale: Vector3) -> StandardMaterial3D:
	var m := pbr(dark, light, freq, rough, bump, scale)
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	return m

func box(center: Vector3, size: Vector3, mat: Material, solid := true) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = center
	add_child(mi)
	if solid:
		walls.append([Rect2(center.x - size.x / 2, center.z - size.z / 2, size.x, size.z), center.y - size.y / 2, center.y + size.y / 2])
	return mi

func _house(at: Vector2, wood: Material, roof: Material, secret: bool) -> void:
	var x := at.x
	var z := at.y
	var cloth := glow(Color(0.5, 0.12, 0.1), 0.0)
	var linen := glow(Color(0.75, 0.72, 0.65), 0.0)
	box(Vector3(x, 0.03, z), Vector3(8, 0.06, 6), wood, false)
	# front wall with a doorway
	box(Vector3(x - 2.4, 1.5, z + 3), Vector3(3.2, 3, 0.25), wood)
	box(Vector3(x + 2.4, 1.5, z + 3), Vector3(3.2, 3, 0.25), wood)
	box(Vector3(x, 2.65, z + 3), Vector3(1.6, 0.7, 0.25), wood)
	# side walls with windows
	for side in [-4.0, 4.0]:
		box(Vector3(x + side, 0.55, z), Vector3(0.25, 1.1, 6), wood)
		box(Vector3(x + side, 2.55, z), Vector3(0.25, 0.9, 6), wood)
		box(Vector3(x + side, 1.6, z - 1.9), Vector3(0.25, 1.0, 2.2), wood)
		box(Vector3(x + side, 1.6, z + 1.9), Vector3(0.25, 1.0, 2.2), wood)
	if secret:
		box(Vector3(x - 1.2, 1.5, z - 3), Vector3(5.6, 3, 0.25), wood)
		box(Vector3(x + 3.55, 1.5, z - 3), Vector3(0.9, 3, 0.25), wood)
		box(Vector3(x + 2.35, 2.75, z - 3), Vector3(1.5, 0.5, 0.25), wood)
		# a bookshelf you can walk through hides the back room
		box(Vector3(x + 2.35, 1.25, z - 2.95), Vector3(1.5, 2.5, 0.15), wood, false)
		for row in 4:
			for k in 6:
				var book := glow(Color.from_hsv(rng.randf(), 0.6, 0.45), 0.0)
				box(Vector3(x + 1.8 + k * 0.22, 0.45 + row * 0.55, z - 2.83), Vector3(0.14, 0.36, 0.1), book, false)
		box(Vector3(x + 2.0, 1.5, z - 5.4), Vector3(4.2, 3, 0.25), wood)
		box(Vector3(x, 1.5, z - 4.2), Vector3(0.25, 3, 2.4), wood)
		box(Vector3(x + 4, 1.5, z - 4.2), Vector3(0.25, 3, 2.4), wood)
		box(Vector3(x + 2, 3.05, z - 4.2), Vector3(4.2, 0.1, 2.6), wood)
		_lamp(Vector3(x + 0.6, 0.25, z - 5.0), Color(0.4, 0.8, 1.0), 0.1, 4.0)
	else:
		box(Vector3(x, 1.5, z - 3), Vector3(8, 3, 0.25), wood)
	box(Vector3(x, 3.05, z), Vector3(8.3, 0.1, 6.3), wood)
	for side in [-1.0, 1.0]:
		var slab := box(Vector3(x, 4.0, z + side * 1.65), Vector3(8.8, 0.15, 3.8), roof, false)
		slab.rotation.x = side * 0.52
	var prism := PrismMesh.new()
	prism.size = Vector3(6, 1.8, 0.2)
	for side in [-3.95, 3.95]:
		var gable := MeshInstance3D.new()
		gable.mesh = prism
		gable.material_override = wood
		gable.position = Vector3(x + side, 4.0, z)
		gable.rotation.y = PI / 2
		add_child(gable)
	box(Vector3(x - 2.9, 0.3, z - 1.8), Vector3(1.8, 0.6, 2.0), cloth)
	box(Vector3(x - 2.9, 0.68, z - 2.4), Vector3(1.4, 0.16, 0.6), linen, false)
	box(Vector3(x + 1.0, 0.8, z + 0.3), Vector3(1.6, 0.1, 1.0), wood)
	for lx in [-0.7, 0.7]:
		box(Vector3(x + 1.0 + lx, 0.38, z + 0.3), Vector3(0.1, 0.76, 0.8), wood, false)
	# wardrobe with a curtain to hide behind
	box(Vector3(x - 3.4, 1.1, z + 0.6), Vector3(1.0, 2.2, 0.1), wood)
	box(Vector3(x - 3.4, 1.1, z + 1.9), Vector3(1.0, 2.2, 0.1), wood)
	box(Vector3(x - 2.9, 1.1, z + 1.25), Vector3(0.05, 2.1, 1.2), cloth, false)
	box(Vector3(x + 5.0, 0.45, z + 1.0), Vector3(0.9, 0.9, 0.9), wood)
	box(Vector3(x + 5.0, 0.3, z + 2.0), Vector3(0.6, 0.6, 0.6), wood)
	_lamp(Vector3(x, 2.8, z), Color(1.0, 0.75, 0.4), 0.14, 7.0)

func _cave(rock: Material) -> void:
	var x := CAVE.x
	var z := CAVE.y
	box(Vector3(x, 1.4, z - 3), Vector3(7, 2.8, 1.0), rock)
	box(Vector3(x - 3, 1.4, z), Vector3(1.0, 2.8, 5), rock)
	box(Vector3(x + 3, 1.4, z), Vector3(1.0, 2.8, 5), rock)
	box(Vector3(x - 2.1, 1.4, z + 3), Vector3(2.8, 2.8, 1.0), rock)
	box(Vector3(x + 2.1, 1.4, z + 3), Vector3(2.8, 2.8, 1.0), rock)
	box(Vector3(x, 3.0, z), Vector3(7, 0.5, 7), rock)
	var sphere := SphereMesh.new()
	sphere.radial_segments = 9
	sphere.rings = 5
	sphere.radius = 1.0
	sphere.height = 2.0
	var stones: Array = []
	for i in 40:
		var a := rng.randf() * TAU
		var p := Vector3(x + cos(a) * 3.6, rng.randf_range(0.2, 3.2), z + sin(a) * 3.6)
		if p.z > z + 2.0 and absf(p.x - x) < 1.6:
			p.y = 3.4
		var s := rng.randf_range(0.5, 1.1)
		stones.append(Transform3D(Basis(Vector3.UP, a).scaled(Vector3(s, s * 0.7, s)), p))
	sphere.material = rock
	_multi(sphere, stones)
	# leaves hang over the entrance
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 45:
		_card(st, Vector3(x + rng.randf_range(-1.1, 1.1), rng.randf_range(0.2, 2.4), z + 3.6), 0.9)
	var bush := MeshInstance3D.new()
	bush.mesh = st.commit()
	bush.material_override = _leaf_material()
	add_child(bush)
	for i in 7:
		_lamp(Vector3(x + rng.randf_range(-2.2, 2.2), 0.15, z - 2.3 + rng.randf() * 0.4), Color(0.2, 0.9, 1.0), 0.09, 2.5 if i % 3 == 0 else 0.0)

func _lamp(pos: Vector3, color: Color, size: float, reach: float) -> void:
	var b := ball(size, glow(color, 4.0))
	b.position = pos
	add_child(b)
	if reach > 0.0:
		var l := OmniLight3D.new()
		l.position = pos + Vector3(0, -0.2 if pos.y > 2.0 else 0.3, 0)
		l.light_color = color
		l.light_energy = 1.6
		l.omni_range = reach
		add_child(l)

func _bridge() -> void:
	var wood := world_pbr(Color(0.2, 0.12, 0.06), Color(0.45, 0.3, 0.17), 0.03, 0.8, 5.0, Vector3(1.4, 0.4, 0.4))
	var cx := river_x(BRIDGE_Z)
	box(Vector3(cx, 0.15, BRIDGE_Z), Vector3(14, 0.2, 3), wood)
	for side in [-1.45, 1.45]:
		box(Vector3(cx, 1.15, BRIDGE_Z + side), Vector3(14, 0.1, 0.1), wood, false)
		for i in range(-3, 4):
			box(Vector3(cx + i * 2.2, 0.7, BRIDGE_Z + side), Vector3(0.14, 0.95, 0.14), wood, false)
	for px in [-3.0, 3.0]:
		box(Vector3(cx + px, -1.0, BRIDGE_Z), Vector3(0.4, 2.1, 2.6), wood)

func _river() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rows := 200
	var cols := 10
	for j in rows + 1:
		var z := -70.0 + j * 0.7
		for i in cols + 1:
			var u := float(i) / cols
			st.set_uv(Vector2(u, z))
			st.set_normal(Vector3.UP)
			st.add_vertex(Vector3(river_x(z) - 6.0 + u * 12.0, WATER, z))
	for j in rows:
		for i in cols:
			var a: int = j * (cols + 1) + i
			var c: int = a + cols + 1
			for k in [a, a + 1, c, a + 1, c + 1, c]:
				st.add_index(k)
	var n := FastNoiseLite.new()
	n.frequency = 0.04
	n.fractal_octaves = 3
	var img := n.get_seamless_image(256, 256)
	img.convert(Image.FORMAT_RGBA8)
	img.bump_map_to_normal_map(6.0)
	img.generate_mipmaps()
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;
uniform sampler2D ripples : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
varying vec2 wp;
void vertex() {
	wp = VERTEX.xz;
	VERTEX.y += sin(VERTEX.z * 1.6 - TIME * 2.2) * 0.025 + sin(VERTEX.x * 2.3 + TIME * 1.7) * 0.02;
}
void fragment() {
	vec3 a = texture(ripples, wp * 0.16 + vec2(0.0, -TIME * 0.07)).rgb;
	vec3 b = texture(ripples, wp * 0.37 + vec2(TIME * 0.02, -TIME * 0.12)).rgb;
	NORMAL_MAP = normalize((a + b) - 1.0) * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 0.8;
	float d = texture(depth_tex, SCREEN_UV).r;
	vec4 v = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, d, 1.0);
	float thick = max(VERTEX.z - v.z / v.w, 0.0);
	float deep = clamp(thick / 2.0, 0.0, 1.0);
	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	float foam = (1.0 - smoothstep(0.0, 0.3, thick)) * smoothstep(0.45, 0.6, a.r + b.g - 0.5);
	ALBEDO = mix(mix(vec3(0.06, 0.30, 0.28), vec3(0.01, 0.08, 0.12), deep), vec3(0.85), foam);
	ROUGHNESS = mix(0.04, 0.6, foam);
	METALLIC = 0.15;
	SPECULAR = 0.8;
	ALPHA = clamp(0.45 + deep * 0.45 + fresnel * 0.4 + foam, 0.0, 0.97);
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("ripples", ImageTexture.create_from_image(img))
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	add_child(mi)

# Keeps a player inside the map and out of trees, rocks and walls. y is the feet height.
func collide(p: Vector2, y: float) -> Vector2:
	for o in obstacles:
		var c := Vector2(o.x, o.y)
		var r: float = o.z + 0.3
		if y < o.w - 0.2 and p.distance_squared_to(c) < r * r:
			p = c + (p - c).normalized() * r
	for w in walls:
		var q: Rect2 = w[0].grow(0.28)
		if y < w[2] - 0.45 and y + 1.7 > w[1] and q.has_point(p):
			var push := [p.x - q.position.x, q.end.x - p.x, p.y - q.position.y, q.end.y - p.y]
			match push.find(push.min()):
				0: p.x = q.position.x
				1: p.x = q.end.x
				2: p.y = q.position.y
				3: p.y = q.end.y
	return p.clamp(Vector2(-HALF, -HALF), Vector2(HALF, HALF))

# Height of the ground, bridge or furniture under the player.
func floor_at(p: Vector2, y: float) -> float:
	var best := height(p.x, p.y)
	for w in walls:
		if w[2] > best and w[2] <= y + 0.45 and w[0].grow(0.15).has_point(p):
			best = w[2]
	return best

func blocked(a: Vector2, b: Vector2, y: float) -> bool:
	for o in obstacles:
		var c := Vector2(o.x, o.y)
		if y + 1.4 < o.w and Geometry2D.get_closest_point_to_segment(c, a, b).distance_to(c) < o.z * 0.8:
			return true
	for i in range(1, 20):
		var p := a.lerp(b, i / 20.0)
		for w in walls:
			if w[1] < y + 1.2 and w[2] > y + 1.2 and w[0].has_point(p):
				return true
	return false
