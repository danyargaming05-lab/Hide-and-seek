extends Node

const Character = preload("res://character.gd")
const SEEK_TIME := 180.0
var hide_time := 30.0

var net = preload("res://net.gd").new()
var forest = preload("res://forest.gd").new()
var cam := Camera3D.new()
var torch := SpotLight3D.new()
var ui := CanvasLayer.new()
var shade: ColorRect
var menu: VBoxContainer
var status: Label
var info: Label
var blind: ColorRect
var tag_btn: Button
var crouch_btn: Button
var jump_btn: Button
var start_btn: Button
var leave_btn: Button
var party_btn: Button

var online := false
var female := false
var room := ""
var public_room := false
var session := 0
var menu_id := 0
var state: Dictionary = {}
var players: Dictionary = {}
var avatars: Dictionary = {}
var preview_avatar: Node3D
var clock_offset := 0.0
var playing := false
var crouch := false
var pos := Vector2(3, 3)
var feet := 0.0
var fall := 0.0
var yaw := 0.0
var pitch := 0.0
var move_id := -1
var look_id := -1
var move_from := Vector2.ZERO
var move := Vector2.ZERO

func _ready() -> void:
	randomize()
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
	cam.far = 180
	cam.add_child(torch)
	torch.spot_range = 22
	torch.spot_angle = 28
	torch.light_energy = 3
	torch.visible = false
	wait.queue_free()
	_build_ui()
	var prefs := ConfigFile.new()
	if prefs.load("user://prefs.cfg") == OK:
		female = prefs.get_value("me", "female", false)
	var configured: bool = net.load_config()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--test="):
			add_child(load("res://test.gd").new(self, arg.trim_prefix("--test=")))
			return
	if configured and await net.restore():
		online = await net.ensure_profile()
	main_menu()

func _label(text: String, size := 28) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 8)
	return l

func _button(parent: Node, text: String, action: Callable, width := 420) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(width, 68)
	b.add_theme_font_size_override("font_size", 28)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.07, 0.2, 0.13, 0.92)
	style.set_corner_radius_all(16)
	style.set_border_width_all(2)
	style.border_color = Color(0.55, 0.85, 0.5)
	for kind in ["normal", "hover", "pressed", "focus", "disabled"]:
		b.add_theme_stylebox_override(kind, style)
	if action.is_valid():
		b.pressed.connect(action)
	parent.add_child(b)
	return b

func _input_box(placeholder: String, length: int) -> LineEdit:
	var e := LineEdit.new()
	e.placeholder_text = placeholder
	e.max_length = length
	e.custom_minimum_size = Vector2(420, 62)
	e.add_theme_font_size_override("font_size", 28)
	menu.add_child(e)
	return e

func _build_ui() -> void:
	blind = ColorRect.new()
	blind.color = Color.BLACK
	blind.set_anchors_preset(Control.PRESET_FULL_RECT)
	blind.mouse_filter = Control.MOUSE_FILTER_IGNORE
	blind.visible = false
	ui.add_child(blind)
	shade = ColorRect.new()
	shade.color = Color(0, 0.05, 0.03, 0.45)
	shade.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	shade.offset_right = 520
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(shade)
	info = _label("")
	info.position = Vector2(30, 20)
	ui.add_child(info)
	var scroll := ScrollContainer.new()
	scroll.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	scroll.offset_left = 50
	scroll.offset_right = 490
	scroll.offset_top = 20
	scroll.offset_bottom = -20
	ui.add_child(scroll)
	menu = VBoxContainer.new()
	menu.add_theme_constant_override("separation", 10)
	scroll.add_child(menu)
	status = _label("", 24)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.custom_minimum_size = Vector2(420, 0)
	menu.add_child(status)
	tag_btn = _hud_button("TAG", -250, -290)
	jump_btn = _hud_button("JUMP", -250, -195)
	crouch_btn = _hud_button("CROUCH", -250, -100)
	start_btn = _button(ui, "Start round", _start_round, 300)
	start_btn.position = Vector2(500, 110)
	leave_btn = _button(ui, "Menu", leave, 150)
	leave_btn.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	leave_btn.offset_left = -180
	leave_btn.offset_right = -30
	leave_btn.offset_top = 20
	party_btn = _button(ui, "Friends", party_menu, 150)
	party_btn.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	party_btn.offset_left = -350
	party_btn.offset_right = -200
	party_btn.offset_top = 20
	for b in [start_btn, leave_btn, party_btn]:
		b.visible = false

