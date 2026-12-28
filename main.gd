extends Node

const Character = preload("res://character.gd")
const Hud = preload("res://hud.gd")
const GOLD := Color(1.0, 0.78, 0.25)
const LEAF := Color(0.545, 0.867, 0.231) # logo background
const CREAM := Color(0.996, 1.0, 0.729)
const DARK := Color(0.13, 0.22, 0.02)
const RED := Color(1.0, 0.36, 0.3)
const GREEN := Color(0.45, 0.9, 0.6)

var hide_time := 30.0
var seek_time := 180.0

var net = preload("res://net.gd").new()
var forest = preload("res://forest.gd").new()
var cam := Camera3D.new()
var torch := SpotLight3D.new()
var ui := CanvasLayer.new()
var shade: ColorRect
var card: PanelContainer
var title: Label
var menu: VBoxContainer
var status: Label
var blind: ColorRect
var top: PanelContainer
var role_label: Label
var time_label: Label
var left_label: Label
var big: Label
var hint: Label
var stick
var tag_btn
var jump_btn
var crouch_btn
var start_btn: Button
var leave_btn: Button

var online := false
var female := false
var room := ""
var solo := false
var public_room := false
var session := 0
var menu_id := 0
var state: Dictionary = {}
var players: Dictionary = {}
var avatars: Dictionary = {}
var bots: Dictionary = {}
var preview_avatar: Node3D
var lobby: Control
var stage := SubViewport.new()
var clock_offset := 0.0
var solo_ms := 1000000.0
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
var seen_round := 0
var left_base := false
var safe_round := -1
var first_found := ""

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
	cam.far = 150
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

