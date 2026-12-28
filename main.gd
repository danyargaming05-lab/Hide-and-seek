extends Node

const HIDE_TIME := 30.0
const SEEK_TIME := 180.0

var net = preload("res://net.gd").new()
var forest = preload("res://forest.gd").new()
var cam := Camera3D.new()
var torch := SpotLight3D.new()
var ui := CanvasLayer.new()
var menu: VBoxContainer
var info: Label
var status: Label
var blind: ColorRect
var tag_btn: Button
var crouch_btn: Button
var start_btn: Button

var room := ""
var state: Dictionary = {}
var players: Dictionary = {}
var avatars: Dictionary = {}
var clock_offset := 0.0
var playing := false
var crouch := false
var pos := Vector2(3, 3)
var yaw := 0.0
var pitch := 0.0
var move_id := -1
var look_id := -1
var move_from := Vector2.ZERO
var move := Vector2.ZERO

func _ready() -> void:
	add_child(net)
	add_child(ui)
	var wait := _label("Growing the forest...", 36)
	wait.set_anchors_preset(Control.PRESET_CENTER)
	ui.add_child(wait)
	await get_tree().process_frame
	await get_tree().process_frame
	add_child(forest)
	forest.build()
	add_child(cam)
	cam.fov = 70
	cam.far = 160
	cam.add_child(torch)
	torch.spot_range = 22
	torch.spot_angle = 28
	torch.light_energy = 5
	torch.visible = false
	wait.queue_free()
	_build_ui()
	if not net.load_config():
		status.text = "Setup not finished: add your keys to config.json.\nYou can preview the forest for now."
		_button(menu, "Preview forest", func(): _enter(""))
	elif await net.restore():
		_lobby_menu()
	else:
		_sign_in_menu()

func _label(text: String, size := 28) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 8)
	return l

