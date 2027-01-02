extends TestCase

const Updater := preload("res://core/update/updater.gd")


func test_compare_versions_numerically() -> void:
	assert_eq(Updater.compare_versions("0.0.10", "0.0.9"), 1)
	assert_eq(Updater.compare_versions("v0.0.2", "0.0.2"), 0)
	assert_eq(Updater.compare_versions("0.1", "0.1.0"), 0)
	assert_eq(Updater.compare_versions("0.0.2", "1.0"), -1)
	assert_eq(Updater.compare_versions("1.2.3", "1.2"), 1)


func test_a_beta_comes_between_two_releases() -> void:
	var order := ["0.0.20", "0.0.21-beta.1", "0.0.21-beta.2", "0.0.21-beta.10", "0.0.21", "0.0.22-beta.1", "0.1.0"]
	for i in order.size():
		for j in order.size():
			assert_eq(Updater.compare_versions("v" + order[i], order[j]), signi(i - j), "%s, %s" % [order[i], order[j]])


## Bob, 2027-01-01: yesterday's answer offered beta 2 with beta 3 already out.
func test_an_offered_update_is_asked_about_again() -> void:
	var u: Node = Updater.new()
	u.current_version = "0.0.21-beta.1"
	u.last_check = 1000
	assert_true(not u.fresh_enough(1001.0), "nothing known yet")
	u.latest = {"version": "0.0.21-beta.2"}
	assert_true(not u.fresh_enough(1001.0), "a newer one may be out")
	u.latest = {"version": "0.0.21-beta.1"}
	assert_true(u.fresh_enough(1001.0), "up to date a moment ago")
	assert_true(not u.fresh_enough(1000.0 + 2 * 3600), "but not for a whole day")
	u.free()


## An answer that comes in once Install was pressed must not swap the release
## (and its checksum) under the download.
func test_a_late_answer_leaves_the_download_alone() -> void:
	var u: Node = Updater.new()
	u.current_version = "0.0.21"
	u.latest = {"version": "0.0.22", "sha256": "aa"}
	u._installing = true
	u._on_check_completed(HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(),
		JSON.stringify({"tag_name": "v0.0.23", "assets": []}).to_utf8_buffer())
	assert_eq(u.latest, {"version": "0.0.22", "sha256": "aa"})
	u.free()


func test_beta_channel_takes_the_newest_of_all() -> void:
	var rel := func(tag: String, mac := true, draft := false) -> Dictionary:
		return {"tag_name": tag, "draft": draft, "prerelease": tag.contains("-"),
			"assets": [{"name": "Groove-%s-%s" % [tag, "macos.zip" if mac else "windows-setup.exe"], "browser_download_url": "u", "size": 1}]}
	var list := [rel.call("v0.0.20"), rel.call("v0.0.21-beta.2"), rel.call("v0.0.21-beta.10"), rel.call("v0.0.19")]
	assert_eq(Updater.newest_release(list, "macOS").tag_name, "v0.0.21-beta.10")
	list.append_array([rel.call("v0.0.21"), rel.call("v0.0.22-beta.1", true, true), rel.call("v0.0.22-beta.2", false), rel.call("nightly"), "junk"])
	assert_eq(Updater.newest_release(list, "macOS").tag_name, "v0.0.21", "its release follows a beta; drafts, other systems and odd tags don't count")
	assert_eq(Updater.newest_release(list, "Windows").tag_name, "v0.0.22-beta.2")
	assert_eq(Updater.newest_release(list, "Linux").tag_name, "v0.0.22-beta.2", "no download for this system: the newest, for its page")
	assert_true(Updater.newest_release([], "macOS").is_empty())


