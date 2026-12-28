extends RefCounted
# Two adult (age 30) characters built from simple shapes.

static func _mat(c: Color, rough := 0.8) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	return m

static func _part(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3, scale := Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.scale = scale
	parent.add_child(mi)
	return mi

static func _capsule(r: float, h: float) -> CapsuleMesh:
	var m := CapsuleMesh.new()
	m.radius = r
	m.height = h
	m.radial_segments = 16
	m.rings = 5
	return m

static func _ball(r: float) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2.0
	m.radial_segments = 20
	m.rings = 10
	return m

static func _pivot(parent: Node3D, id: String, pos: Vector3) -> Node3D:
	var n := Node3D.new()
	n.name = id
	n.position = pos
	parent.add_child(n)
	return n

# The character faces -Z.
static func build(female: bool) -> Node3D:
	var root := Node3D.new()
	var skin := _mat(Color(0.72, 0.5, 0.37), 0.6)
	var hair := _mat(Color(0.09, 0.05, 0.03), 0.5)
	var top := _mat(Color(0.55, 0.1, 0.16) if female else Color(0.08, 0.2, 0.42))
	var legs := _mat(Color(0.07, 0.08, 0.11))
	var shoe := _mat(Color(0.2, 0.12, 0.07), 0.5)
	var dark := _mat(Color(0.05, 0.03, 0.02), 0.2)
	var shoulder := 0.21 if female else 0.27
	_part(root, _capsule(0.17, 0.66), top, Vector3(0, 1.21, 0), Vector3(1.0 if female else 1.2, 1, 0.75))
	_part(root, _capsule(0.16, 0.36), legs, Vector3(0, 0.93, 0), Vector3(1.1 if female else 1.0, 1, 0.8))
	_part(root, _capsule(0.055, 0.18), skin, Vector3(0, 1.55, 0))
	_part(root, _ball(0.135), skin, Vector3(0, 1.69, 0), Vector3(0.95, 1.12, 1.0))
	for side in [-1.0, 1.0]:
		_part(root, _ball(0.017), dark, Vector3(side * 0.045, 1.71, -0.128))
		_part(root, _capsule(0.008, 0.055), hair, Vector3(side * 0.047, 1.745, -0.128)).rotation.z = PI / 2
	_part(root, _ball(0.022), skin, Vector3(0, 1.675, -0.135))
	_part(root, _capsule(0.008, 0.06), _mat(Color(0.45, 0.2, 0.18)), Vector3(0, 1.625, -0.12)).rotation.z = PI / 2
	_part(root, _ball(0.146), hair, Vector3(0, 1.745, 0.025), Vector3(1.02, 0.9, 1.02))
	if female:
		_part(root, _capsule(0.1, 0.45), hair, Vector3(0, 1.56, 0.11), Vector3(1.3, 1, 0.6))
	for side in [-1.0, 1.0]:
		var label := "L" if side < 0 else "R"
		var arm := _pivot(root, "Arm" + label, Vector3(side * shoulder, 1.43, 0))
		_part(arm, _capsule(0.062, 0.36), top, Vector3(0, -0.14, 0))
		_part(arm, _capsule(0.045, 0.34), skin, Vector3(0, -0.43, 0))
		_part(arm, _ball(0.052), skin, Vector3(0, -0.62, 0))
		var leg := _pivot(root, "Leg" + label, Vector3(side * 0.1, 0.9, 0))
		_part(leg, _capsule(0.082, 0.5), legs, Vector3(0, -0.21, 0))
		_part(leg, _capsule(0.065, 0.5), legs, Vector3(0, -0.62, 0))
		_part(leg, _capsule(0.07, 0.26), shoe, Vector3(0, -0.85, -0.05)).rotation.x = PI / 2
	var mark := StandardMaterial3D.new()
	mark.albedo_color = Color(1, 0.1, 0.05)
	mark.emission_enabled = true
	mark.emission = Color(1, 0.1, 0.05)
	mark.emission_energy_multiplier = 4.0
	_part(root, _ball(0.07), mark, Vector3(0, 2.08, 0)).name = "Mark"
	root.get_node("Mark").visible = false
	return root

static func animate(root: Node3D, moving: float, time: float) -> void:
	var swing := sin(time * 8.0) * 0.6 * moving
	root.get_node("LegL").rotation.x = swing
	root.get_node("LegR").rotation.x = -swing
	root.get_node("ArmL").rotation.x = -swing * 0.8
	root.get_node("ArmR").rotation.x = swing * 0.8
