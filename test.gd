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
	game.character_menu()
	await shot("2_man")
	game._choose(true)
	await shot("3_woman")
	game._close()
	game.set_process(false)
	var f = game.forest
	var h: Vector2 = f.HOUSES[0]
	look(Vector3(h.x + 7, 3, h.y + 11), Vector3(h.x, 1.5, h.y))
	await shot("4_house")
	look(Vector3(h.x - 1.5, 1.7, h.y + 2.4), Vector3(h.x + 2, 1.0, h.y - 3))
	await shot("5_inside")
	var rx: float = f.river_x(12.0)
	look(Vector3(rx - 7, 2.5, 16), Vector3(f.river_x(0.0), -0.5, 0))
	await shot("6_river")
	look(Vector3(f.CAVE.x + 4, 2, f.CAVE.y + 10), Vector3(f.CAVE.x, 1.2, f.CAVE.y))
	await shot("7_cave")
