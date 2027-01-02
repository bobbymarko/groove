extends Node
## Autoload "Updates". Knows the running version, asks GitHub for the latest
## release (at most once an hour), and can download it, verify it and put it in
## place (R36): on macOS by swapping the app bundle and relaunching, on Windows
## by running the release's installer quietly once Groove has quit (it waits
## for Groove.exe to be free, replaces it and starts the new one; see
## tools/windows-installer.nsi).
##
## Two channels. Everyone gets releases: GitHub's "latest", which is never a
## pre-release. With `beta` on it is the newest of all, betas ("0.0.21-beta.1",
## GitHub pre-releases) and releases alike, so a beta leads on to its release.

signal checked(available: bool, message: String)
signal progress(step: String, fraction: float)   ## fraction < 0: indeterminate
signal failed(message: String)

const REPO := "bobbymarko/groove"
const API_URL := "https://api.github.com/repos/%s/releases/latest"
const BETA_API_URL := "https://api.github.com/repos/%s/releases?per_page=20"
const CACHE_PATH := "user://updates.cfg"
const UPDATES_DIR := "user://updates"
const CHECK_EVERY := 3600
const PREVIOUS_BUNDLE := "Groove.previous.app"
const CHECK_TRIES := 3
const DOWNLOAD_TRIES := 4
const STALL_AFTER := 20.0        ## s without a new byte: give this try up

var current_version := ""
var latest: Dictionary = {}     ## {version, url, notes, asset_name, asset_url, asset_size, sha256}
var beta := false               ## set with set_beta
var last_check := 0
var last_error := ""

var _http: HTTPRequest
var _download: HTTPRequest
var _checking := false
var _installing := false
var _check_try := 0
var _asked := 0                ## requests sent so far: a retry that waited knows if another came after it
var _try := 0
var _got_bytes := 0              ## downloaded so far this try, and how long since that last grew
var _quiet_for := 0.0
var _zip_path := ""              ## the download (a zip on macOS, the installer on Windows)
var _menu_asked := false         ## the menu's check is out: its answer opens the sheet, once


func _ready() -> void:
	current_version = str(ProjectSettings.get_setting("application/config/version", ""))
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("version="):
			current_version = arg.trim_prefix("version=")   # dev: pretend to be older
	beta = is_beta(current_version)      # a beta downloaded by hand goes on getting them, until switched off
	_load_cache()
	if DisplayServer.get_name() == "headless":
		return
	_http = HTTPRequest.new()
	_http.timeout = 20.0
	_http.request_completed.connect(_on_check_completed)
	add_child(_http)
	_download = HTTPRequest.new()
	# No time limit: it would be on the whole download, and a slow line that is
	# still delivering must not be cut at ten minutes, every time. A dead one is
	# caught by STALL_AFTER in _process.
	_download.timeout = 0.0
	# Not on a thread: a threaded request to GitHub often fails to connect within
	# milliseconds (Godot 4.7.2). A large chunk a frame keeps the speed.
	_download.download_chunk_size = 1 << 20
	_download.request_completed.connect(_on_download_completed)
	add_child(_download)
	_cleanup_previous()
	_add_menu_item()
	# Dev: `-- update=install` runs the whole update unattended once the check says one exists.
	if OS.get_cmdline_user_args().has("update=install"):
		checked.connect(func(available: bool, msg: String) -> void:
			print("[updates] check: %s (%s)" % [msg, "installing" if available else "nothing to do"])
			if available:
				install(), CONNECT_ONE_SHOT)
		var last := [""]
		progress.connect(func(step: String, f: float) -> void:
			var line := "%s %s" % [step, ("%d%%" % (int(f * 100.0) / 10 * 10)) if f >= 0.0 else ""]
			if line != last[0]:
				last[0] = line
				print("[updates] ", line))
		failed.connect(func(m: String) -> void: print("[updates] FAILED: ", m))
	check.call_deferred()


