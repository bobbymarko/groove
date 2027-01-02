extends TestCase
## Group rides (R52): the messages, the smoothing, and two riders on a real server.

const Client := preload("res://core/group/group_ride.gd")


func test_state_round_trip() -> void:
	var s := GroupProtocol.read_state(GroupProtocol.state(123456, 98765.4321, 8.25, 91.0, true))
	assert_true(absf(s.distance - 98765.4321) < 0.001 and absf(s.speed - 8.25) < 0.011 and s.cadence == 91.0 and s.riding)


func test_nonsense_states_are_refused() -> void:
	assert_true(GroupProtocol.read_state(PackedByteArray([1, 2, 3])).is_empty())
	for bad in [NAN, INF, -5.0, 1.0e9]:
		assert_true(GroupProtocol.read_state(GroupProtocol.state(0, bad, 5.0, 80.0, true)).is_empty(), str(bad))
	assert_true(GroupProtocol.read_snapshot(PackedByteArray([1, 2, 3])).is_empty())


func test_names_are_cleaned() -> void:
	assert_true(GroupProtocol.clean_name("  Sam\n\t ") == "Sam")
	assert_true(GroupProtocol.clean_name("") == "Rider")
	assert_true(GroupProtocol.clean_name("x".repeat(500)).length() == GroupProtocol.MAX_NAME)


func test_addresses() -> void:
	assert_true(GroupProtocol.url_for("ride.example.com") == "wss://ride.example.com")
	assert_true(GroupProtocol.url_for("192.168.1.20") == "ws://192.168.1.20:8799")
	assert_true(GroupProtocol.url_for("localhost") == "ws://127.0.0.1:8799")
	assert_true(GroupProtocol.url_for("localhost:9000") == "ws://127.0.0.1:9000")
	assert_true(GroupProtocol.url_for("ws://localhost:9000/x") == "ws://127.0.0.1:9000/x")
	assert_true(GroupProtocol.url_for("localhost.example.com") == "wss://localhost.example.com")
	assert_true(GroupProtocol.url_for("example.com:9000") == "ws://example.com:9000")
	assert_true(GroupProtocol.url_for(" ") == "")


## Updates five times a second, up to 150 ms late and uneven: drawn at 60 fps
## the rider never rolls back, never lurches, and stays close to the truth.
func test_track_is_smooth_over_a_jittery_line() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4
	var t := RiderTrack.new()
	var queue: Array = []
	var sent := 0.0
	var now := 0.0
	var worst_step := 0.0
	var worst_off := 0.0
	var back := false
	while now < 30.0:
		if now >= sent:
			queue.append([now + 0.03 + rng.randf() * 0.12, {"time": sent + 500.0, "distance": 100.0 + 8.0 * sent, "speed": 8.0, "cadence": 85.0, "riding": true}])
			sent += 0.2
		while not queue.is_empty() and queue[0][0] <= now:
			t.update(queue.pop_front()[1], now)
		var before := t.distance
		t.step(now, 1.0 / 60.0)
		if now > 3.0:
			back = back or t.distance < before
			worst_step = maxf(worst_step, absf((t.distance - before) * 60.0 - 8.0))
			worst_off = maxf(worst_off, absf(t.distance - (100.0 + 8.0 * now)))
		now += 1.0 / 60.0
	assert_true(not back, "rolled back")
	assert_true(worst_step < 1.0, "speed wobbled by %.2f m/s" % worst_step)
	assert_true(worst_off < 1.5, "off by %.2f m" % worst_off)


func test_track_stops_when_news_stops() -> void:
	var t := RiderTrack.new()
	t.update({"time": 0.0, "distance": 50.0, "speed": 10.0, "cadence": 80.0, "riding": true}, 0.0)
	for i in 600:
		t.step(i / 60.0, 1.0 / 60.0)
	assert_true(t.distance < 50.0 + 10.0 * RiderTrack.CARRY + 0.5 and t.speed < 0.1)


## What a mod that steers sends (groove-modloader, control_share.gd).
func _steered(distance: float, aside: float) -> float:
	var code := 128 + clampi(roundi(aside / 1.2 * 100.0), -100, 100)
	return (floorf(distance * 256.0) + float(0x2B5D << 8 | code) / 4194304.0) / 256.0