# ---- UI building blocks ----
func _label(text: String, size := 28, color := Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
	l.add_theme_constant_override("outline_size", 6)
	return l

func _box(color: Color, radius := 22, pad := 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.set_corner_radius_all(radius)
	s.set_content_margin_all(pad)
	s.anti_aliasing = true
	return s

func _button(parent: Node, text: String, action: Callable, style := "normal", width := 440) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(width, 66)
	b.add_theme_font_size_override("font_size", 27)
	var fill := Color(1, 1, 1, 0.09)
	var ink := Color.WHITE
	if style == "primary":
		fill = CREAM
		ink = DARK
	elif style == "ghost":
		fill = Color(0, 0, 0, 0.25)
		ink = Color(0.75, 0.85, 0.8)
	for kind in ["normal", "hover", "focus", "disabled"]:
		b.add_theme_stylebox_override(kind, _box(fill, 33))
	b.add_theme_stylebox_override("pressed", _box(fill.darkened(0.25), 33))
	for kind in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(kind, ink)
	if action.is_valid():
		b.pressed.connect(action)
	parent.add_child(b)
	return b

func _input_box(placeholder: String, length: int) -> LineEdit:
	var e := LineEdit.new()
	e.placeholder_text = placeholder
	e.max_length = length
	e.alignment = HORIZONTAL_ALIGNMENT_CENTER
	e.custom_minimum_size = Vector2(440, 62)
	e.add_theme_font_size_override("font_size", 28)
	e.add_theme_stylebox_override("normal", _box(Color(0, 0, 0, 0.4), 18, 10))
	menu.add_child(e)
	return e

func _place(c: Control, preset: int, x: float, y: float, w: float, h: float) -> void:
	ui.add_child(c)
	c.set_anchors_preset(preset)
	c.offset_left = x
	c.offset_top = y
	c.offset_right = x + w
	c.offset_bottom = y + h

func _centered(size: int, color: Color, y: float) -> Label:
	var l := _label("", size, color)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_place(l, Control.PRESET_CENTER_TOP, -600, y, 1200, size * 1.4)
	return l

func _build_ui() -> void:
	blind = ColorRect.new()
	blind.color = Color(0.01, 0.02, 0.02)
	blind.set_anchors_preset(Control.PRESET_FULL_RECT)
	blind.mouse_filter = Control.MOUSE_FILTER_IGNORE
	blind.visible = false
	ui.add_child(blind)

	top = PanelContainer.new()
	top.add_theme_stylebox_override("panel", _box(Color(0.02, 0.07, 0.05, 0.75), 28, 10))
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(top, Control.PRESET_CENTER_TOP, -310, 14, 620, 70)
	var row := HBoxContainer.new()
	top.add_child(row)
	role_label = _label("", 27, GOLD)
	time_label = _label("", 40)
	left_label = _label("", 27)
	for l in [role_label, time_label, left_label]:
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.custom_minimum_size = Vector2(190, 0)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		row.add_child(l)
	big = _centered(96, GOLD, 180)
	hint = _centered(30, Color.WHITE, 310)

	stick = Hud.new("stick", "", 105)
	_place(stick, Control.PRESET_BOTTOM_LEFT, 50, -260, 210, 210)
	jump_btn = Hud.new("jump", "JUMP", 72, GREEN)
	_place(jump_btn, Control.PRESET_BOTTOM_RIGHT, -190, -200, 144, 144)
	crouch_btn = Hud.new("crouch", "CROUCH", 58, Color(0.55, 0.75, 1.0))
	_place(crouch_btn, Control.PRESET_BOTTOM_RIGHT, -340, -140, 116, 116)
	tag_btn = Hud.new("tag", "TAG", 68, RED)
	_place(tag_btn, Control.PRESET_BOTTOM_RIGHT, -200, -370, 136, 136)

	_build_lobby()
	card = PanelContainer.new()
	card.add_theme_stylebox_override("panel", _box(DARK, 34, 30))
	_place(card, Control.PRESET_LEFT_WIDE, 40, 24, 500, -48)
	card.offset_bottom = -24
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	card.add_child(column)
	title = _label("", 40, CREAM)
	column.add_child(title)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(scroll)
	menu = VBoxContainer.new()
	menu.add_theme_constant_override("separation", 12)
	scroll.add_child(menu)
	status = _label("", 22, Color(0.75, 0.86, 0.8))
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.custom_minimum_size = Vector2(440, 0)
	menu.add_child(status)

	start_btn = _button(ui, "Start round", _start_round, "primary", 300)
	start_btn.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	start_btn.offset_left = -150
	start_btn.offset_right = 150
	start_btn.offset_top = -110
	start_btn.offset_bottom = -44
	leave_btn = _button(ui, "Menu", leave, "ghost", 130)
	leave_btn.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	leave_btn.offset_left = -160
	leave_btn.offset_right = -30
	leave_btn.offset_top = 18
	_hud(false)

func _hud(on: bool) -> void:
	for c in [top, big, hint, stick, jump_btn, crouch_btn, tag_btn, leave_btn]:
		c.visible = on
	start_btn.visible = false
	blind.visible = false

func _build_lobby() -> void:
	lobby = ColorRect.new()
	lobby.color = LEAF
	lobby.set_anchors_preset(Control.PRESET_FULL_RECT)
	lobby.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(lobby)
	var logo := TextureRect.new()
	logo.texture = load("res://logo.png")
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lobby.add_child(logo)
	logo.anchor_left = 0.0
	logo.anchor_right = 1.0
	logo.anchor_bottom = 1.0
	logo.offset_left = 560
	logo.offset_right = -360
	logo.offset_top = 60
	logo.offset_bottom = -60
	var box := SubViewportContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lobby.add_child(box)
	box.anchor_left = 1.0
	box.anchor_right = 1.0
	box.anchor_bottom = 1.0
	box.offset_left = -360
	box.offset_right = -20
	stage.own_world_3d = true
	stage.transparent_bg = true
	stage.msaa_3d = Viewport.MSAA_4X
	stage.size = Vector2i(340, 720)
	box.stretch = true
	box.add_child(stage)
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.75, 0.8, 0.7)
	env.ambient_light_energy = 0.6
	var we := WorldEnvironment.new()
	we.environment = env
	stage.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-30, 35, 0)
	stage.add_child(sun)
	var podium := MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = 0.6
	disc.bottom_radius = 0.65
	disc.height = 0.1
	podium.mesh = disc
	var paint := StandardMaterial3D.new()
	paint.albedo_color = Color(0.2, 0.33, 0.02)
	podium.material_override = paint
	podium.position.y = -0.05
	stage.add_child(podium)
	var view := Camera3D.new()
	view.fov = 34
	view.position = Vector3(0, 1.15, 3.6)
	view.rotation.x = -0.07
	stage.add_child(view)

