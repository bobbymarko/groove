class_name StravaConnector
extends Connector
## Strava: OAuth 2 authorization-code flow through the system browser with a
## loopback redirect, token refresh, and FIT upload with a processing poll.
## Needs the user's own Strava API application (client id + secret); the app's
## "Authorization Callback Domain" must be "localhost". Photos cannot be
## attached through the public API (partner apps only).

signal auth_state_changed(connected: bool, message: String)

const AUTH_URL := "https://www.strava.com/oauth/authorize"
const TOKEN_URL := "https://www.strava.com/oauth/token"
const API := "https://www.strava.com/api/v3"
const SCOPE := "read,activity:write"
const PORTS := [8734, 8735, 8736, 8737]
const POLL_SECONDS := 2.0
const POLL_LIMIT := 20
const LISTEN_SECONDS := 300.0    ## for the browser to come back from Strava, before the port is given up
const REQUEST_SECONDS := 2.0     ## for a connection to the port to say what it wants

var client_id := ""
var client_secret := ""
var access_token := ""
var refresh_token := ""
var expires_at := 0
var athlete_name := ""

var _http: HTTPRequest
var _mode := ""              # "token" | "refresh" | "upload" | "poll" | "test"
var _server: TCPServer
var _redirect_uri := ""
var _pending_upload: Dictionary = {}
var _poll_id := ""
var _polls := 0
var _poll_timer: Timer
var _after_refresh: Callable
var _refresh_for := ""       # "upload" | "test": who waits on the token refresh under way
var _state := ""             # sent with the consent request; only a redirect that brings it back is Strava's answer
var _listen_for := 0.0
var _callers: Array[Dictionary] = []   # {peer, text, age}: connections to the redirect port still asking


func _ready() -> void:
	_http = HTTPRequest.new()
	_http.timeout = 60.0
	_http.request_completed.connect(_on_completed)
	add_child(_http)
	_poll_timer = Timer.new()
	_poll_timer.one_shot = true
	_poll_timer.timeout.connect(_poll_upload)
	add_child(_poll_timer)


func id() -> String:
	return "strava"


func display_name() -> String:
	return "Strava"


func has_app() -> bool:
	return client_id.strip_edges() != "" and client_secret.strip_edges() != ""


func is_configured() -> bool:
	return has_app() and refresh_token != ""


# --- OAuth --------------------------------------------------------------------

## Open the browser for consent and wait for the redirect on a loopback port.
func connect_account() -> void:
	if not has_app():
		auth_state_changed.emit(false, "Enter your Strava client ID and secret first")
		return
	_stop_listening()
	_server = TCPServer.new()
	var bound := -1
	for p in PORTS:
		if _server.listen(p, "127.0.0.1") == OK:
			bound = p
			break
	if bound < 0:
		_server = null
		auth_state_changed.emit(false, "Could not open a local port for the Strava redirect")
		return
	_redirect_uri = "http://localhost:%d/exchange_token" % bound
	_state = Crypto.new().generate_random_bytes(16).hex_encode()
	_listen_for = 0.0
	OS.shell_open(auth_url(client_id, _redirect_uri, _state))
	auth_state_changed.emit(false, "Waiting for you to authorize Groove in the browser…")


static func auth_url(app_id: String, redirect_uri: String, state: String) -> String:
	return "%s?client_id=%s&response_type=code&redirect_uri=%s&approval_prompt=force&scope=%s&state=%s" % [
		AUTH_URL, app_id.strip_edges().uri_encode(), redirect_uri.uri_encode(), SCOPE.uri_encode(), state.uri_encode()]


func disconnect_account() -> void:
	access_token = ""
	refresh_token = ""
	expires_at = 0
	athlete_name = ""
	auth_state_changed.emit(false, "Disconnected")


