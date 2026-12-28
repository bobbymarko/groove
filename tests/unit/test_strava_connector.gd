extends TestCase


func test_query_param_from_request_line() -> void:
	var line := "GET /exchange_token?state=&code=abc123&scope=read,activity:write HTTP/1.1\r\nHost: localhost:8734\r\n"
	assert_eq(StravaConnector._query_param(line, "code"), "abc123")
	assert_eq(StravaConnector._query_param(line, "scope"), "read,activity:write")
	assert_eq(StravaConnector._query_param(line, "missing"), "")
	assert_eq(StravaConnector._query_param("GET /exchange_token?error=access_denied HTTP/1.1", "code"), "")


func test_configured_requires_app_and_refresh_token() -> void:
	var s := StravaConnector.new()
	assert_true(not s.is_configured())
	s.client_id = "1"
	s.client_secret = "x"
	assert_true(s.has_app())
	assert_true(not s.is_configured())
	s.refresh_token = "r"
	assert_true(s.is_configured())
	s.free()


func test_multipart_fields_and_file() -> void:
	var body := Multipart.build({"data_type": "fit", "trainer": "1"}, "file", "ride.fit", PackedByteArray([9, 8, 7]))
	var text := body.get_string_from_utf8()
	assert_true(text.contains("name=\"data_type\"\r\n\r\nfit\r\n"))
	assert_true(text.contains("name=\"trainer\"\r\n\r\n1\r\n"))
	assert_true(text.contains("name=\"file\"; filename=\"ride.fit\""))
	assert_true(text.ends_with("--%s--\r\n" % Multipart.BOUNDARY))
	var payload_start := text.find("application/octet-stream\r\n\r\n") + "application/octet-stream\r\n\r\n".length()
	assert_eq(body[payload_start], 9)
	assert_eq(body[payload_start + 2], 7)


## Only Strava's answer to this try ends the wait on the redirect port: a browser's
## favicon request or a page guessing at the port (no state, or the wrong one) is not it.
func test_redirect_needs_our_state() -> void:
	var ours := "GET /exchange_token?state=5f2a&code=abc123&scope=read,activity:write HTTP/1.1"
	assert_eq(StravaConnector.read_redirect(ours, "5f2a"), {"kind": "code", "code": "abc123"})
	assert_eq(StravaConnector.read_redirect(ours, "other").kind, "other", "someone else's code")
	assert_eq(StravaConnector.read_redirect(ours, "").kind, "other", "nothing was asked")
	assert_eq(StravaConnector.read_redirect("GET /exchange_token?state=&code=abc123 HTTP/1.1", "5f2a").kind, "other")
	assert_eq(StravaConnector.read_redirect("GET /favicon.ico HTTP/1.1", "5f2a").kind, "other")
	assert_eq(StravaConnector.read_redirect("GET /other?state=5f2a&code=abc HTTP/1.1", "5f2a").kind, "other")
	assert_eq(StravaConnector.read_redirect("", "5f2a").kind, "other", "a connection that says nothing")
	assert_eq(StravaConnector.read_redirect("GET /exchange_token?state=5f2a&error=access_denied HTTP/1.1", "5f2a").kind, "denied")


func test_consent_address_carries_the_state() -> void:
	var url := StravaConnector.auth_url(" 123 ", "http://localhost:8734/exchange_token", "5f2a")
	assert_true(url.begins_with(StravaConnector.AUTH_URL + "?client_id=123&response_type=code&redirect_uri=http%3A%2F%2Flocalhost%3A8734%2Fexchange_token&"), url)
	assert_true(url.ends_with("&state=5f2a"), url)