func test_steering_is_read_from_the_distance() -> void:
	var worst := 0.0
	for i in 2000:
		var d := i * 47.123 + 0.77
		var want := (i % 201 - 100) / 100.0 * 1.2
		var s := GroupProtocol.read_state(GroupProtocol.state(i, _steered(d, want), 8.0, 90.0, true))
		var got := GroupProtocol.aside_in(s.distance)
		if is_nan(got) or absf(s.distance - d) > 0.005:
			worst = INF
		worst = maxf(worst, absf(got - want))
	assert_true(worst < 0.007, "off by %.3f m" % worst)
	var odd := 0
	for i in 20000:
		if not is_nan(GroupProtocol.aside_in(i * 3.3371234567 + 1.0 / (i + 3.0))):
			odd += 1
	assert_true(odd < 20, "%d of 20000 plain distances look steered" % odd)
	assert_true(is_nan(GroupProtocol.aside_in(0.0)), "standing at the start")


func test_a_steering_rider_moves_across_smoothly() -> void:
	var t := RiderTrack.new()
	var widest := 0.0
	var jump := 0.0
	for i in 360:
		var now := i / 60.0
		if i % 12 == 0:
			t.update({"time": now, "distance": _steered(100.0 + 8.0 * now, 1.0 if now > 1.0 and now < 4.0 else 0.0), "speed": 8.0, "cadence": 85.0, "riding": true}, now)
		var before := t.aside
		t.step(now, 1.0 / 60.0)
		jump = maxf(jump, absf(t.aside - before))
		widest = maxf(widest, t.aside)
		assert_true(is_nan(GroupProtocol.aside_in(t._last.distance)), "a mod would move them twice")
	assert_true(absf(widest - 1.0) < 0.02, "steers 1 m: %.2f" % widest)
	assert_true(jump < 0.12, "jumps %.2f m" % jump)
	assert_true(absf(t.aside) < 0.02, "and comes back")
	t.update({"time": 7.0, "distance": 160.0, "speed": 8.0, "cadence": 85.0, "riding": true}, 7.0)
	for i in 60:
		t.step(7.0 + i / 60.0, 1.0 / 60.0)
	assert_true(absf(t.aside) < 0.01, "someone who stops steering is back in their lane")


func _until(nodes: Array, done: Callable) -> bool:
	for i in 300:
		for n in nodes:
			n.step(0.02)
		if done.call():
			return true
		OS.delay_msec(5)
	return false


func test_two_riders_meet() -> void:
	var s := GroupServer.new()
	s.scene = "autumn"
	s.max_riders = 2
	assert_true(s.listen(0, "127.0.0.1") == OK)
	var url := "ws://127.0.0.1:%d" % s.port()
	var a: Node = Client.new()
	var b: Node = Client.new()
	var c: Node = Client.new()
	a.join(url, "Bob")
	assert_true(_until([s, a], func() -> bool: return a.joined()), "first rider joins")
	b.join(url, "Sam")
	assert_true(_until([s, a, b], func() -> bool: return a.riders.size() == 1 and b.riders.size() == 1), "they know of each other")
	assert_true(b.scene == "autumn" and b.riders.values()[0].name == "Bob" and a.riders.values()[0].name == "Sam")
	assert_true(b.start_distance(20.0) == 20.0)
	a.report(3000.0, 7.0, 90.0, true)
	assert_true(_until([s, a, b], func() -> bool: return b.riders.values()[0].track.fresh), "Sam sees Bob ride")
	assert_true(absf(b.start_distance(20.0) - 3000.0) < 20.0, "a late rider starts beside the others")
	a.stop_riding()
	assert_true(_until([s, a, b], func() -> bool: return not b.riders.values()[0].track.fresh), "off the bike, off the trail")
	c.join(url, "Late")
	assert_true(_until([s, a, b, c], func() -> bool: return c.problem == "That ride is full"), "a full ride says so")
	a.leave()
	assert_true(_until([s, b], func() -> bool: return b.riders.is_empty()), "leaving is noticed")
	var port := s.port()
	s.stop()
	assert_true(_until([b], func() -> bool: return b.state == Client.State.LOST), "a lost line keeps trying")
	assert_true(b.joined() and b.scene == "autumn", "and the ride goes on")
	assert_true(s.listen(port, "127.0.0.1") == OK)
	assert_true(_until([s, b], func() -> bool: return b.state == Client.State.JOINED), "back by itself")
	for n in [a, b, c, s]:
		n.free()