## The redirect port, while a consent is awaited. Connections are read a frame
## at a time (never waited on), and only Strava's answer to this try ends the
## wait: a browser's early empty connection or its favicon request used to be
## taken for the answer, and the real one then found the port shut.
func _process(delta: float) -> void:
	if _server == null:
		return
	_listen_for += delta
	if _listen_for > LISTEN_SECONDS:
		_stop_listening()
		auth_state_changed.emit(false, "Strava did not answer in time. Try connecting again")
		return
	while _server.is_connection_available() and _callers.size() < 16:
		_callers.append({"peer": _server.take_connection(), "text": "", "age": 0.0})
	for c: Dictionary in _callers.duplicate():
		var peer: StreamPeerTCP = c.peer
		peer.poll()
		c.age += delta
		var open := peer.get_status() == StreamPeerTCP.STATUS_CONNECTED
		var waiting := peer.get_available_bytes() if open else 0
		if waiting > 0:
			c.text += peer.get_utf8_string(waiting)
		var line_end: int = c.text.find("\r\n")
		if line_end < 0:
			if not open or c.age > REQUEST_SECONDS or c.text.length() > 8192:
				peer.disconnect_from_host()
				_callers.erase(c)
			continue
		_callers.erase(c)
		var answer := read_redirect(c.text.left(line_end), _state)
		match str(answer.kind):
			"code":
				_reply(peer, "200 OK", "Groove is connected to Strava.")
				_stop_listening()
				if not _start("token", TOKEN_URL, PackedStringArray(["Content-Type: application/x-www-form-urlencoded"]), HTTPClient.METHOD_POST,
						"client_id=%s&client_secret=%s&code=%s&grant_type=authorization_code" % [client_id.strip_edges().uri_encode(), client_secret.strip_edges().uri_encode(), str(answer.code).uri_encode()]):
					auth_state_changed.emit(false, "Token exchange failed: Strava is busy, try again")
				return
			"denied":
				_reply(peer, "200 OK", "Strava did not return a code.")
				_stop_listening()
				auth_state_changed.emit(false, "Authorization was cancelled or denied")
				return
			_:
				_reply(peer, "404 Not Found", "Nothing here.")


## What a request line on the redirect port is: {kind: "code", code}, {kind: "denied"}
## (Strava's answer, without a code), or {kind: "other"} for anything that is not
## Strava's answer to this try. Without the state we sent it is not ours: any page
## open in the browser can ask this port for anything, with a code of its own.
static func read_redirect(request_line: String, state: String) -> Dictionary:
	if state == "" or not request_line.begins_with("GET /exchange_token?") or _query_param(request_line, "state") != state:
		return {"kind": "other"}
	var code := _query_param(request_line, "code")
	return {"kind": "code", "code": code} if code != "" else {"kind": "denied"}


func _reply(peer: StreamPeerTCP, status_line: String, headline: String) -> void:
	var body := "<html><body style='font-family:sans-serif;background:#12151f;color:#eee;text-align:center;padding-top:20vh'><h2>%s</h2><p>You can close this tab and return to Groove.</p></body></html>" % headline
	peer.put_data(("HTTP/1.1 %s\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: %d\r\nConnection: close\r\n\r\n" % [status_line, body.to_utf8_buffer().size()]).to_utf8_buffer())
	peer.put_data(body.to_utf8_buffer())
	peer.disconnect_from_host()


func _stop_listening() -> void:
	for c: Dictionary in _callers:
		(c.peer as StreamPeerTCP).disconnect_from_host()
	_callers.clear()
	if _server != null:
		_server.stop()
	_server = null
	_state = ""


## Start a request and note what its answer will be. False when it could not
## start (one is under way, or the engine said no): nothing has changed then,
## and no answer will come, so the caller must say so to whoever is waiting.
func _start(mode: String, url: String, headers: PackedStringArray, method := HTTPClient.METHOD_GET, body := "") -> bool:
	if _http.request(url, headers, method, body) != OK:
		return false
	_mode = mode
	return true


static func _query_param(request_line: String, key: String) -> String:
	var q := request_line.find("?")
	var sp := request_line.find(" HTTP/")
	if q < 0 or sp < 0 or sp < q:
		return ""
	for pair in request_line.substr(q + 1, sp - q - 1).split("&"):
		var kv := pair.split("=", true, 1)
		if kv.size() == 2 and kv[0] == key:
			return kv[1].uri_decode()
	return ""


## Refresh if the access token is within a minute of expiring, then run `then`.
## `who` ("upload" or "test") is told if the refresh cannot start or fails.
func _with_token(then: Callable, who := "upload") -> void:
	if access_token != "" and expires_at - 60 > int(Time.get_unix_time_from_system()):
		then.call()
		return
	if not _start("refresh", TOKEN_URL, PackedStringArray(["Content-Type: application/x-www-form-urlencoded"]), HTTPClient.METHOD_POST,
			"client_id=%s&client_secret=%s&grant_type=refresh_token&refresh_token=%s" % [client_id.strip_edges().uri_encode(), client_secret.strip_edges().uri_encode(), refresh_token.uri_encode()]):
		_tell(who, "Strava is busy, try again")
		return
	_after_refresh = then
	_refresh_for = who


func _tell(who: String, problem: String) -> void:
	if who == "test":
		test_finished.emit(false, problem)
	else:
		upload_finished.emit(false, problem, "")


# --- Upload --------------------------------------------------------------------

