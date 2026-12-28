extends Node
# Google sign-in (device code flow) and Firebase Realtime Database over HTTPS.

var cfg: Dictionary = {}
var uid := ""
var player_name := ""
var id_token := ""
var refresh_token := ""
var expires_at := 0.0

func load_config() -> bool:
	var data = JSON.parse_string(FileAccess.get_file_as_string("res://config.json"))
	if data is Dictionary:
		cfg = data
	for key in ["api_key", "database_url", "client_id", "client_secret"]:
		var v := str(cfg.get(key, ""))
		if v == "" or v.begins_with("PASTE"):
			return false
	return true

func _call(url: String, method: int, body := "", type := "application/json") -> Array:
	var req := HTTPRequest.new()
	req.timeout = 10.0
	add_child(req)
	if req.request(url, ["Content-Type: " + type], method, body) != OK:
		req.queue_free()
		return [0, null]
	var res = await req.request_completed
	req.queue_free()
	var json := JSON.new()
	if json.parse(res[3].get_string_from_utf8()) != OK:
		return [res[1], null]
	return [res[1], json.data]

func _form(url: String, fields: Dictionary) -> Array:
	return await _call(url, HTTPClient.METHOD_POST, HTTPClient.new().query_string_from_dict(fields), "application/x-www-form-urlencoded")

# show_code is called with the code the player must type at google.com/device
func sign_in(show_code: Callable) -> bool:
	var start = await _form("https://oauth2.googleapis.com/device/code", {"client_id": cfg.client_id, "scope": "openid email profile"})
	if start[0] != 200:
		return false
	var d: Dictionary = start[1]
	show_code.call(d.user_code, d.verification_url)
	var wait := float(d.get("interval", 5))
	var end := Time.get_unix_time_from_system() + float(d.expires_in)
	while Time.get_unix_time_from_system() < end:
		await get_tree().create_timer(wait).timeout
		var t = await _form("https://oauth2.googleapis.com/token", {"client_id": cfg.client_id, "client_secret": cfg.client_secret, "device_code": d.device_code, "grant_type": "urn:ietf:params:oauth:grant-type:device_code"})
		if t[0] == 200:
			return await _firebase(t[1].id_token)
		var err := ""
		if t[1] is Dictionary:
			err = str(t[1].get("error", ""))
		if err == "slow_down":
			wait += 5.0
		elif err != "authorization_pending" and t[0] != 0:
			return false
	return false

func _firebase(google_token: String) -> bool:
	var body := JSON.stringify({"postBody": "id_token=" + google_token + "&providerId=google.com", "requestUri": "http://localhost", "returnSecureToken": true})
	var r = await _call("https://identitytoolkit.googleapis.com/v1/accounts:signInWithIdp?key=" + cfg.api_key, HTTPClient.METHOD_POST, body)
	if r[0] != 200:
		return false
	uid = r[1].localId
	player_name = str(r[1].get("displayName", "Player"))
	_keep(r[1].idToken, r[1].refreshToken, float(r[1].expiresIn))
	return true

func _keep(token: String, new_refresh: String, seconds: float) -> void:
	id_token = token
	refresh_token = new_refresh
	expires_at = Time.get_unix_time_from_system() + seconds - 300.0
	var f := ConfigFile.new()
	f.set_value("auth", "refresh", new_refresh)
	f.set_value("auth", "name", player_name)
	f.save("user://auth.cfg")

func refresh() -> bool:
	var r = await _form("https://securetoken.googleapis.com/v1/token?key=" + cfg.api_key, {"grant_type": "refresh_token", "refresh_token": refresh_token})
	if r[0] != 200:
		return false
	uid = r[1].user_id
	_keep(r[1].id_token, r[1].refresh_token, float(r[1].expires_in))
	return true

func restore() -> bool:
	var f := ConfigFile.new()
	if f.load("user://auth.cfg") != OK:
		return false
	refresh_token = f.get_value("auth", "refresh", "")
	player_name = f.get_value("auth", "name", "Player")
	return await refresh()

func db(path: String, method: int = HTTPClient.METHOD_GET, value: Variant = null) -> Array:
	if Time.get_unix_time_from_system() > expires_at:
		await refresh()
	var url: String = str(cfg.database_url).trim_suffix("/") + "/" + path + ".json?auth=" + id_token
	var body := "" if method == HTTPClient.METHOD_GET else JSON.stringify(value)
	return await _call(url, method, body)

# ---- profile, friends, parties ----
var code := ""

func letters(n: int) -> String:
	var all := "ABCDEFGHJKLMNPQRSTUVWXYZ"
	var out := ""
	for i in n:
		out += all[randi() % all.length()]
	return out

func ok(r: Array) -> bool:
	return r[0] == 200

func ensure_profile() -> bool:
	var r = await db("users/" + uid)
	if not ok(r):
		return false
	if r[1] is Dictionary:
		code = str(r[1].get("code", ""))
	while code == "":
		var c := letters(6)
		if ok(await db("codes/" + c, HTTPClient.METHOD_PUT, uid)):
			code = c
		else:
			return false
	return ok(await db("users/" + uid, HTTPClient.METHOD_PATCH, {"name": player_name, "code": code, "t": {".sv": "timestamp"}}))

func add_friend(friend_code: String) -> String:
	var r = await db("codes/" + friend_code.strip_edges().to_upper())
	if not (r[1] is String) or r[1] == uid:
		return "Friend code not found"
	var fid: String = r[1]
	var them = await db("users/" + fid)
	var their_name := "Friend"
	if them[1] is Dictionary:
		their_name = str(them[1].get("name", "Friend"))
	await db("friends/" + uid + "/" + fid, HTTPClient.METHOD_PUT, their_name)
	await db("friends/" + fid + "/" + uid, HTTPClient.METHOD_PUT, player_name)
	return their_name + " added"