func _show_character() -> void:
	if preview_avatar:
		preview_avatar.queue_free()
	preview_avatar = Character.build(female)
	stage.add_child(preview_avatar)

# ---- menus ----
func _open(heading: String) -> int:
	menu_id += 1
	for c in menu.get_children():
		if c != status:
			menu.remove_child(c)
			c.queue_free()
	card.visible = true
	lobby.visible = not playing
	get_viewport().disable_3d = lobby.visible
	title.text = heading
	status.text = ""
	return menu_id

func _close() -> void:
	_open("")
	card.visible = false
	lobby.visible = false
	get_viewport().disable_3d = false

func main_menu() -> void:
	var id := _open("LOBBY")
	_show_character()
	status.text = "Forest map"
	_button(menu, "Play with bots", bots_menu, "primary")
	_button(menu, "Play online", quick_play)
	_button(menu, "Party with friends", party_menu)
	_button(menu, "Character: " + ("Woman, 30" if female else "Man, 30"), character_menu)
	_button(menu, "Rules", rules_menu)
	if not online:
		if net.load_config():
			_button(menu, "Sign in with Google", sign_in_menu)
		return
	status.text += "  •  " + net.player_name
	_watch_invites(id)

func bots_menu() -> void:
	_open("Your role")
	status.text = "You play with 5 bots."
	_button(menu, "Hider", func(): start_solo(false), "primary")
	_button(menu, "Seeker", func(): start_solo(true), "primary")
	_button(menu, "Back", main_menu, "ghost")

func rules_menu() -> void:
	_open("Rules")
	_button(menu, "Back", main_menu, "ghost")
	var l := _label("""1. One player is the SEEKER. Everyone else is a HIDER.
2. The seeker closes their eyes and counts 30 seconds. The screen stays dark.
3. Hiders hide before the count ends.
4. Then the seeker has 3 minutes to search.
5. Seeker: get close, face a hider and press TAG. A found hider is out.
6. Hiders: run back to the golden BASE to be SAFE. You must first go far from the base.
7. Crouching, especially in bushes, makes you harder for bots to see.
8. Stay inside the fence.
9. The seeker wins by finding every hider. Otherwise the hiders win.
10. The first hider found is the next seeker.""", 22)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(430, 0)
	menu.add_child(l)

func character_menu() -> void:
	_open("Character")
	_button(menu, "Man, 30", func(): _choose(false), "normal" if female else "primary")
	_button(menu, "Woman, 30", func(): _choose(true), "primary" if female else "normal")
	_button(menu, "Back", main_menu, "ghost")
	_show_character()

func _choose(value: bool) -> void:
	female = value
	var prefs := ConfigFile.new()
	prefs.set_value("me", "female", female)
	prefs.save("user://prefs.cfg")
	character_menu()

func sign_in_menu() -> void:
	var id := _open("Connecting to Google...")
	_button(menu, "Back", main_menu, "ghost")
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
		_button(menu, "Create party", func(): create_room(false), "primary")
	_button(menu, "Back", func():
		if room == "":
			main_menu()
		else:
			_close(), "ghost")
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
						join(str(inv.room)), "primary")
		await get_tree().create_timer(3.0).timeout

# ---- game ----
func _reset(code: String) -> void:
	session += 1
	room = code
	playing = true
	state = {}
	players = {}
	bots = {}
	seen_round = 0
	safe_round = -1
	first_found = ""
	_close()
	_hud(true)
	_spawn()