func upload_fit(fit_path: String, activity_name: String, description: String) -> void:
	if not is_configured():
		upload_finished.emit(false, "Strava is not connected", "")
		return
	var f := FileAccess.open(fit_path, FileAccess.READ)
	if f == null:
		upload_finished.emit(false, "cannot read %s" % fit_path, "")
		return
	_pending_upload = {"bytes": f.get_buffer(f.get_length()), "file": fit_path.get_file(), "name": activity_name, "description": description}
	_with_token(_send_upload)


func _send_upload() -> void:
	var body := Multipart.build({
		"data_type": "fit", "name": _pending_upload.name, "description": _pending_upload.description,
		"trainer": "1", "external_id": _pending_upload.file,
	}, "file", _pending_upload.file, _pending_upload.bytes)
	var err := _http.request_raw(API + "/uploads", PackedStringArray(["Authorization: Bearer " + access_token, Multipart.content_type()]), HTTPClient.METHOD_POST, body)
	if err != OK:
		upload_finished.emit(false, "request failed: %s" % error_string(err), "")
		return
	_mode = "upload"


func _poll_upload() -> void:
	if not _start("poll", API + "/uploads/" + _poll_id, PackedStringArray(["Authorization: Bearer " + access_token])):
		_poll_again()                # the line is in use (a Test, say): ask a little later


## The file is with Strava already: a poll that could not be made, or got no
## answer, is asked again rather than failing the job, which would send the
## ride a second time.
func _poll_again() -> void:
	_polls += 1
	if _polls >= POLL_LIMIT:
		upload_finished.emit(true, "Uploaded; Strava is still processing it", "")
		return
	_poll_timer.start(POLL_SECONDS)


func test_connection() -> void:
	if not is_configured():
		test_finished.emit(false, "Not connected")
		return
	_with_token(func() -> void:
		if not _start("test", API + "/athlete", PackedStringArray(["Authorization: Bearer " + access_token])):
			test_finished.emit(false, "Strava is busy, try again"), "test")


# --- Responses -------------------------------------------------------------------

func _on_completed(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var text := body.get_string_from_utf8()
	var json: Variant = JSON.parse_string(text)
	var ok := result == HTTPRequest.RESULT_SUCCESS and code >= 200 and code < 300
	var err_msg := ""
	if not ok:
		err_msg = "network error (%d)" % result if result != HTTPRequest.RESULT_SUCCESS else "Strava returned %d: %s" % [code, (str(json.get("message", text)) if json is Dictionary else text).left(200)]
	# As it was when the answer came: what the handlers below set off (a queued
	# upload, on news of a token) may start the next request and change _mode.
	var mode := _mode
	match mode:
		"token", "refresh":
			if not ok or not (json is Dictionary):
				if mode == "token":
					auth_state_changed.emit(false, "Token exchange failed: " + err_msg)
				else:
					_after_refresh = Callable()
					_tell(_refresh_for, "Strava token refresh failed: " + err_msg)
				return
			access_token = str(json.get("access_token", ""))
			refresh_token = str(json.get("refresh_token", refresh_token))
			expires_at = int(json.get("expires_at", 0))
			if json.has("athlete"):
				athlete_name = "%s %s" % [str(json.athlete.get("firstname", "")), str(json.athlete.get("lastname", ""))]
			auth_state_changed.emit(true, "Connected as %s" % athlete_name if athlete_name.strip_edges() != "" else "Connected")
			if mode == "refresh" and _after_refresh.is_valid():
				var cb := _after_refresh
				_after_refresh = Callable()
				cb.call()
		"upload":
			if not ok or not (json is Dictionary):
				upload_finished.emit(false, err_msg, "")
				return
			if json.get("error") != null:
				upload_finished.emit(false, "Strava: %s" % str(json.error), "")
				return
			_poll_id = str(json.get("id_str", str(json.get("id", ""))))
			_polls = 0
			_poll_timer.start(POLL_SECONDS)
		"poll":
			if result != HTTPRequest.RESULT_SUCCESS or code >= 500 or code == 429:
				_poll_again()
				return
			if not ok or not (json is Dictionary):
				upload_finished.emit(false, err_msg, "")
				return
			if json.get("error") != null:
				upload_finished.emit(false, "Strava: %s" % str(json.error), "")
				return
			if json.get("activity_id") != null:
				upload_finished.emit(true, "Posted to Strava", str(json.activity_id))
				return
			_polls += 1
			if _polls >= POLL_LIMIT:
				upload_finished.emit(true, "Uploaded; Strava is still processing it", "")
				return
			_poll_timer.start(POLL_SECONDS)
		"test":
			if ok and json is Dictionary:
				athlete_name = "%s %s" % [str(json.get("firstname", "")), str(json.get("lastname", ""))]
				test_finished.emit(true, "Connected as %s" % athlete_name)
			else:
				test_finished.emit(false, err_msg)