func _process(delta: float) -> void:
	if _installing and _download.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
		var bytes := _download.get_downloaded_bytes()
		var grew := bytes != _got_bytes
		_quiet_for = 0.0 if grew else _quiet_for + minf(delta, 0.5)
		_got_bytes = bytes
		if _quiet_for > STALL_AFTER:
			_download.cancel_request()
			_retry_or_fail("Download stalled")
			return
		var total := maxi(_download.get_body_size(), int(latest.get("asset_size", 0)))
		if total > 0 and grew:       # (said when it moves, not every frame)
			progress.emit("Downloading", float(bytes) / float(total))


## macOS app menu: "Check for Updates…" under "About Groove", as Mac apps do.
func _add_menu_item() -> void:
	if not NativeMenu.has_system_menu(NativeMenu.APPLICATION_MENU_ID):
		return
	NativeMenu.add_item(NativeMenu.get_system_menu(NativeMenu.APPLICATION_MENU_ID),
		"Check for Updates…", _on_menu_check, Callable(), null, KEY_NONE, 1)


## Ask GitHub now, then show the Update sheet on the home screen. Mid-ride the
## answer only feeds the home footer, so the workout is never interrupted.
func _on_menu_check(_tag: Variant = null) -> void:
	if not _menu_asked:              # picked again while the answer is on its way: still one sheet
		_menu_asked = true
		checked.connect(func(_available: bool, _msg: String) -> void:
			_menu_asked = false
			var screen := get_tree().current_scene
			if screen and screen.has_method("open_update"):
				screen.call("open_update"), CONNECT_ONE_SHOT)
	check(true)


# --- checking -------------------------------------------------------------------

## Get betas too, or only releases. Asks GitHub again, as the answer may differ.
## Switched off on a beta, that beta stays until a release newer than it.
func set_beta(on: bool) -> void:
	if on == beta:
		return
	beta = on
	latest = {}
	last_check = 0
	_save_cache(true)
	if _checking:
		_http.cancel_request()       # the answer on its way is for the other channel
		_checking = false
	check(true)


func update_available() -> bool:
	return not latest.is_empty() and compare_versions(str(latest.version), current_version) > 0


## Whether the last answer will do for now. One that offers an update never does:
## a newer one may be out, and the rider would install the one before it first.
func fresh_enough(now: float) -> bool:
	return not latest.is_empty() and not update_available() and now - last_check < CHECK_EVERY


## Ask GitHub, unless a fresh answer is cached. `force` skips the cache.
func check(force := false) -> void:
	if _http == null or _checking or _installing:
		return
	if not force and fresh_enough(Time.get_unix_time_from_system()):
		checked.emit(update_available(), _status_text())
		return
	_checking = true
	_check_try = 0
	_ask()


func _ask() -> void:
	_check_try += 1
	_asked += 1
	var headers := PackedStringArray(["Accept: application/vnd.github+json", "User-Agent: Groove/" + current_version])
	var err := _http.request((BETA_API_URL if beta else API_URL) % REPO, headers)
	if err != OK:
		_checking = false
		last_error = "request failed: %s" % error_string(err)
		checked.emit(false, "Could not check for updates")