func _spawn() -> void:
	var a := randf() * TAU
	pos = Vector2(cos(a), sin(a)) * 1.6
	feet = forest.height(pos.x, pos.y)
	fall = 0.0
	yaw = atan2(pos.x, pos.y)
	pitch = 0.0
	crouch = false
	left_base = false

func _enter(code: String, is_public := false) -> void:
	_reset(code)
	solo = false
	public_room = is_public
	_sync(session)

func start_solo(as_seeker: bool) -> void:
	_reset("BOTS")
	solo = true
	net.uid = net.uid if online else "me"
	players[net.uid] = {"name": "You", "female": female}
	for i in 5:
		var id := "bot%d" % i
		var a := TAU * i / 5.0
		var p := Vector2(cos(a), sin(a)) * 3.0
		players[id] = {"name": ["Sara", "Ali", "Lana", "Aram", "Dina"][i], "female": i % 2 == 0, "x": p.x, "z": p.y, "y": 0.0, "yaw": 0.0, "crouch": false}
		bots[id] = {"pos": p, "y": 0.0, "path": PackedVector2Array(), "goal": p, "wait": 0.0, "stuck": 0.0, "left": false, "queue": [], "chase": ""}
	_publish_me()
	var seeker: String = net.uid if as_seeker else "bot%d" % (randi() % 5)
	_new_round(seeker, 1)

func _new_round(seeker: String, n: int) -> void:
	state = {"host": net.uid, "round": n, "start": _now(), "seeker": seeker, "open": public_room}
	first_found = ""
	if not solo:
		return
	var free: Array = forest.spots.duplicate()
	free.shuffle()
	for id in bots:
		var b: Dictionary = bots[id]
		b.left = false
		b.chase = ""
		b.path = PackedVector2Array()
		b.queue = forest.spots.duplicate()
		b.queue.shuffle()
		players[id].crouch = false
		if id != seeker:
			b.goal = free.pop_back()
			b.path = forest.path(b.pos, b.goal)

func leave() -> void:
	session += 1
	playing = false
	if not solo and room != "":
		net.db("rooms/" + room + "/players/" + net.uid, HTTPClient.METHOD_DELETE)
	room = ""
	solo = false
	_hud(false)
	move = Vector2.ZERO
	move_id = -1
	look_id = -1
	for id in avatars.keys():
		avatars[id].queue_free()
	avatars.clear()
	main_menu()

func _now() -> float:
	if solo:
		return solo_ms
	return Time.get_unix_time_from_system() * 1000.0 + clock_offset

func _elapsed() -> float:
	return (_now() - float(state.get("start", 0))) / 1000.0

func _found(id: String) -> bool:
	return int(players.get(id, {}).get("found", -1)) == int(state.get("round", 0))

func _safe(id: String) -> bool:
	return int(players.get(id, {}).get("safe", -1)) == int(state.get("round", 0))

# Hiders who are still in play.
func _hiding() -> Array:
	var out: Array = []
	for id in players:
		if id != state.get("seeker", "") and not _found(id) and not _safe(id):
			out.append(id)
	return out

func _phase() -> String:
	if int(state.get("round", 0)) == 0:
		return "lobby"
	var t := _elapsed()
	if t < hide_time:
		return "hide"
	return "seek" if t < hide_time + seek_time and not _hiding().is_empty() else "over"

func _seeker_wins() -> bool:
	for id in players:
		if id != state.get("seeker", "") and not _found(id):
			return false
	return true

func _publish_me() -> void:
	var me: Dictionary = players.get(net.uid, {})
	me.merge({"name": "You", "female": female, "x": pos.x, "y": feet, "z": pos.y, "yaw": yaw, "crouch": crouch}, true)
	players[net.uid] = me