# Touches on these are read in _input, so they work while the other thumb moves.
func _hud_button(text: String, x: float, y: float) -> Button:
	var b := _button(ui, text, Callable(), 220)
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	b.offset_left = x
	b.offset_top = y
	b.offset_right = x + 220
	b.offset_bottom = y + 80
	b.visible = false
	return b

# ---- menus ----
func _open(title: String) -> int:
	menu_id += 1
	for c in menu.get_children():
		if c != status:
			menu.remove_child(c)
			c.queue_free()
	menu.get_parent().visible = true
	shade.visible = true
	status.text = title
	if preview_avatar:
		preview_avatar.queue_free()
		preview_avatar = null
	return menu_id

func _close() -> void:
	_open("")
	menu.get_parent().visible = false
	shade.visible = false

func main_menu() -> void:
	var id := _open("FOREST HIDE AND SEEK")
	_button(menu, "Play online", quick_play)
	_button(menu, "Party with friends", party_menu)
	_button(menu, "Character: " + ("Woman, 30" if female else "Man, 30"), character_menu)
	_button(menu, "Explore alone", func(): _enter(""))
	if not online:
		if net.load_config():
			_button(menu, "Sign in with Google", sign_in_menu)
		else:
			status.text += "\nOnline play needs Firebase keys (see SETUP.md)"
		return
	status.text += "\nSigned in as " + net.player_name
	_watch_invites(id)

func character_menu() -> void:
	_open("Choose your character")
	_button(menu, "Man, 30", func(): _choose(false))
	_button(menu, "Woman, 30", func(): _choose(true))
	_button(menu, "Back", main_menu)
	preview_avatar = Character.build(female)
	add_child(preview_avatar)

func _choose(value: bool) -> void:
	female = value
	var prefs := ConfigFile.new()
	prefs.set_value("me", "female", female)
	prefs.save("user://prefs.cfg")
	character_menu()

func sign_in_menu() -> void:
	var id := _open("Connecting to Google...")
	_button(menu, "Back", main_menu)
	var good = await net.sign_in(func(code, url):
		if id == menu_id:
			DisplayServer.clipboard_set(code)
			status.text = "Open %s and enter this code (copied): %s" % [url, code]
			OS.shell_open(url))
	if good:
		online = await net.ensure_profile()
	if id == menu_id:
		main_menu()
		if not online:
			status.text += "\nSign-in failed. Try again."

func _need_online() -> bool:
	if online:
		return false
	if net.load_config():
		sign_in_menu()
	else:
		main_menu()
		status.text = "Online play is not set up yet. Add the Firebase keys (SETUP.md), then install the new APK."
	return true

func quick_play() -> void:
	if _need_online():
		return
	var id := _open("Looking for a game...")
	var r = await net.db("public")
	if id != menu_id:
		return
	if r[1] is Dictionary:
		for c in r[1]:
			var e: Dictionary = r[1][c]
			if Time.get_unix_time_from_system() * 1000.0 + clock_offset - float(e.get("t", 0)) < 12000.0 and int(e.get("n", 0)) < 8:
				join(c, true)
				return
	create_room(true)

func create_room(is_public: bool, invite := "") -> void:
	var c: String = net.letters(4)
	var r = await net.db("rooms/" + c + "/state", HTTPClient.METHOD_PUT, {"host": net.uid, "round": 0, "start": 0, "seeker": "", "open": is_public})
	if not net.ok(r):
		status.text = "Could not create a game (error %d)" % r[0]
		return
	if invite != "":
		await send_invite(invite, c)
	_enter(c, is_public)

func join(c: String, is_public := false) -> void:
	var r = await net.db("rooms/" + c + "/state")
	if c.length() == 4 and r[1] is Dictionary and r[1].has("host"):
		_enter(c, is_public)
	else:
		status.text = "Game not found"

func send_invite(fid: String, c: String) -> void:
	await net.db("invites/" + fid + "/" + net.uid, HTTPClient.METHOD_PUT, {"room": c, "name": net.player_name, "t": {".sv": "timestamp"}})

func party_menu() -> void:
	if _need_online():
		return
	var id := _open("Your friend code: %s\nShare it with friends." % net.code)
	var box := _input_box("Friend's code", 6)
	_button(menu, "Add friend", func():
		var message: String = await net.add_friend(box.text)
		if id == menu_id:
			await party_menu()
			status.text += "\n" + message)
	if room == "":
		var code_box := _input_box("Party code", 4)
		_button(menu, "Join party", func(): join(code_box.text.strip_edges().to_upper()))
		_button(menu, "Create party", func(): create_room(false))
	_button(menu, "Back", func():
		if room == "":
			main_menu()
		else:
			_close())
	var friends = await net.db("friends/" + net.uid)
	if id != menu_id or not (friends[1] is Dictionary):
		return
	for fid in friends[1]:
		var friend: String = str(friends[1][fid])
		var b := _button(menu, "Invite " + friend, Callable())
		b.pressed.connect(func():
			b.disabled = true
			b.text = "Invited " + friend
			if room == "":
				create_room(false, fid)
			else:
				send_invite(fid, room))