func _on_check_completed(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if worth_retrying(result, code) and _check_try < CHECK_TRIES:
		print("[updates] check failed (%d, HTTP %d), trying again" % [result, code])
		var asked := _asked
		await get_tree().create_timer(float(_check_try)).timeout
		if asked == _asked:          # else switching channel has asked anew meanwhile
			_ask()
		return
	_checking = false
	if _installing:                  # `latest` is the one being downloaded, and its checksum: leave it be
		checked.emit(update_available(), _status_text())
		return
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		last_error = "GitHub answered %d (%d)" % [code, result]
		checked.emit(update_available(), "Could not check for updates")
		return
	var json: Variant = JSON.parse_string(body.get_string_from_utf8())
	if beta and json is Array:
		json = newest_release(json, OS.get_name())
	if not (json is Dictionary) or (json as Dictionary).is_empty():
		last_error = "unexpected answer"
		checked.emit(update_available(), "Could not check for updates")
		return
	latest = parse_release(json, OS.get_name())
	last_check = int(Time.get_unix_time_from_system())
	last_error = ""
	_save_cache()
	checked.emit(update_available(), _status_text())


func _status_text() -> String:
	if latest.is_empty():
		return "Could not check for updates"
	return ("Groove %s is available" % latest.version) if update_available() else "Up to date"


## The newest release with a download for `platform` in GitHub's list, betas and all.
## With none for it, the newest there is: its page can still be opened. {} for an empty list.
static func newest_release(list: Array, platform: String) -> Dictionary:
	var best := {}
	var best_fits := false
	for r in list:
		if not (r is Dictionary) or r.get("draft", false) or not is_version(str(r.get("tag_name", ""))):
			continue
		var fits: bool = parse_release(r, platform).asset_url != ""       # a beta may be for some systems only
		if best_fits and not fits:
			continue
		if best.is_empty() or (fits and not best_fits) or compare_versions(str(r.tag_name), str(best.tag_name)) > 0:
			best = r
			best_fits = fits
	return best


static func is_version(tag: String) -> bool:
	return RegEx.create_from_string("^v?\\d+(\\.\\d+)*(-[a-z]+(\\.\\d+)*)?$").search(tag) != null


static func is_beta(version: String) -> bool:
	return version.contains("-")


## The parts of a GitHub release the app needs, with the asset for `platform`
## ("macOS": the zip, "Windows": the installer, ...). Sha256 comes from
## GitHub's asset digest.
static func parse_release(json: Dictionary, platform: String) -> Dictionary:
	var out := {
		"version": str(json.get("tag_name", "")).trim_prefix("v"),
		"url": str(json.get("html_url", "")),
		"notes": notes_to_text(str(json.get("body", ""))),
		"asset_name": "", "asset_url": "", "asset_size": 0, "sha256": "",
	}
	var want := "macos" if platform == "macOS" else ("windows" if platform == "Windows" else "linux")
	var ending := "-setup.exe" if platform == "Windows" else ".zip"
	for a in json.get("assets", []):
		if not (a is Dictionary):
			continue
		var name := str(a.get("name", ""))
		if name.to_lower().contains(want) and name.to_lower().ends_with(ending):
			out.asset_name = name
			out.asset_url = str(a.get("browser_download_url", ""))
			out.asset_size = int(a.get("size", 0))
			var digest := str(a.get("digest", ""))
			if digest.begins_with("sha256:"):
				out.sha256 = digest.trim_prefix("sha256:").to_lower()
			break
	return out


## Release notes are Markdown; the sheet shows plain text.
static func notes_to_text(md: String) -> String:
	var out := md.replace("\r\n", "\n").replace("**", "").replace("`", "")
	var lines: Array[String] = []
	for line in out.split("\n"):
		var l := line.strip_edges()
		if l.begins_with("#"):
			l = l.lstrip("#").strip_edges()
		lines.append(l)
	return "\n".join(lines).strip_edges()


## -1, 0 or 1 comparing dotted versions numerically ("0.0.10" > "0.0.9"). A beta
## comes before its release ("0.0.21-beta.2" < "0.0.21") and after the one before.
static func compare_versions(a: String, b: String) -> int:
	var base := _compare_dotted(a.trim_prefix("v").get_slice("-", 0), b.trim_prefix("v").get_slice("-", 0))
	if base != 0 or is_beta(a) != is_beta(b):
		return base if base != 0 else (-1 if is_beta(a) else 1)
	if not is_beta(a):
		return 0
	return _compare_dotted(a.get_slice("-", 1).trim_prefix("beta."), b.get_slice("-", 1).trim_prefix("beta."))


static func _compare_dotted(a: String, b: String) -> int:
	var pa := a.split(".")
	var pb := b.split(".")
	for i in maxi(pa.size(), pb.size()):
		var x := int(pa[i]) if i < pa.size() else 0
		var y := int(pb[i]) if i < pb.size() else 0
		if x != y:
			return 1 if x > y else -1
	return 0


# --- installing -------------------------------------------------------------------

## Path of the running .app bundle, or "" when not running from one.
func bundle_path() -> String:
	if OS.get_name() != "macOS":
		return ""
	var exe := OS.get_executable_path()          # .../Groove.app/Contents/MacOS/Groove
	var bundle := exe.get_base_dir().get_base_dir().get_base_dir()
	return bundle if bundle.ends_with(".app") else ""


## Why an in-app install is not possible, or "" when it is.
func install_blocker() -> String:
	if OS.get_name() == "Windows":
		if latest.is_empty() or str(latest.asset_url) == "":
			return "No Windows installer in this release"
		if OS.get_executable_path().get_file().to_lower() != "groove.exe":
			return "Development build: install the release by hand"
		return asset_blocker(latest)
	if OS.get_name() != "macOS":
		return "In-app updates are macOS and Windows only for now"
	if latest.is_empty() or str(latest.asset_url) == "":
		return "No macOS download in this release"
	var bundle := bundle_path()
	if bundle.get_file() != "Groove.app":
		return "Development build: install the release by hand"
	if bundle.contains("/AppTranslocation/"):
		return "Move Groove to Applications first, then update"
	var probe := bundle.get_base_dir().path_join(".groove-write-test")
	var f := FileAccess.open(probe, FileAccess.WRITE)
	if f == null:
		return "No permission to replace %s" % bundle
	f.close()
	DirAccess.remove_absolute(probe)
	return asset_blocker(latest)


## Why a release's download is not one to fetch and run, or "". Its address and
## name are GitHub's word, kept in a file between runs: only a download from
## GitHub itself, under a plain file name, is taken. One with no checksum could
## only fail once it had all arrived.
static func asset_blocker(l: Dictionary) -> String:
	var name := str(l.get("asset_name", ""))
	var plain := name != "" and name == name.get_file() and name.is_valid_filename() \
		and (name.to_lower().ends_with(".exe") or name.to_lower().ends_with(".zip"))
	if not plain or not str(l.get("asset_url", "")).begins_with("https://github.com/"):
		return "This release's download does not look right: get it from GitHub"
	if str(l.get("sha256", "")) == "":
		return "GitHub gave no checksum for this download: get it from GitHub"
	return ""


func can_install() -> bool:
	return install_blocker() == ""


## Download, verify, unpack, swap the bundle, relaunch. Progress and failure
## arrive as signals; success ends in the app quitting.
func install() -> void:
	if _installing or not can_install():
		failed.emit(install_blocker() if not can_install() else "Already updating")
		return
	_installing = true
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(UPDATES_DIR))
	_zip_path = UPDATES_DIR.path_join(str(latest.asset_name))
	_try = 0
	_start_download()