func _sync(mine: int) -> void:
	while mine == session:
		var path: String = "rooms/" + room
		var me := {"name": net.player_name, "female": female, "x": pos.x, "y": feet, "z": pos.y, "yaw": yaw, "crouch": crouch, "safe": safe_round, "t": {".sv": "timestamp"}}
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
			var ids := players.keys()
			ids.sort()
			if not players.has(state.host) and ids.size() > 0 and ids[0] == net.uid:
				await net.db(path + "/state", HTTPClient.METHOD_PATCH, {"host": net.uid})
			if public_room and state.get("host", "") == net.uid:
				await net.db("public/" + room, HTTPClient.METHOD_PUT, {"t": {".sv": "timestamp"}, "n": players.size()})
			if _phase() in ["hide", "seek"] and not players.has(state.get("seeker", "")) and state.get("host", "") == net.uid:
				await net.db(path + "/state", HTTPClient.METHOD_PATCH, {"round": 0})
		await get_tree().create_timer(0.15).timeout

func _start_round() -> void:
	var ids := players.keys()
	if ids.size() < 2:
		return
	var seeker: String = first_found if players.has(first_found) else ids[randi() % ids.size()]
	var n := int(state.get("round", 0)) + 1
	_new_round(seeker, n)
	if solo:
		_spawn()
	else:
		await net.db("rooms/" + room + "/state", HTTPClient.METHOD_PUT, state)

func _mark_found(id: String) -> void:
	if first_found == "":
		first_found = id
	if solo:
		players[id].found = int(state.round)
	else:
		players[id].found = int(state.round)
		net.db("rooms/" + room + "/players/" + id + "/found", HTTPClient.METHOD_PUT, int(state.round))

func _target() -> String:
	var forward := Vector2(-sin(yaw), -cos(yaw))
	for id in _hiding():
		if id == net.uid:
			continue
		var p := Vector2(players[id].x, players[id].z)
		var d := p - pos
		if d.length() < 2.8 and forward.dot(d.normalized()) > 0.6 and absf(float(players[id].get("y", 0)) - feet) < 1.5 and not forest.blocked(pos, p, feet):
			return id
	return ""

func _jump() -> void:
	if feet <= forest.floor_at(pos, feet) + 0.05:
		fall = 5.2
		crouch = false

func _tag() -> void:
	if state.get("seeker", "") != net.uid or _phase() != "seek":
		return
	var id := _target()
	if id != "":
		_mark_found(id)

# ---- bots ----
func _sees(from: Vector2, facing: float, y: float, id: String) -> bool:
	var p := Vector2(players[id].x, players[id].z)
	var d := p - from
	var reach := 15.0
	if players[id].get("crouch", false):
		reach = 2.5 if forest.in_bush(p) else 6.0
	if d.length() > reach:
		return false
	if d.length() > 2.0 and Vector2(-sin(facing), -cos(facing)).dot(d.normalized()) < 0.45:
		return false
	return not forest.blocked(from, p, y)

func _walk(b: Dictionary, speed: float, delta: float) -> bool:
	var path: PackedVector2Array = b.path
	while path.size() > 0 and b.pos.distance_to(path[0]) < 0.3:
		path.remove_at(0)
	b.path = path
	if path.is_empty():
		return false
	var dir: Vector2 = (path[0] - b.pos).normalized()
	var before: Vector2 = b.pos
	b.pos = forest.collide(b.pos + dir * speed * delta, b.y)
	b.stuck = b.stuck + delta if b.pos.distance_to(before) < speed * delta * 0.3 else 0.0
	if b.stuck > 1.0:
		b.stuck = 0.0
		b.path = PackedVector2Array()
	return true