func test_parse_release_picks_platform_asset_and_digest() -> void:
	var json := {
		"tag_name": "v0.0.3", "html_url": "https://github.com/bobbymarko/groove/releases/tag/v0.0.3",
		"body": "**Bold** and `code`\r\n\r\n## Install\r\n- step",
		"assets": [
			{"name": "Groove-0.0.3-windows-x86_64.zip", "browser_download_url": "https://x/win.zip", "size": 5, "digest": "sha256:ABC"},
			{"name": "Groove-0.0.3-macos.zip", "browser_download_url": "https://x/mac.zip", "size": 7, "digest": "sha256:def"},
		],
	}
	var mac := Updater.parse_release(json, "macOS")
	assert_eq(mac.version, "0.0.3")
	assert_eq(mac.asset_name, "Groove-0.0.3-macos.zip")
	assert_eq(mac.asset_url, "https://x/mac.zip")
	assert_eq(mac.asset_size, 7)
	assert_eq(mac.sha256, "def")
	assert_eq(mac.notes, "Bold and code\n\nInstall\n- step")
	# Windows takes the installer, never the zip: a release without one has nothing to install.
	assert_eq(Updater.parse_release(json, "Windows").asset_url, "")
	(json.assets as Array).append({"name": "Groove-0.0.3-windows-setup.exe", "browser_download_url": "https://x/setup.exe", "size": 9, "digest": "sha256:ABC"})
	var win := Updater.parse_release(json, "Windows")
	assert_eq(win.asset_name, "Groove-0.0.3-windows-setup.exe")
	assert_eq(win.asset_url, "https://x/setup.exe")
	assert_eq(win.sha256, "abc")
	assert_eq(Updater.parse_release(json, "macOS").asset_name, "Groove-0.0.3-macos.zip")
	var linux := Updater.parse_release(json, "Linux")
	assert_eq(linux.asset_url, "")


## The disk image is for people downloading by hand; the updater swaps the app from the zip.
func test_parse_release_on_macos_takes_the_zip_not_the_disk_image() -> void:
	var json := {"tag_name": "v0.0.12", "assets": [
		{"name": "Groove-0.0.12-macos.dmg", "browser_download_url": "https://x/mac.dmg", "size": 5},
		{"name": "Groove-0.0.12-macos.zip", "browser_download_url": "https://x/mac.zip", "size": 7},
	]}
	assert_eq(Updater.parse_release(json, "macOS").asset_url, "https://x/mac.zip")


func test_parse_release_without_digest_leaves_sha_empty() -> void:
	var json := {"tag_name": "v9", "assets": [{"name": "Groove-9-macos.zip", "browser_download_url": "u", "size": 1}]}
	assert_eq(Updater.parse_release(json, "macOS").sha256, "")
	assert_eq(Updater.parse_release(json, "macOS").version, "9")


func test_only_connection_and_server_trouble_is_retried() -> void:
	assert_true(Updater.worth_retrying(HTTPRequest.RESULT_CANT_CONNECT, 0))
	assert_true(Updater.worth_retrying(HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR, 0))
	assert_true(Updater.worth_retrying(HTTPRequest.RESULT_SUCCESS, 503))
	assert_false(Updater.worth_retrying(HTTPRequest.RESULT_SUCCESS, 404))
	assert_false(Updater.worth_retrying(HTTPRequest.RESULT_DOWNLOAD_FILE_WRITE_ERROR, 200))


## Only GitHub's own download, under a plain file name and with a checksum, is one to fetch and run.
func test_only_a_proper_github_download_is_installed() -> void:
	var good := {"asset_name": "Groove-0.0.3-windows-setup.exe", "asset_url": "https://github.com/bobbymarko/groove/releases/download/v0.0.3/Groove-0.0.3-windows-setup.exe", "sha256": "abc"}
	assert_eq(Updater.asset_blocker(good), "")
	for change: Dictionary in [{"asset_url": "https://example.com/setup.exe"}, {"asset_url": "http://github.com/x/setup.exe"},
			{"asset_url": "https://github.com.example.com/setup.exe"}, {"asset_name": "../../Startup/setup.exe"},
			{"asset_name": "..\\setup.exe"}, {"asset_name": ""}, {"asset_name": "setup.bat"}, {"sha256": ""}]:
		var bad := good.duplicate()
		bad.merge(change, true)
		assert_true(Updater.asset_blocker(bad) != "", str(change))
	assert_eq(Updater.asset_blocker({}) != "", true)