func _start_download() -> void:
	_try += 1
	_got_bytes = 0
	_quiet_for = 0.0
	DirAccess.remove_absolute(_zip_path)
	_download.download_file = _zip_path
	progress.emit("Downloading", 0.0)
	var err := _download.request(str(latest.asset_url), PackedStringArray(["User-Agent: Groove/" + current_version]))
	if err != OK:
		_retry_or_fail("Download could not start: %s" % error_string(err))


## Whether a download that ended this way may go better on another try: the
## connection failed or broke, or the server had trouble (not a missing file, a
## full disk or the like).
static func worth_retrying(result: int, code: int) -> bool:
	if result == HTTPRequest.RESULT_SUCCESS:
		return code >= 500 or code == 429
	return result in [HTTPRequest.RESULT_CHUNKED_BODY_SIZE_MISMATCH, HTTPRequest.RESULT_CANT_CONNECT, HTTPRequest.RESULT_CANT_RESOLVE,
			HTTPRequest.RESULT_CONNECTION_ERROR, HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR, HTTPRequest.RESULT_NO_RESPONSE]


func _retry_or_fail(message: String) -> void:
	if _try >= DOWNLOAD_TRIES:
		_fail(message)
		return
	print("[updates] %s, trying again (%d of %d)" % [message, _try + 1, DOWNLOAD_TRIES])
	await get_tree().create_timer(float(_try)).timeout
	_start_download()