func test_riders_see_each_others_looks() -> void:
	var s := GroupServer.new()
	assert_true(s.listen(0, "127.0.0.1") == OK)
	var url := "ws://127.0.0.1:%d" % s.port()
	var a: Node = Client.new()
	var b: Node = Client.new()
	var red := CharacterLook.default_look("female")
	red.bike = "bmx"
	red.parts.top.color = "#cc2211"
	a.look = CharacterLook.to_net(red)
	b.look = CharacterLook.to_net(CharacterLook.default_look("male"))
	a.join(url, "Ana")
	assert_true(_until([s, a], func() -> bool: return a.joined()))
	b.join(url, "Sam")
	var seen := func(who: Node) -> Dictionary: return who.riders.values()[0].look if who.riders.size() == 1 else {}
	assert_true(_until([s, a, b], func() -> bool: return not seen.call(a).is_empty() and not seen.call(b).is_empty()), "both looks arrive")
	assert_eq(CharacterLook.sanitize(seen.call(b)), CharacterLook.sanitize(red), "Sam sees Ana as she is")
	var blue: Dictionary = a.look.duplicate(true)
	blue.parts.top.color = "#1122cc"
	a.look = blue
	assert_true(_until([s, a, b], func() -> bool: return seen.call(b).parts.top.color == "#1122cc"), "a change is seen")
	# A look too big or not a look is ignored or refused, never passed on.
	a.look = {"body": "x".repeat(GroupProtocol.MAX_LOOK)}
	_until([s, a, b], func() -> bool: return a._sent_look == a.look)
	a._ws.send_text(JSON.stringify({"t": "look", "look": [1, 2]}))
	for i in 20:
		_until([s, a, b], func() -> bool: return true)
	assert_true(a.joined() and seen.call(b).parts.top.color == "#1122cc", "nonsense changes nothing")
	for n in [a, b]:
		n.leave()
	s.stop()
	for n in [a, b, s]:
		n.free()


## The biggest look there can be still fits a message, with room for mods' ids.
func test_looks_fit() -> void:
	var l := CharacterLook.default_look()
	for slot: String in CharacterLook.SLOTS:
		for p: Dictionary in CharacterLook.parts_of(slot, l.body):
			if str(p.id).length() > str(l.parts[slot].id).length():
				l.parts[slot] = {"id": p.id, "color": "#aabbcc"}
	l.bike = "m".repeat(40) + "/" + "b".repeat(39)
	l.person = l.bike
	var bytes := JSON.stringify({"t": "look", "look": CharacterLook.to_net(l)}).length()
	assert_true(bytes < GroupProtocol.MAX_LOOK, "%d bytes" % bytes)