func _bots(delta: float) -> void:
	var phase := _phase()
	var seeker: String = state.get("seeker", "")
	var hunter := Vector2(players[seeker].x, players[seeker].z)
	for id in bots:
		var b: Dictionary = bots[id]
		var me: Dictionary = players[id]
		var moving := false
		var facing: float = me.yaw
		if id == seeker:
			if phase == "seek":
				moving = _seek(id, b, delta)
		elif (phase == "hide" or phase == "seek") and not _found(id):
			var base_far: bool = b.pos.length() > 10.0
			b.left = b.left or base_far
			if phase == "seek" and not _safe(id):
				if b.pos.length() < 2.3 and b.left:
					me.safe = int(state.round)
				# run for the base when the seeker is far away from it
				elif b.goal != Vector2.ZERO and b.left and hunter.length() > 17.0 and hunter.distance_to(b.pos) > 14.0 and randf() < delta * 0.05:
					b.goal = Vector2.ZERO
					b.path = forest.path(b.pos, b.goal)
			moving = _walk(b, 4.2, delta)
			me.crouch = not moving and b.goal != Vector2.ZERO
			if not moving and b.goal == Vector2.ZERO and not _safe(id):
				b.path = forest.path(b.pos, b.goal)
		b.y = forest.floor_at(b.pos, b.y if b.y != 0.0 else forest.height(b.pos.x, b.pos.y))
		if moving and not b.path.is_empty():
			var d: Vector2 = b.path[0] - b.pos
			facing = atan2(-d.x, -d.y)
		me.x = b.pos.x
		me.z = b.pos.y
		me.y = b.y
		me.yaw = facing

func _seek(id: String, b: Dictionary, delta: float) -> bool:
	var me: Dictionary = players[id]
	if b.chase != "" and not (b.chase in _hiding()):
		b.chase = ""
	for other in _hiding():
		if b.chase == "" and _sees(b.pos, me.yaw, b.y, other):
			b.chase = other
	b.wait -= delta
	if b.chase != "":
		var p := Vector2(players[b.chase].x, players[b.chase].z)
		if b.pos.distance_to(p) < 1.7 and not forest.blocked(b.pos, p, b.y):
			_mark_found(b.chase)
			b.chase = ""
			return false
		if b.wait <= 0.0 or b.path.is_empty():
			b.wait = 0.5
			b.path = forest.path(b.pos, p)
		return _walk(b, 4.0, delta)
	if _walk(b, 3.6, delta):
		return true
	# look around, then check the next hiding place
	if b.wait <= 0.0:
		if b.queue.is_empty():
			b.queue = forest.spots.duplicate()
			b.queue.shuffle()
		var next: Vector2 = b.queue[0]
		for q in b.queue:
			if b.pos.distance_to(q) < b.pos.distance_to(next):
				next = q
		b.queue.erase(next)
		b.path = forest.path(b.pos, next)
		b.wait = 1.2
	else:
		me.yaw = me.yaw + delta * 4.0
	return false

# ---- input ----
func _input(event: InputEvent) -> void:
	if not playing or card.visible:
		return
	var width := get_viewport().get_visible_rect().size.x
	if event is InputEventScreenTouch:
		if event.pressed:
			for b in [leave_btn, start_btn]:
				if b.visible and b.get_global_rect().has_point(event.position):
					return
			if tag_btn.hit(event.position):
				_tag()
			elif jump_btn.hit(event.position):
				_jump()
			elif crouch_btn.hit(event.position):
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

# ---- every frame ----
func _process(delta: float) -> void:
	if not playing:
		if preview_avatar and lobby.visible:
			preview_avatar.rotation.y = PI + sin(Time.get_ticks_msec() * 0.0008) * 0.5
		return
	delta = minf(delta, 0.05)
	if solo:
		solo_ms += delta * 1000.0
		_publish_me()
		_bots(delta)
	var phase := _phase()
	var seeker: bool = state.get("seeker", "") == net.uid
	if int(state.get("round", 0)) != seen_round:
		seen_round = int(state.get("round", 0))
		if seen_round > 0:
			_spawn()
	if not (phase == "hide" and seeker):
		var speed := 1.8 if crouch else (4.6 if seeker else 4.2)
		if feet < forest.WATER - 0.4:
			speed *= 0.55
		var dir := move.rotated(-yaw)
		pos = forest.collide(pos + dir * speed * delta, feet)
	fall -= 14.0 * delta
	feet += fall * delta
	var ground: float = forest.floor_at(pos, feet - fall * delta)
	if feet <= ground:
		feet = ground
		fall = 0.0
	# reaching the base makes a hider safe, once they have been away from it
	left_base = left_base or pos.length() > 10.0
	if phase == "seek" and not seeker and left_base and pos.length() < 2.3 and not _found(net.uid):
		safe_round = int(state.round)
		if players.has(net.uid):
			players[net.uid].safe = safe_round
	cam.position = Vector3(pos.x, feet + (0.9 if crouch else 1.65), pos.y)
	cam.rotation = Vector3(pitch, yaw, 0)
	_draw_players(delta, phase)
	_draw_hud(phase, seeker)