func _on_download_completed(result: int, code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	if not _installing:
		return
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		var message := "Download failed (%d, HTTP %d)" % [result, code]
		if worth_retrying(result, code):
			_retry_or_fail(message)
		else:
			_fail(message)
		return
	progress.emit("Verifying", -1.0)
	await get_tree().process_frame
	var zip_abs := ProjectSettings.globalize_path(_zip_path)
	var want := str(latest.sha256)
	if want == "":
		_fail("GitHub gave no checksum for the download")
		return
	if FileAccess.get_sha256(zip_abs) != want:
		_fail("The download did not match its checksum")
		return
	if OS.get_name() == "Windows":
		_run_installer(zip_abs)
		return
	progress.emit("Unpacking", -1.0)
	await get_tree().process_frame
	var unpack_abs := ProjectSettings.globalize_path(UPDATES_DIR.path_join("unpacked"))
	OS.execute("/bin/rm", ["-rf", unpack_abs])
	DirAccess.make_dir_recursive_absolute(unpack_abs)
	var out := []
	if OS.execute("/usr/bin/ditto", ["-x", "-k", zip_abs, unpack_abs], out, true) != 0:
		_fail("Could not unpack the download: %s" % "".join(out).strip_edges().left(200))
		return
	var fresh := unpack_abs.path_join("Groove.app")
	if not FileAccess.file_exists(fresh.path_join("Contents/MacOS/Groove")):
		_fail("The download did not contain Groove.app")
		return
	progress.emit("Installing", -1.0)
	await get_tree().process_frame
	var bundle := bundle_path()
	var previous := bundle.get_base_dir().path_join(PREVIOUS_BUNDLE)
	OS.execute("/bin/rm", ["-rf", previous])
	if OS.execute("/bin/mv", [bundle, previous]) != 0:
		_fail("Could not move the current Groove aside")
		return
	if OS.execute("/bin/mv", [fresh, bundle]) != 0:
		OS.execute("/bin/mv", [previous, bundle])   # put the old one back
		_fail("Could not move the new Groove into place")
		return
	DirAccess.remove_absolute(_zip_path)
	progress.emit("Restarting", -1.0)
	await get_tree().create_timer(0.6).timeout
	OS.create_process("/usr/bin/open", ["-n", bundle])
	get_tree().quit()


## Windows: start the installer, quiet, and quit so it can replace Groove.exe;
## it installs where the last install went (its own registry note) and starts
## the new Groove when done.
func _run_installer(setup: String) -> void:
	progress.emit("Restarting", -1.0)
	await get_tree().create_timer(0.6).timeout
	if OS.create_process(setup, ["/S", "/RELAUNCH"]) <= 0:
		_fail("Could not start the installer")
		return
	get_tree().quit()


func _fail(message: String) -> void:
	_installing = false
	last_error = message
	failed.emit(message)


## After a successful update the old bundle sits beside us; remove it once we
## are running, and clear the download folder.
func _cleanup_previous() -> void:
	var bundle := bundle_path()
	if bundle.get_file() == "Groove.app":
		var previous := bundle.get_base_dir().path_join(PREVIOUS_BUNDLE)
		if DirAccess.dir_exists_absolute(previous):
			OS.execute("/bin/rm", ["-rf", previous])
	var unpacked := ProjectSettings.globalize_path(UPDATES_DIR.path_join("unpacked"))
	if DirAccess.dir_exists_absolute(unpacked) and OS.get_name() == "macOS":
		OS.execute("/bin/rm", ["-rf", unpacked])
	# The last update's installer (it may still be closing: then next time).
	if not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(UPDATES_DIR)):
		return                       # never updated from inside the game: listing a missing folder is an error
	for f in DirAccess.get_files_at(UPDATES_DIR):
		if f.ends_with(".exe") or f.ends_with(".zip"):     # (or a macOS download that failed part-way)
			DirAccess.remove_absolute(UPDATES_DIR.path_join(f))


# --- cache ------------------------------------------------------------------------

func _load_cache() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(CACHE_PATH) != OK:
		return
	beta = bool(cfg.get_value("updates", "beta", beta))
	last_check = int(cfg.get_value("updates", "last_check", 0))
	var parsed: Variant = JSON.parse_string(str(cfg.get_value("updates", "latest", "")))
	if parsed is Dictionary:
		latest = parsed


func _save_cache(chose_channel := false) -> void:
	var cfg := ConfigFile.new()
	cfg.load(CACHE_PATH)             # keeps whether betas were ever chosen
	cfg.set_value("updates", "last_check", last_check)
	if chose_channel:
		cfg.set_value("updates", "beta", beta)
	cfg.set_value("updates", "latest", JSON.stringify(latest))
	cfg.save(CACHE_PATH)