func _dir() -> String:
	var d := OS.get_cache_dir().path_join("groove-test-%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(d)
	for f in DirAccess.get_files_at(d):
		DirAccess.remove_absolute(d.path_join(f))
	return d


func test_password_kick_and_ban() -> void:
	var d := _dir()
	var h := GroupHost.new()
	assert_true(h.start(["port=18799", "address=127.0.0.1", "password=pedal", "name=Club"], d) == "")
	var s := h.server
	var url := "ws://127.0.0.1:18799"
	var a: Node = Client.new()
	a.join(url, "Sam", "", "sams-secret")
	assert_true(_until([s, a], func() -> bool: return a.wants_password), "no password, no entry")
	a.join(url, "Sam", "wrong", "sams-secret")
	assert_true(_until([s, a], func() -> bool: return a.wants_password), "nor a wrong one")
	assert_true(s.riders() == 0)
	a.join(url, "Sam", "pedal", "sams-secret")
	assert_true(_until([s, a], func() -> bool: return a.joined()) and a.title == "Club", "the right one gets in")
	assert_true(h._obey("list", "").begins_with("1 of 50 riders: Sam #"), h._obey("list", ""))
	assert_true(h._obey("kick", "#9999").begins_with("Nobody"), "a number nobody has")
	assert_true(h._obey("kick", "nobody").begins_with("Nobody"))
	h._obey("kick", "sam")
	assert_true(_until([s, a], func() -> bool: return a.problem == "You were removed from that ride"), "kicked, and does not come straight back")
	a.join(url, "Sam", "pedal", "sams-secret")
	assert_true(_until([s, a], func() -> bool: return a.joined()), "a kick is not a ban")
	# By the number `list` shows, in the forms a shell passes on unquoted.
	var num := int(h._obey("list", "").get_slice("#", 1))
	assert_true(num > 0, h._obey("list", ""))
	assert_true(h._obey("kick", "Bob #%d" % num).begins_with("Nobody"), "the number of a Sam does not kick for another name")
	assert_true(a.joined(), "still here")
	assert_eq(h._obey("kick", str(num)), "Kicked: Sam #%d" % num, "a bare number, and the reply names who went")
	assert_true(_until([s, a], func() -> bool: return a.problem == "You were removed from that ride"), "kicked by number")
	a.join(url, "Sam", "pedal", "sams-secret")
	assert_true(_until([s, a], func() -> bool: return a.joined()), "back in")
	num = int(h._obey("list", "").get_slice("#", 1))
	assert_eq(h._obey("kick", "id %d" % num), "Kicked: Sam #%d" % num, "id and a number")
	assert_true(_until([s, a], func() -> bool: return a.problem == "You were removed from that ride"), "kicked by id")
	a.join(url, "Sam", "pedal", "sams-secret")
	assert_true(_until([s, a], func() -> bool: return a.joined()), "back in again")
	num = int(h._obey("list", "").get_slice("#", 1))
	assert_eq(h._obey("kick", "sam #%d" % num), "Kicked: Sam #%d" % num, "name and number")
	assert_true(_until([s, a], func() -> bool: return a.problem == "You were removed from that ride"), "kicked by name and number")
	a.join(url, "Sam", "pedal", "sams-secret")
	assert_true(_until([s, a], func() -> bool: return a.joined()), "and back")
	# A rider NAMED with Sam's number is the one a bare number sends away (a name
	# is tried first); the reply must say so, or the owner thinks Sam went.
	num = int(h._obey("list", "").get_slice("#", 1))
	var b: Node = Client.new()
	b.join(url, str(num), "pedal", "another-secret")
	assert_true(_until([s, a, b], func() -> bool: return b.joined()), "a rider called by Sam's number")
	var reply := h._obey("kick", str(num))
	assert_true(reply.begins_with("Kicked: %d #" % num) and not reply.contains("Sam"), reply)
	assert_true(_until([s, a, b], func() -> bool: return b.problem == "You were removed from that ride") and a.joined(), "the named one went, Sam stayed")
	b.free()
	assert_eq(GroupServer._number(" #7 "), [7, ""])
	assert_eq(GroupServer._number("7"), [7, ""])
	assert_eq(GroupServer._number("ID 7"), [7, ""])
	assert_eq(GroupServer._number("Sam #7"), [7, "Sam"])
	assert_eq(GroupServer._number("Sam"), [0, ""])
	assert_eq(GroupServer._number("-7"), [0, ""], "no such number")
	h._obey("ban", "Sam")
	assert_true(_until([s, a], func() -> bool: return a.problem == "You can't join that server"), "banned")
	s.stop()
	var again := GroupHost.new()
	assert_true(again.start(["port=18798", "address=127.0.0.1"], d) == "")
	a.join("ws://127.0.0.1:18798", "Someone else", "", "sams-secret")
	assert_true(_until([again.server, a], func() -> bool: return a.joined()), "the key differs from server to server")
	again.server.stop()
	var same := GroupHost.new()
	assert_true(same.start(["port=18799", "address=127.0.0.1"], d) == "")
	a.join(url, "Someone else", "", "sams-secret")
	assert_true(_until([same.server, a], func() -> bool: return a.problem == "You can't join that server"), "a new name and a restart do not lift a ban")
	same._obey("unban", "Sam")
	a.join(url, "Sam", "", "sams-secret")
	assert_true(_until([same.server, a], func() -> bool: return a.joined()), "unbanned")
	same.server.stop()
	for n in [a, h, again, same]:
		n.free()


func test_two_bans_under_one_name_are_lifted_one_at_a_time() -> void:
	var s := GroupServer.new()
	s.bans = {"aaaaaa-first-key": "Sam", "bbbbbb-second-key": "sam", "cccccc-third": "Bob"}
	assert_eq(s.banned(), ["Sam (aaaaaa)", "sam (bbbbbb)", "Bob"] as Array[String], "only a name banned twice shows its key")
	assert_eq(s.unban("bbbbbb"), 1, "by the key shown")
	assert_true(s.bans.has("aaaaaa-first-key") and not s.bans.has("bbbbbb-second-key"), "the other Sam stays out")
	assert_eq(s.unban("bbb"), 0, "too short to be a key")
	assert_eq(s.banned(), ["Sam", "Bob"] as Array[String])
	assert_eq(s.unban("SAM"), 1, "and by name as before")
	s.free()


func test_many_leave_in_one_step() -> void:
	# The server walks its list backwards while dropping; nobody may be skipped
	# and those who stay must each hear of every one who left.
	var s := GroupServer.new()
	assert_true(s.listen(18795, "127.0.0.1") == OK)
	var all: Array[Node] = []
	for i in 5:
		var c: Node = Client.new()
		c.join("ws://127.0.0.1:18795", "R%d" % i)
		all.append(c)
	var nodes: Array = [s]
	nodes.append_array(all)
	assert_true(_until(nodes, func() -> bool: return s.riders() == 5 and all[4].riders.size() == 4), "five riding")
	for i in [0, 2, 3]:
		s._peers[i].quiet = GroupServer.QUIET_SECONDS + 1.0
	var staying: Array[String] = ["%s #%d" % [s._peers[1].name, s._peers[1].id], "%s #%d" % [s._peers[4].name, s._peers[4].id]]
	s.step(0.0)
	assert_eq(s.listing(), staying, "the three silent ones went, in one step, and the others kept their order")
	for i in [0, 2, 3]:
		all[i].leave()               # (or they would be back by themselves)
	assert_true(_until(nodes, func() -> bool: return all[1].riders.size() == 1 and all[4].riders.size() == 1), "and the two who stayed heard of all three")
	s.stop()
	for c in all:
		c.free()
	s.free()


func test_options() -> void:
	var d := _dir()
	assert_true(GroupHost.options(["scene=moon"], d).has("problem"))
	assert_true(GroupHost.options(["port=abc"], d).has("problem"))
	assert_true(GroupHost.options(["password=a=b"], d).password == "a=b")
	var f := FileAccess.open(d.path_join("server.cfg"), FileAccess.WRITE)
	f.store_string("[server]\nscene=\"autumn\"\nmax=12\n")
	f.close()
	var o := GroupHost.options(["max=8"], d)
	assert_true(o.scene == "autumn" and o.max == "8", str(o))
	for id in GroupHost.SCENES:
		assert_true(ScenePreset.PRESETS.has(id), id)


## The server keeps the time of day, whatever each rider's own setting or clock.
func test_one_time_of_day() -> void:
	assert_eq(GroupProtocol.TIMES, Daylight.MODES, "the same choices as riding alone")
	assert_true(GroupHost.options(["time=teatime"], _dir()).has("problem"))
	assert_eq(GroupHost.options(["time=sunset"], _dir()).time, "sunset")
	assert_near(GroupProtocol.live_hour(3600.0), 4.0, 0.001)
	for t: String in ["sunset", "live"]:
		var s := GroupServer.new()
		s.time = t
		assert_true(s.listen(0, "127.0.0.1") == OK)
		var a: Node = Client.new()
		var b: Node = Client.new()
		a.join("ws://127.0.0.1:%d" % s.port(), "Bob")
		b.join("ws://127.0.0.1:%d" % s.port(), "Sam")
		assert_true(_until([s, a, b], func() -> bool: return a.joined() and b.joined()))
		assert_near(a.hour(), b.hour(), 0.01, t)
		if t == "sunset":
			assert_near(a.hour(), 17.6, 0.001)
		s.stop()
		for n in [s, a, b]:
			n.free()
	var c: Node = Client.new()
	var ours := GroupProtocol.live_hour(Time.get_unix_time_from_system())
	c._take_time({"time": "live", "hour": fposmod(ours + 23.0, 24.0)})
	assert_near(angle_difference(c.hour() * TAU / 24.0, (ours - 1.0) * TAU / 24.0), 0.0, 0.01, "a wrong clock here follows the server's")
	c._take_time({})
	assert_near(angle_difference(c.hour() * TAU / 24.0, ours * TAU / 24.0), 0.0, 0.01, "an older server: live")
	c._take_time({"time": 7, "hour": "x"})
	assert_eq(c.time, "live", "nonsense is live")
	c.free()


func test_peek_without_joining() -> void:
	var s := GroupServer.new()
	s.scene = "coast"
	s.title = "Club"
	assert_true(s.listen(0, "127.0.0.1") == OK)
	var url := "ws://127.0.0.1:%d" % s.port()
	var a: Node = Client.new()
	a.join(url, "Sam")
	assert_true(_until([s, a], func() -> bool: return a.joined()))
	a.report(100.0, 7.0, 90.0, true)
	var riding := func() -> bool: return s.about().riders[0].riding
	assert_true(_until([s, a], riding), "the server knows Sam is on the trail")
	var p := ServerPeek.new()
	p.addresses = [url]
	assert_true(_until([s, a, p], func() -> bool: return p.answers.has(url)), "it answers")
	var got: Dictionary = p.answers[url]
	assert_true(got.up and got.title == "Club" and got.scene == "coast" and not got.locked, str(got))
	assert_true(got.riders.size() == 1 and got.riders[0].name == "Sam" and got.riders[0].riding, str(got))
	assert_true(s.riders() == 1 and a.riders.is_empty(), "asking is not joining")
	s.password = "pedal"
	p.answers.clear()
	p._clock = INF
	assert_true(_until([s, a, p], func() -> bool: return p.answers.has(url)))
	assert_true(p.answers[url].locked and p.answers[url].riders[0].name == "", "behind a password, how many but not who")
	a.leave()
	s.stop()
	p.answers.clear()
	p._clock = INF
	assert_true(_until([p], func() -> bool: return p.answers.has(url)) and not p.answers[url].up, "a server that is off says nothing")
	for n in [a, p, s]:
		n.free()


func test_peek_survives_nonsense() -> void:
	var r := ServerPeek._read({"riders": [1, "x", {"name": 5, "riding": "yes"}], "title": 7, "scene": null, "locked": 1})
	assert_true(r.riders.size() == 1 and not r.riders[0].riding and not r.locked, str(r))
	assert_true(ServerPeek._read({"riders": "all"}).riders.is_empty())


func test_everyone_keeps_to_the_trail() -> void:
	for lane: float in [Bunch.LANE, Bunch.ASIDE]:
		assert_true(lane <= TerrainStreamer.TRAIL_HALF_WIDTH - 0.3, "%.2f m is in the grass" % lane)
	assert_true(Bunch.LANE + Bunch.ASIDE > 0.7, "room to pass")


## Clear of each other: apart along the trail, or on opposite sides.
func _overlap(b: Bunch, at: Dictionary) -> String:
	for a: int in at:
		for c: int in at:
			if a < c and absf(at[a] + b.shift(a) - at[c] - b.shift(c)) < 1.9 and absf(b.aside(a) - b.aside(c)) < 0.7:
				return "%d and %d" % [a, c]
	return ""


func test_a_bunch_has_room() -> void:
	var b := Bunch.new()
	b.step({Bunch.US: 50.0}, 0.02)
	assert_eq(b.aside(Bunch.US), 0.0, "alone, in the middle")
	# Everyone starting at the same spot.
	var at := {Bunch.US: 50.0, 1: 50.0, 2: 50.0, 3: 50.0, 5: 50.0, 7: 50.1, 9: 49.9}
	for i in 300:
		b.step(at, 0.02)
	assert_eq(_overlap(b, at), "", "a start side by side")
	assert_eq(b.shift(Bunch.US), 0.0, "we are where we are")
	# One faster than the rest comes through a spread-out group: no jumps.
	at = {Bunch.US: 50.0, 1: 60.0, 3: 70.0, 5: 80.0, 8: 30.0}
	b = Bunch.new()
	var worst := 0.0
	var hit := 0
	for i in 1500:
		at[8] += 2.0 * 0.02
		var before := b.shift(8)
		b.step(at, 0.02)
		if i > 0:
			worst = maxf(worst, absf(b.shift(8) - before) / 0.02)
		hit += 1 if _overlap(b, at) != "" else 0
	assert_true(worst < 3.0 and hit == 0, "shift %.1f m/s, touching for %d steps" % [worst, hit])


func test_stand_ins_are_told_apart() -> void:
	var tops := {}
	for id in 8:
		var look := OtherRiders.stand_in(id)
		assert_eq(look, OtherRiders.stand_in(id), "the same person every time")
		assert_eq(look.parts.hair.id, CharacterLook.sanitize(look).parts.hair.id)
		tops[look.parts.top.color] = true
	assert_eq(tops.size(), 8, "a jersey colour each")


## A line that stalls lets go of its positions all at once: old news to pass
## over, not a rider to send away. A flood of messages still is, and a rider
## sent away for that mid-ride comes back by itself.
func test_a_burst_after_a_stall_is_survived() -> void:
	var s := GroupServer.new()
	assert_true(s.listen(0, "127.0.0.1") == OK)
	var a: Node = Client.new()
	a.join("ws://127.0.0.1:%d" % s.port(), "Sam")
	assert_true(_until([s, a], func() -> bool: return a.joined()))
	for i in 45:
		a._ws.send(GroupProtocol.state(i, 100.0 + i, 7.0, 90.0, true))
	for i in 20:
		_until([s, a], func() -> bool: return true)
	assert_true(a.state == Client.State.JOINED and s.riders() == 1, "old positions are passed over")
	for i in 45:
		a._ws.send_text("{}")
	assert_true(_until([s, a], func() -> bool: return a.state == Client.State.LOST), "a flood of messages is still sent away")
	assert_true(a.joined() and a.problem == "", "which on a ride is a line lost, not the ride")
	assert_true(_until([s, a], func() -> bool: return a.state == Client.State.JOINED), "and back by itself")
	a.leave()
	s.stop()
	for n in [a, s]:
		n.free()


## A server that goes quiet without hanging up (Wi-Fi gone) is noticed; one that
## has nobody riding still says so five times a second, and is not.
func test_a_silent_server_is_noticed() -> void:
	var s := GroupServer.new()
	assert_true(s.listen(0, "127.0.0.1") == OK)
	var a: Node = Client.new()
	a.join("ws://127.0.0.1:%d" % s.port(), "Sam")
	assert_true(_until([s, a], func() -> bool: return a.joined()))
	var stayed := true
	for i in 700:                    # fourteen seconds in the menus
		s.step(0.02)
		a.step(0.02)
		stayed = stayed and a.state == Client.State.JOINED
		OS.delay_msec(1)
	assert_true(stayed, "an empty trail is not a dead line")
	for i in 12:                     # the server says nothing more
		a.step(1.0)
	assert_true(a.state == Client.State.LOST, "silence is a line lost")
	a.leave()
	s.stop()
	for n in [a, s]:
		n.free()


## Bob, 2027-01-01: one broken connection as Groove opened left the rider solo
## until a restart. What breaks at once is tried again.
func test_a_broken_first_connection_is_tried_again() -> void:
	var s := GroupServer.new()
	assert_true(s.listen(0, "127.0.0.1") == OK)
	var port: int = s.port()
	s.stop()                         # nobody there: each try breaks at once
	var hand: Node = Client.new()    # Join pressed
	var back: Node = Client.new()    # joined again as Groove opens
	hand.join("ws://127.0.0.1:%d" % port, "Sam")
	back.join("ws://127.0.0.1:%d" % port, "Kim", "", "", true)
	for i in 120:
		hand.step(0.1)
		back.step(0.1)
		OS.delay_msec(2)
	assert_true(hand.state == Client.State.OFF and hand.problem != "", "by hand: says so after a few tries")
	assert_eq(hand._tries, Client.JOIN_TRIES)
	assert_true(back.state == Client.State.CONNECTING and back.problem == "", "at the start: goes on trying")
	assert_true(s.listen(port, "127.0.0.1") == OK)
	assert_true(_until([s, back], func() -> bool: return back.joined()), "and is in once the server answers")
	back.leave()
	assert_true(back.state == Client.State.OFF, "until the rider leaves")
	s.stop()
	for n in [hand, back, s]:
		n.free()