func _draw_players(delta: float, phase: String) -> void:
	for id in avatars.keys():
		if not players.has(id):
			avatars[id].queue_free()
			avatars.erase(id)
	for id in players:
		if id == net.uid or not players[id].has("x"):
			continue
		var p: Dictionary = players[id]
		var fresh := not avatars.has(id)
		if fresh:
			avatars[id] = Character.build(p.get("female", false))
			add_child(avatars[id])
		var a: Node3D = avatars[id]
		var goal := Vector3(p.x, float(p.get("y", 0)), p.z)
		var gap := Vector2(a.position.x - goal.x, a.position.z - goal.z).length()
		a.position = goal if fresh else a.position.lerp(goal, minf(1.0, delta * 10.0))
		a.rotation.y = lerp_angle(a.rotation.y, float(p.yaw), minf(1.0, delta * 8.0))
		a.scale.y = 0.6 if p.get("crouch", false) else 1.0
		a.visible = not (phase != "over" and _found(id))
		a.get_node("Mark").visible = id == state.get("seeker", "")
		Character.animate(a, clampf(gap * 4.0, 0.0, 1.0), Time.get_ticks_msec() * 0.001)

func _draw_hud(phase: String, seeker: bool) -> void:
	var out := _found(net.uid)
	var safe := _safe(net.uid)
	var t := _elapsed()
	var hiders := _hiding()
	blind.visible = phase == "hide" and seeker
	tag_btn.visible = seeker and phase == "seek"
	tag_btn.active = tag_btn.visible and _target() != ""
	crouch_btn.active = crouch
	stick.knob = move
	for c in [stick, tag_btn, crouch_btn, jump_btn]:
		c.queue_redraw()
	start_btn.visible = phase in ["lobby", "over"] and state.get("host", net.uid) == net.uid and players.size() >= 2
	start_btn.text = "Start round" if phase == "lobby" else "Play again"
	role_label.text = "SEEKER" if seeker else "HIDER"
	role_label.add_theme_color_override("font_color", RED if seeker else GREEN)
	var left: float = hide_time - t if phase == "hide" else hide_time + seek_time - t
	time_label.text = "%d:%02d" % [int(ceil(left)) / 60, int(ceil(left)) % 60] if phase in ["hide", "seek"] else "--:--"
	left_label.text = "Hiding: %d" % hiders.size()
	big.text = ""
	hint.text = ""
	match phase:
		"lobby":
			role_label.text = "Room " + room
			left_label.text = "Players: %d" % players.size()
			var names: Array = []
			for id in players:
				names.append(str(players[id].get("name", "Player")))
			hint.text = "In the room: " + ", ".join(names) + "\nThe host starts with 2 or more."
		"hide":
			big.text = str(int(ceil(left)))
			hint.text = "You are the SEEKER. Eyes closed, keep counting!" if seeker else "You are a HIDER. Find a hiding place!"
		"seek":
			if t - hide_time < 2.0:
				big.text = "GO!" if seeker else "HIDE!"
			if seeker:
				hint.text = ""
			elif out:
				hint.text = "You were found. Watch the others."
			elif safe:
				hint.text = "SAFE! You made it to the base."
			else:
				hint.text = "Stay hidden, or run to the golden base!" if left_base else "Get away from the base!"
		"over":
			var won: bool = _seeker_wins() if seeker else not _seeker_wins()
			big.text = "YOU WIN!" if won else "YOU LOSE"
			hint.text = "Seeker found everyone." if _seeker_wins() else "Some hiders were never found."