func _watch_invites(id: int) -> void:
	var shown: Array = []
	while id == menu_id:
		var r = await net.db("invites/" + net.uid)
		if id != menu_id:
			return
		if r[1] is Dictionary:
			for from in r[1]:
				var inv: Dictionary = r[1][from]
				if not shown.has(from) and Time.get_unix_time_from_system() * 1000.0 - float(inv.get("t", 0)) < 300000.0:
					shown.append(from)
					_button(menu, "Join " + str(inv.get("name", "friend")), func():
						net.db("invites/" + net.uid + "/" + from, HTTPClient.METHOD_DELETE)
						join(str(inv.room)))
		await get_tree().create_timer(3.0).timeout

# ---- game ----
func _enter(code: String, is_public := false) -> void:
	session += 1
	room = code
	public_room = is_public
	playing = true
	state = {}
	players = {}
	_close()
	for b in [jump_btn, crouch_btn, leave_btn]:
		b.visible = true
	party_btn.visible = room != ""
	var a := randf() * TAU
	pos = Vector2(cos(a), sin(a)) * 4.0
	feet = forest.height(pos.x, pos.y)
	fall = 0.0
	yaw = atan2(pos.x, pos.y)
	pitch = 0.0
	if room != "":
		info.text = "Joining..."
		_sync(session)
	else:
		info.text = "Left thumb moves, right thumb looks"

func leave() -> void:
	session += 1
	playing = false
	if room != "":
		net.db("rooms/" + room + "/players/" + net.uid, HTTPClient.METHOD_DELETE)
	room = ""
	info.text = ""
	for b in [tag_btn, jump_btn, crouch_btn, leave_btn, party_btn, start_btn]:
		b.visible = false
	blind.visible = false
	torch.visible = false
	move = Vector2.ZERO
	move_id = -1
	look_id = -1
	for id in avatars.keys():
		avatars[id].queue_free()
	avatars.clear()
	main_menu()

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
	if t < hide_time:
		return "hide"
	var left := 0
	for id in players:
		if id != state.get("seeker", "") and not _found(id):
			left += 1
	return "seek" if t < hide_time + SEEK_TIME and left > 0 else "over"

func _sync(mine: int) -> void:
	while mine == session:
		var path: String = "rooms/" + room
		var me := {"name": net.player_name, "female": female, "x": pos.x, "y": feet, "z": pos.y, "yaw": yaw, "crouch": crouch, "t": {".sv": "timestamp"}}
		var sent = await net.db(path + "/players/" + net.uid, HTTPClient.METHOD_PATCH, me)
		if sent[1] is Dictionary and sent[1].has("t"):
			clock_offset = float(sent[1].t) - Time.get_unix_time_from_system() * 1000.0
		var got = await net.db(path)
		if mine != session:
			return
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
			if public_room and state.get("host", "") == net.uid:
				await net.db("public/" + room, HTTPClient.METHOD_PUT, {"t": {".sv": "timestamp"}, "n": players.size()})
			# A round cannot continue without its seeker.
			if _phase() in ["hide", "seek"] and not players.has(state.get("seeker", "")) and state.get("host", "") == net.uid:
				await net.db(path + "/state", HTTPClient.METHOD_PATCH, {"round": 0})
		await get_tree().create_timer(0.15).timeout

func _start_round() -> void:
	var ids := players.keys()
	if ids.size() < 2:
		return
	var n := int(state.get("round", 0)) + 1
	state = {"host": net.uid, "round": n, "start": _now(), "seeker": ids[randi() % ids.size()], "open": public_room}
	await net.db("rooms/" + room + "/state", HTTPClient.METHOD_PUT, state)

func _target() -> String:
	var forward := Vector2(-sin(yaw), -cos(yaw))
	for id in players:
		if id == net.uid or _found(id):
			continue
		var p := Vector2(players[id].x, players[id].z)
		var d := p - pos
		if d.length() < 3.5 and forward.dot(d.normalized()) > 0.85 and absf(float(players[id].get("y", 0)) - feet) < 1.5 and not forest.blocked(pos, p, feet):
			return id
	return ""

func _jump() -> void:
	if feet <= forest.floor_at(pos, feet) + 0.05:
		fall = 5.2
		crouch = false

