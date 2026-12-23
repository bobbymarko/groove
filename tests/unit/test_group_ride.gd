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
	assert_true(GroupProtocol.clean_name("  Jack\n\t ") == "Jack")
	assert_true(GroupProtocol.clean_name("") == "Rider")
	assert_true(GroupProtocol.clean_name("x".repeat(500)).length() == GroupProtocol.MAX_NAME)


func test_addresses() -> void:
	assert_true(GroupProtocol.url_for("ride.example.com") == "wss://ride.example.com")
	assert_true(GroupProtocol.url_for("192.168.1.20") == "ws://192.168.1.20:8799")
	assert_true(GroupProtocol.url_for("localhost") == "ws://localhost:8799")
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
	b.join(url, "Jack")
	assert_true(_until([s, a, b], func() -> bool: return a.riders.size() == 1 and b.riders.size() == 1), "they know of each other")
	assert_true(b.scene == "autumn" and b.riders.values()[0].name == "Bob" and a.riders.values()[0].name == "Jack")
	assert_true(b.start_distance(20.0) == 20.0)
	a.report(3000.0, 7.0, 90.0, true)
	assert_true(_until([s, a, b], func() -> bool: return b.riders.values()[0].track.fresh), "Jack sees Bob ride")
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
