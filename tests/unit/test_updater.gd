extends TestCase

const Updater := preload("res://core/update/updater.gd")


func test_compare_versions_numerically() -> void:
	assert_eq(Updater.compare_versions("0.0.10", "0.0.9"), 1)
	assert_eq(Updater.compare_versions("v0.0.2", "0.0.2"), 0)
	assert_eq(Updater.compare_versions("0.1", "0.1.0"), 0)
	assert_eq(Updater.compare_versions("0.0.2", "1.0"), -1)
	assert_eq(Updater.compare_versions("1.2.3", "1.2"), 1)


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