func _tag() -> void:
	var id := _target()
	if id != "":
		net.db("rooms/" + room + "/players/" + id + "/found", HTTPClient.METHOD_PUT, int(state.round))

func _input(event: InputEvent) -> void:
	if not playing or menu.get_parent().visible:
		return
	var width := get_viewport().get_visible_rect().size.x
	if event is InputEventScreenTouch:
		if event.pressed:
			for b in [leave_btn, party_btn, start_btn]:
				if b.visible and b.get_global_rect().has_point(event.position):
					return
			if tag_btn.visible and tag_btn.get_global_rect().has_point(event.position):
				_tag()
			elif jump_btn.get_global_rect().has_point(event.position):
				_jump()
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

func _process(delta: float) -> void:
	if not playing:
		if preview_avatar:
			var base: float = forest.height(0, 8)
			preview_avatar.position = Vector3(0, base, 8)
			preview_avatar.rotation.y = PI + sin(Time.get_ticks_msec() * 0.001) * 0.6
			cam.position = Vector3(-0.7, base + 1.3, 10.6)
			cam.rotation = Vector3(-0.1, 0, 0)
		else:
			cam.position = Vector3(2, 4.5, 16)
			cam.rotation = Vector3(-0.15, -0.55, 0)
		return
	var phase := _phase() if room != "" else "preview"
	var seeker: bool = state.get("seeker", "") == net.uid and room != ""
	var frozen := (phase == "hide" and seeker) or (phase == "seek" and _found(net.uid))
	blind.visible = phase == "hide" and seeker
	delta = minf(delta, 0.05)
	if not frozen:
		var speed := 1.8 if crouch else (4.8 if seeker else 4.2)
		if feet < forest.WATER - 0.4:
			speed *= 0.55
		var dir := Vector2(move.x, move.y).rotated(-yaw)
		pos = forest.collide(pos + dir * speed * delta, feet)
	fall -= 14.0 * delta
	feet += fall * delta
	var ground: float = forest.floor_at(pos, feet - fall * delta)
	if feet <= ground:
		feet = ground
		fall = 0.0
	cam.position = Vector3(pos.x, feet + (0.9 if crouch else 1.65), pos.y)
	cam.rotation = Vector3(pitch, yaw, 0)
	torch.visible = seeker and phase == "seek"
	for id in avatars.keys():
		if not players.has(id):
			avatars[id].queue_free()
			avatars.erase(id)
	for id in players:
		if id == net.uid:
			continue
		var p: Dictionary = players[id]
		var fresh := not avatars.has(id)
		if fresh:
			avatars[id] = Character.build(p.get("female", false))
			add_child(avatars[id])
		var a: Node3D = avatars[id]
		var goal := Vector3(p.x, float(p.get("y", 0)), p.z)
		var gap := Vector2(a.position.x - goal.x, a.position.z - goal.z).length()
		a.position = goal if fresh else a.position.lerp(goal, minf(1.0, delta * 8.0))
		a.rotation.y = lerp_angle(a.rotation.y, float(p.yaw), minf(1.0, delta * 8.0))
		a.scale.y = 0.6 if p.get("crouch", false) else 1.0
		a.visible = not (phase == "seek" and _found(id))
		a.get_node("Mark").visible = id == state.get("seeker", "")
		Character.animate(a, clampf(gap * 3.0, 0.0, 1.0), Time.get_ticks_msec() * 0.001)
	tag_btn.visible = seeker and phase == "seek"
	tag_btn.modulate = Color(1, 0.4, 0.3) if tag_btn.visible and _target() != "" else Color.WHITE
	start_btn.visible = room != "" and state.get("host", "") == net.uid and phase in ["lobby", "over"] and players.size() >= 2
	if room == "" or state.is_empty():
		return
	var head := "%s %s   Players %d\n" % ["Online game" if public_room else "Party code", room, players.size()]
	match phase:
		"lobby":
			info.text = head + "Waiting for the host (2 players minimum)"
		"hide":
			info.text = head + ("You are the SEEKER. Wait " if seeker else "HIDE! ") + str(int(hide_time - _elapsed()) + 1)
		"seek":
			var role := "Find them!" if seeker else ("You were found" if _found(net.uid) else "Stay hidden")
			info.text = head + role + "  " + str(int(hide_time + SEEK_TIME - _elapsed()) + 1)
		"over":
			var survivors := 0
			for id in players:
				if id != state.get("seeker", "") and not _found(id):
					survivors += 1
			info.text = head + ("Hiders win!" if survivors > 0 else "Seeker wins!")