func _button(parent: Node, text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(360, 80)
	b.add_theme_font_size_override("font_size", 30)
	if action.is_valid():
		b.pressed.connect(action)
	parent.add_child(b)
	return b

func _build_ui() -> void:
	blind = ColorRect.new()
	blind.color = Color.BLACK
	blind.set_anchors_preset(Control.PRESET_FULL_RECT)
	blind.mouse_filter = Control.MOUSE_FILTER_IGNORE
	blind.visible = false
	ui.add_child(blind)
	info = _label("")
	info.position = Vector2(30, 20)
	ui.add_child(info)
	menu = VBoxContainer.new()
	menu.set_anchors_preset(Control.PRESET_CENTER)
	menu.grow_horizontal = Control.GROW_DIRECTION_BOTH
	menu.grow_vertical = Control.GROW_DIRECTION_BOTH
	menu.add_theme_constant_override("separation", 14)
	ui.add_child(menu)
	status = _label("", 26)
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	menu.add_child(status)
	tag_btn = _hud_button("TAG", -260, -200)
	crouch_btn = _hud_button("CROUCH", -260, -100)
	start_btn = _button(ui, "Start round", _start_round)
	start_btn.set_anchors_preset(Control.PRESET_CENTER_TOP)
	start_btn.position.x -= 180
	start_btn.position.y = 110
	start_btn.visible = false

# Touches on these are read in _input, so they work while the other thumb moves.
func _hud_button(text: String, x: float, y: float) -> Button:
	var b := _button(ui, text, Callable())
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.custom_minimum_size = Vector2(220, 80)
	b.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	b.offset_left = x
	b.offset_top = y
	b.offset_right = x + 220
	b.offset_bottom = y + 80
	b.visible = false
	return b

func _clear_menu() -> void:
	for c in menu.get_children():
		if c != status:
			c.queue_free()

func _sign_in_menu() -> void:
	_clear_menu()
	status.text = "FOREST HIDE AND SEEK"
	var google := _button(menu, "Sign in with Google", Callable())
	google.pressed.connect(func():
		google.disabled = true
		var ok = await net.sign_in(func(code, url):
			DisplayServer.clipboard_set(code)
			status.text = "Open %s\nand enter this code (copied): %s" % [url, code]
			OS.shell_open(url))
		if ok:
			_lobby_menu()
		else:
			status.text = "Sign-in failed. Try again."
			google.disabled = false)

func _lobby_menu() -> void:
	_clear_menu()
	status.text = "Hello, " + net.player_name + "\nMap: Forest (City coming later)"
	var code := LineEdit.new()
	code.placeholder_text = "Room code"
	code.max_length = 4
	code.custom_minimum_size = Vector2(360, 70)
	code.add_theme_font_size_override("font_size", 30)
	_button(menu, "Create room", func():
		var letters := "ABCDEFGHJKLMNPQRSTUVWXYZ"
		var c := ""
		for i in 4:
			c += letters[randi() % letters.length()]
		var r = await net.db("rooms/" + c, HTTPClient.METHOD_PUT, {"state": {"host": net.uid, "round": 0, "start": 0, "seeker": ""}})
		if r[0] == 200:
			_enter(c)
		else:
			status.text = "Could not create a room (error %d)" % r[0])
	menu.add_child(code)
	_button(menu, "Join room", func():
		var c := code.text.strip_edges().to_upper()
		var r = await net.db("rooms/" + c + "/state")
		if c.length() == 4 and r[1] is Dictionary and r[1].has("host"):
			_enter(c)
		else:
			status.text = "Room not found")

func _enter(code: String) -> void:
	room = code
	playing = true
	menu.visible = false
	crouch_btn.visible = true
	var a := randf() * TAU
	pos = Vector2(cos(a), sin(a)) * 4.0
	yaw = atan2(pos.x, pos.y)
	if room != "":
		_sync()
	else:
		info.text = "Preview: left thumb moves, right thumb looks"

func _now() -> float:
	return Time.get_unix_time_from_system() * 1000.0 + clock_offset

func _elapsed() -> float:
	return (_now() - float(state.get("start", 0))) / 1000.0

func _found(id: String) -> bool:
	return int(players.get(id, {}).get("found", -1)) == int(state.get("round", 0))

func _phase() -> String:
	if int(state.get("round", 0)) == 0:
		return "lobby"
	var t := _elapsed()
	if t < HIDE_TIME:
		return "hide"
	var left := 0
	for id in players:
		if id != state.get("seeker", "") and not _found(id):
			left += 1
	return "seek" if t < HIDE_TIME + SEEK_TIME and left > 0 else "over"

func _sync() -> void:
	while room != "":
		var path: String = "rooms/" + room
		var me := {"name": net.player_name, "x": pos.x, "z": pos.y, "yaw": yaw, "crouch": crouch, "t": {".sv": "timestamp"}}
		var sent = await net.db(path + "/players/" + net.uid, HTTPClient.METHOD_PATCH, me)
		if sent[1] is Dictionary and sent[1].has("t"):
			clock_offset = float(sent[1].t) - Time.get_unix_time_from_system() * 1000.0
		var got = await net.db(path)
		if got[1] is Dictionary and got[1].has("state"):
			state = got[1].state
			players = {}
			var all: Dictionary = got[1].get("players", {})
			for id in all:
				if all[id].has("t") and _now() - float(all[id].t) < 10000.0:
					players[id] = all[id]
			# If the host left, the first remaining player takes over.
			var ids := players.keys()
			ids.sort()
			if not players.has(state.host) and ids.size() > 0 and ids[0] == net.uid:
				await net.db(path + "/state", HTTPClient.METHOD_PATCH, {"host": net.uid})
			# A round cannot continue without its seeker.
			if _phase() in ["hide", "seek"] and not players.has(state.get("seeker", "")) and state.get("host", "") == net.uid:
				await net.db(path + "/state", HTTPClient.METHOD_PATCH, {"round": 0})
		await get_tree().create_timer(0.15).timeout

func _start_round() -> void:
	var ids := players.keys()
	if ids.size() < 2:
		return
	var n := int(state.get("round", 0)) + 1
	state = {"host": net.uid, "round": n, "start": _now(), "seeker": ids[randi() % ids.size()]}
	await net.db("rooms/" + room + "/state", HTTPClient.METHOD_PUT, state)

func _target() -> String:
	var forward := Vector2(-sin(yaw), -cos(yaw))
	for id in players:
		if id == net.uid or _found(id):
			continue
		var p := Vector2(players[id].x, players[id].z)
		var d := p - pos
		if d.length() < 3.5 and forward.dot(d.normalized()) > 0.85 and not forest.blocked(pos, p):
			return id
	return ""

func _input(event: InputEvent) -> void:
	if not playing:
		return
	var width := get_viewport().get_visible_rect().size.x
	if event is InputEventScreenTouch:
		if event.pressed:
			if tag_btn.visible and tag_btn.get_global_rect().has_point(event.position):
				var id := _target()
				if id != "":
					net.db("rooms/" + room + "/players/" + id + "/found", HTTPClient.METHOD_PUT, int(state.round))
			elif crouch_btn.get_global_rect().has_point(event.position):
				crouch = not crouch
			elif event.position.x < width / 2 and move_id < 0:
				move_id = event.index
				move_from = event.position
			elif look_id < 0:
				look_id = event.index
		elif event.index == move_id:
			move_id = -1
			move = Vector2.ZERO
		elif event.index == look_id:
			look_id = -1
	elif event is InputEventScreenDrag:
		if event.index == move_id:
			move = ((event.position - move_from) / 90.0).limit_length(1.0)
		elif event.index == look_id:
			yaw -= event.relative.x * 0.005
			pitch = clampf(pitch - event.relative.y * 0.004, -1.2, 1.2)

func _avatar(id: String) -> Node3D:
	var root := Node3D.new()
	var cloth: StandardMaterial3D = forest.pbr(Color(0.10, 0.12, 0.08), Color(0.30, 0.27, 0.18), 0.08, 0.9, 3.0)
	var body := MeshInstance3D.new()
	var capsule := CapsuleMesh.new()
	capsule.radius = 0.3
	capsule.height = 1.4
	body.mesh = capsule
	body.material_override = cloth
	body.position.y = 0.7
	root.add_child(body)
	var head: MeshInstance3D = forest.ball(0.22, cloth)
	head.position.y = 1.62
	root.add_child(head)
	var band: MeshInstance3D = forest.ball(0.09, forest.glow(Color(1, 0.1, 0.05), 5.0))
	band.name = "Band"
	band.position.y = 1.95
	root.add_child(band)
	add_child(root)
	avatars[id] = root
	return root

func _process(delta: float) -> void:
	if not playing:
		cam.position = Vector3(0, forest.height(0, 0) + 2.2, 10)
		return
	var phase := _phase() if room != "" else "preview"
	var seeker: bool = state.get("seeker", "") == net.uid and room != ""
	var frozen := (phase == "hide" and seeker) or (phase == "seek" and _found(net.uid))
	blind.visible = phase == "hide" and seeker
	if not frozen:
		var speed := 1.8 if crouch else (4.8 if seeker else 4.2)
		var dir := Vector2(move.x, move.y).rotated(-yaw)
		pos = forest.collide(pos + dir * speed * delta)
	cam.position = Vector3(pos.x, forest.height(pos.x, pos.y) + (0.8 if crouch else 1.65), pos.y)
	cam.rotation = Vector3(pitch, yaw, 0)
	torch.visible = seeker and phase == "seek"
	for id in avatars.keys():
		if not players.has(id):
			avatars[id].queue_free()
			avatars.erase(id)
	for id in players:
		if id == net.uid:
			continue
		var fresh := not avatars.has(id)
		var a: Node3D = avatars[id] if not fresh else _avatar(id)
		var p: Dictionary = players[id]
		var goal := Vector3(p.x, forest.height(p.x, p.z), p.z)
		a.position = goal if fresh else a.position.lerp(goal, minf(1.0, delta * 8.0))
		a.rotation.y = lerp_angle(a.rotation.y, float(p.yaw), minf(1.0, delta * 8.0))
		a.scale.y = 0.55 if p.get("crouch", false) else 1.0
		a.visible = not (phase == "seek" and _found(id))
		a.get_node("Band").visible = id == state.get("seeker", "")
	tag_btn.visible = seeker and phase == "seek"
	tag_btn.modulate = Color(1, 0.4, 0.3) if tag_btn.visible and _target() != "" else Color.WHITE
	start_btn.visible = room != "" and state.get("host", "") == net.uid and phase in ["lobby", "over"] and players.size() >= 2
	if room == "":
		return
	var head := "Room %s   Players %d\n" % [room, players.size()]
	match phase:
		"lobby":
			info.text = head + "Waiting for the host (2 players minimum)"
		"hide":
			info.text = head + ("You are the SEEKER. Wait " if seeker else "HIDE! ") + str(int(HIDE_TIME - _elapsed()) + 1)
		"seek":
			var role := "Find them!" if seeker else ("You were found" if _found(net.uid) else "Stay hidden")
			info.text = head + role + "  " + str(int(HIDE_TIME + SEEK_TIME - _elapsed()) + 1)
		"over":
			var survivors := 0
			for id in players:
				if id != state.get("seeker", "") and not _found(id):
					survivors += 1
			info.text = head + ("Hiders win!" if survivors > 0 else "Seeker wins!")
