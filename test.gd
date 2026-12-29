extends Node
# Used only by the build server: screenshots and a two-player online test.

var game
var role := ""

func _init(main, mode: String) -> void:
	game = main
	role = mode

func wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout

func until(check: Callable, what: String) -> void:
	for i in 600:
		if check.call():
			print(role, " OK: ", what)
			return
		await wait(0.1)
	print(role, " FAIL: ", what)
	get_tree().quit(1)

func _ready() -> void:
	if role == "shots":
		await shots()
		get_tree().quit()
		return
	if role == "bots":
		await bot_rounds()
		get_tree().quit()
		return
	var net = game.net
	net.cfg = {"database_url": "http://127.0.0.1:8765", "api_key": "x", "client_id": "x", "client_secret": "x"}
	net.uid = role
	net.player_name = role
	net.expires_at = 1e12
	game.hide_time = 3.0
	game.online = await net.ensure_profile()
	if role == "host":
		await wait(3.0)
		var code = await net.db("users/guest/code")
		print(await net.add_friend(str(code[1])))
		await game.create_room(false, "guest")
		await until(func(): return game.players.size() == 2, "both players in party")
		await game._start_round()
	else:
		var invite := {}
		for i in 300:
			var r = await net.db("invites/guest/host")
			if r[1] is Dictionary:
				invite = r[1]
				break
			await wait(0.1)
		await game.join(str(invite.get("room", "")))
		await until(func(): return game.players.size() == 2, "joined from invite")
	await until(func(): return game.state.get("round", 0) >= 1 and game._phase() == "seek", "seek phase")
	if game.state.seeker == role:
		var other := "guest" if role == "host" else "host"
		await wait(1.0)
		var p: Dictionary = game.players[other]
		game.pos = Vector2(p.x, float(p.z) + 1.5)
		game.feet = float(p.y)
		game.yaw = 0.0
		await wait(0.2)
		for i in 20:
			game._tag()
			await wait(0.2)
	await until(func(): return game._phase() == "over", "round over after tag")
	await wait(3.0)
	get_tree().quit()

# Plays whole rounds against the bots at high speed, with the player standing still.
func bot_rounds() -> void:
	game.hide_time = 20.0
	game.seek_time = 120.0
	Engine.max_fps = 60
	Engine.time_scale = 3.0
	for seeker in [false, true]:
		game.start_solo(seeker)
		var travelled := 0.0
		var last := {}
		while game._phase() != "over":
			await wait(1.0)
			for id in game.bots:
				var p: Vector2 = game.bots[id].pos
				travelled += p.distance_to(last.get(id, p))
				last[id] = p
		var found := 0
		var safe := 0
		for id in game.players:
			found += int(game._found(id))
			safe += int(game._safe(id))
		print("bots OK: round finished, player_is_seeker=", seeker, " found=", found, " safe=", safe, " metres=", int(travelled))
		if travelled < 50.0 or (not seeker and found + safe == 0):
			print("bots FAIL: bots are not playing")
			get_tree().quit(1)
		game.leave()

func shot(id: String) -> void:
	await wait(1.0)
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.resize(960, 540)
	img.save_jpg(OS.get_environment("SHOTS") + "/" + id + ".jpg", 0.85)

func look(from: Vector3, at: Vector3) -> void:
	game.cam.position = from
	game.cam.look_at(at)

func shots() -> void:
	game.main_menu()
	await shot("1_menu")
	game.rules_menu()
	await shot("2_rules")
	game.character_menu()
	await shot("3_character")
	game._choose(true)
	await shot("30_woman")
	var view: Camera3D = game.stage.get_camera_3d()
	view.position = Vector3(0, 1.48, 1.3)
	view.rotation.x = 0.0
	await shot("31_woman_face")
	game._choose(false)
	view.position.y = 1.62
	await shot("32_man_face")
	view.position = Vector3(0, 1.15, 3.6)
	view.rotation.x = -0.07
	game.start_solo(false)
	await wait(4.0)
	await shot("4_countdown_hider")
	game.hide_time = 6.0
	await wait(3.0)
	await shot("5_seeking")
	game.leave()
	game.hide_time = 30.0
	game.start_solo(true)
	await shot("6_countdown_seeker")
	game.hide_time = 1.0
	game.pos = Vector2(0, 6)
	await wait(1.0)
	var p: Dictionary = game.players.bot0
	p.x = 0.0
	p.z = 4.0
	p.y = game.forest.height(0, 4)
	game.bots.bot0.pos = Vector2(0, 4)
	game.bots.bot0.path = PackedVector2Array()
	game.yaw = 0.0
	await shot("7_tag")
	game.leave()
	game._close()
	game.set_process(false)
	var spot := Vector3(0, game.forest.height(0, 8), 8)
	var people: Array = []
	for i in 3:
		var c = game.Character.build(i == 1)
		c.position = spot + Vector3(i * 0.8 - 0.8, 0, 0)
		c.rotation.y = PI
		if i == 2:
			game.Character.animate(c, 1.0, 0.2)
			c.rotation.y = PI / 2
		game.add_child(c)
		people.append(c)
	look(spot + Vector3(0, 1.3, 2.7), spot + Vector3(0, 0.9, 0))
	await shot("90_people")
	look(spot + Vector3(-0.4, 1.62, 1.0), spot + Vector3(-0.4, 1.58, 0))
	await shot("91_faces")
	for c in people:
		c.queue_free()
	var f = game.forest
	look(Vector3(2, 46, 34), Vector3(0, 0, 0))
	await shot("8_whole_map")
