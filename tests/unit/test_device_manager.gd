extends TestCase
## Devices: pairing. (Nothing here reaches the point of remembering a device: that is saved to disk.)


class FakeAdapter extends BleAdapter:
	var made: Array[FakePeripheral] = []

	func open(address: String, device_name := "") -> BlePeripheral:
		var p := FakePeripheral.new()
		p.address = address
		p.name = device_name
		p.services_to_report = FakePeripheral.ftms_services()
		made.append(p)
		return p


## A try that failed must leave nothing listening: the backend keeps one device per
## address, so the old peripheral hears the next try connect, and used to build a
## second trainer and drop the first.
func test_a_failed_pairing_leaves_nothing_behind() -> void:
	var d: Node = load("res://devices/device_manager.gd").new()
	var a := FakeAdapter.new()
	d.adapter = a
	d.pair("AA:BB")
	assert_true(d.is_pairing("AA:BB"))
	var old := a.made[0]
	old.connection_failed.emit("out of reach")
	assert_false(d.is_pairing("AA:BB"))
	assert_eq(old.connected.get_connections().size() + old.services_discovered.get_connections().size() + old.connection_failed.get_connections().size(), 0)
	d.pair("AA:BB")
	assert_eq(a.made.size(), 2)
	old.simulate_connect()
	old.simulate_services()
	assert_true(d.trainer == null, "the old try assigns nothing")
	assert_true(d.is_pairing("AA:BB"), "and the new one is still on its way")
	a.made[1].connection_failed.emit("gone")
	d.free()
	a.free()


## A try that never answers (no connect, no failure) used to stay "Connecting" until
## the app was started again, and could not be tried a second time.
func test_a_pairing_that_never_answers_is_given_up() -> void:
	var d: Node = load("res://devices/device_manager.gd").new()
	var a := FakeAdapter.new()
	d.adapter = a
	d.pair("AA:BB")
	var said: Array[String] = []
	d.status.connect(func(s: String) -> void: said.append(s))
	for i in int(d.PAIR_TIMEOUT) - 1:
		d._tick_probes(1.0)
	assert_true(d.is_pairing("AA:BB"), "still trying inside the time allowed")
	d._tick_probes(1.0)
	d._tick_probes(1.0)
	assert_false(d.is_pairing("AA:BB"))
	assert_eq(said.size(), 1, "said once, as a failed try is")
	var old := a.made[0]
	assert_eq(old.services_discovered.get_connections().size() + old.connection_failed.get_connections().size(), 0)
	assert_eq(old.connected.get_connections().size(), 1, "only the watch for a connect that lands late")
	d._tick_probes(100.0)
	assert_eq(said.size(), 1, "and not again")
	d.pair("AA:BB")
	assert_eq(a.made.size(), 2, "it can be tried again")
	a.made[1].connection_failed.emit("gone")
	d.free()
	a.free()


## A connect that was still on its way when the try was given up cannot be called
## back. If it lands, the device must be hung up on: left connected with nothing
## listening it stops advertising, and the background search never sees it again.
func test_a_connect_that_lands_after_giving_up_is_hung_up() -> void:
	var d: Node = load("res://devices/device_manager.gd").new()
	var a := FakeAdapter.new()
	d.adapter = a
	d.pair("AA:BB")
	for i in int(d.PAIR_TIMEOUT) + 2:
		d._tick_probes(1.0)
	assert_false(d.is_pairing("AA:BB"))
	var old := a.made[0]
	var hung := old.disconnect_calls
	old.simulate_connect()
	assert_eq(old.disconnect_calls, hung + 1, "hung up as soon as it connected")
	assert_false(old.is_peripheral_connected())
	assert_eq(old.connected.get_connections().size(), 0, "and nothing is left listening")
	assert_true(d.trainer == null)
	d.free()
	a.free()


## ...but not once the device is being tried again: the backend has one device
## per address, so the old try hears the new one connect.
func test_a_given_up_try_does_not_hang_up_the_next_one() -> void:
	var d: Node = load("res://devices/device_manager.gd").new()
	var a := FakeAdapter.new()
	d.adapter = a
	d.pair("AA:BB")
	for i in int(d.PAIR_TIMEOUT) + 2:
		d._tick_probes(1.0)
	var old := a.made[0]
	d.pair("AA:BB")
	assert_eq(old.connected.get_connections().size(), 0, "the old try listens to nothing now")
	var hung := old.disconnect_calls
	old.simulate_connect()
	assert_eq(old.disconnect_calls, hung)
	assert_true(d.is_pairing("AA:BB"))
	a.made[1].connection_failed.emit("gone")
	d.free()
	a.free()


class QuietAdapter extends BleAdapter:
	var scans: Array[float] = []           # how long each search was asked to run

	func start_scan(seconds: float = 15.0) -> void:
		scans.append(seconds)

	func is_scanning() -> bool:
		return false


## Seconds from now until Devices next starts a background search.
func _wait_for_search(d: Node, a: QuietAdapter) -> float:
	var n := a.scans.size()
	var t := 0.0
	while a.scans.size() == n and t < 600.0:
		d._process(0.5)
		t += 0.5
	return t


## Looking less often for a strap is for the ride, when the trainer is on the
## line. Searches made before the trainer turned up must not count towards it:
## they used to, and a strap put on together with the trainer then waited 45 s
## between searches from the start.
func test_the_search_only_eases_off_after_minutes_with_a_trainer() -> void:
	var d: Node = load("res://devices/device_manager.gd").new()
	var a := QuietAdapter.new()
	d.adapter = a
	d._adapter_ok = true
	d.remembered = {"trainer": {"address": "AA:BB", "name": "Trainer"}, "heart_rate": {"address": "CC:DD", "name": "Strap"}}
	for i in 30:                           # 30 searches with nothing switched on
		assert_near(_wait_for_search(d, a), d.RESCAN_EVERY, 0.6, "normal pace without a trainer, however long")
	var t := FtmsTrainer.new()             # the trainer turns up
	d.trainer = t
	for i in d.RESCAN_EAGER + 1:           # (the pace is set as each search starts, for the wait after it)
		assert_near(_wait_for_search(d, a), d.RESCAN_EVERY, 0.6, "and still the normal pace for the first minutes with it")
	assert_near(_wait_for_search(d, a), d.RESCAN_EVERY * 3.0, 0.6, "then less often")
	d.trainer = null                       # the trainer is forgotten or replaced
	_wait_for_search(d, a)
	assert_near(_wait_for_search(d, a), d.RESCAN_EVERY, 0.6, "back to the normal pace without one")
	t.free()
	d.free()
	a.free()


## The adapter's own search, for a device that was connected and dropped out.
class CountingAdapter extends BleAdapter:
	var scans := 0

	func start_scan(_seconds: float = 15.0) -> void:
		scans += 1


func test_a_dropped_strap_is_looked_for_without_pause_then_less_often() -> void:
	var a := CountingAdapter.new()
	a._ready_ok = true
	a._waiting["CC:DD"] = null             # someone is waiting to be seen again
	a.spare_radio = true                   # the trainer is on the line
	var gaps: Array[float] = []
	var t := 0.0
	var last := 0.0
	while gaps.size() < BleAdapter.RESCANS_EAGER + 2 and t < 600.0:
		var n := a.scans
		a._process(0.25)
		t += 0.25
		if a.scans > n:
			gaps.append(t - last)
			last = t
	for i in range(1, BleAdapter.RESCANS_EAGER):
		assert_near(gaps[i], BleAdapter.RESCAN_PAUSE, 0.3, "at once, for the first minutes")
	assert_near(gaps[-1], BleAdapter.RESCAN_PAUSE_EASED, 0.3, "then with a rest in between")
	a.spare_radio = false                  # the trainer drops too: no easing off
	a._process(BleAdapter.RESCAN_PAUSE_EASED + 1.0)
	var n2 := a.scans
	a._process(BleAdapter.RESCAN_PAUSE + 0.1)
	assert_eq(a.scans, n2 + 1, "back to searching without pause")
	a.free()


## The adapter and a dropped strap's own profile together, as in the game: the
## profile asks to be reconnected again every 20 s plus its back-off, and each
## asking used to start one more search on top of the adapter's eased-off ones.
class TimedAdapter extends BleAdapter:
	var scans: Array[float] = []           # when each search started
	var now := 0.0
	var _left := 0.0

	func start_scan(seconds: float = 15.0) -> void:
		if _scanning:
			return
		_scanning = true
		_left = seconds
		scans.append(now)

	func pass_time(delta: float) -> void:
		now += delta
		_left -= delta
		if _scanning and _left <= 0.0:
			_scanning = false
		_process(delta)


## A dropped device as the backend leaves it (it must be seen again before a
## connect), without the deferring: tests have no frame for it to wait for.
class DroppedPeripheral extends BleAdapter.GdblePeripheral:
	func connect_peripheral() -> void:
		_connect_now()


func _dropped(a: BleAdapter, address: String) -> DroppedPeripheral:
	var p := DroppedPeripheral.new()
	p.setup(a, true, address, "Strap")     # (any backend that is not null: a device waiting to be seen never reaches it)
	p._needs_rediscovery = true
	return p


func test_a_dropped_straps_own_retries_do_not_add_searches() -> void:
	var a := TimedAdapter.new()
	a._ready_ok = true
	a.spare_radio = true                   # the trainer is on the line
	var hr := BleHeartRate.new()
	hr.attach(_dropped(a, "CC:DD"))
	assert_eq(a.scans.size(), 1, "looked for at once")
	var eased_from := (BleAdapter.RESCANS_EAGER + 1) * (BleAdapter.REDISCOVERY_SCAN_SECONDS + BleAdapter.RESCAN_PAUSE)
	while a.now < eased_from + 600.0:
		hr.tick(0.25)
		a.pass_time(0.25)
	var late := a.scans.filter(func(t: float) -> bool: return t >= eased_from).size()
	var meant := 600.0 / (BleAdapter.REDISCOVERY_SCAN_SECONDS + BleAdapter.RESCAN_PAUSE_EASED)
	assert_true(late <= ceili(meant), "%d searches in ten eased-off minutes, where %.1f are meant" % [late, meant])
	assert_true(late >= floori(meant) - 1, "and it is still looked for (%d)" % late)
	hr.free()
	a.free()


## The long rest between searches belongs to the device it was earned by. It
## used to be left behind: the next device to drop (the trainer too) was
## searched for once and then not again for 30 s.
func test_a_rest_left_from_an_old_search_does_not_delay_the_next_device() -> void:
	var a := TimedAdapter.new()
	a._ready_ok = true
	a.spare_radio = true
	var strap := _dropped(a, "CC:DD")
	strap.connect_peripheral()
	while a.scans.size() < BleAdapter.RESCANS_EAGER + 2:
		a.pass_time(0.25)                  # ...into the eased-off phase
	a.cancel_rediscovery("CC:DD")          # the strap is back (or forgotten)
	a.pass_time(BleAdapter.REDISCOVERY_SCAN_SECONDS)   # the search in hand ends
	a.spare_radio = false                  # later the trainer drops
	a.pass_time(60.0)
	var n := a.scans.size()
	var start := a.now
	_dropped(a, "AA:BB").connect_peripheral()
	assert_eq(a.scans.size(), n + 1, "looked for at once")
	while a.scans.size() < n + 2 and a.now < start + 100.0:
		a.pass_time(0.25)
	assert_true(a.now - start <= BleAdapter.REDISCOVERY_SCAN_SECONDS + BleAdapter.RESCAN_PAUSE + 0.6, "and again as soon as that search ends (%.1f s; it was 45)" % (a.now - start))
	a.free()


## A trainer that blips must not hand a long-gone strap a fresh five minutes of
## back-to-back searching next to the trainer's link once it is back.
func test_a_trainer_blip_does_not_restart_the_eager_search_for_a_strap() -> void:
	var a := TimedAdapter.new()
	a._ready_ok = true
	a.spare_radio = true
	_dropped(a, "CC:DD").connect_peripheral()
	while a.scans.size() < BleAdapter.RESCANS_EAGER + 2:
		a.pass_time(0.25)
	a.spare_radio = false                  # the trainer drops for half a minute: no rest meanwhile
	var n := a.scans.size()
	var start := a.now
	while a.now < start + 64.0:
		a.pass_time(0.25)
	assert_true(a.scans.size() - n >= 3, "searching without rest while the trainer is gone (%d)" % (a.scans.size() - n))
	a.spare_radio = true                   # and is back
	n = a.scans.size()
	start = a.now
	while a.now < start + 180.0:
		a.pass_time(0.25)
	assert_true(a.scans.size() - n <= 5, "eased off again at once: %d searches in three minutes" % (a.scans.size() - n))
	a.free()


## Forget (and "Use simulator") let go of a real device whose connect may still
## be on its way. The profile that would hang up when it lands is deleted at the
## end of that same frame, so Devices itself must watch for it: a device left
## connected with nothing listening stops advertising.
func test_a_connect_that_lands_after_the_device_was_let_go_is_hung_up() -> void:
	for role in ["trainer", "heart_rate"]:
		var d: Node = load("res://devices/device_manager.gd").new()
		var p := FakePeripheral.new()
		p.address = "AA:BB"
		var profile: Node = FtmsTrainer.new() if role == "trainer" else BleHeartRate.new()
		profile.attach(p)                  # connecting, not yet connected
		d.set(role, profile)
		if role == "trainer":
			d._drop_trainer()              # what Forget and "Use simulator" do
		else:
			d._drop_heart_rate()
		profile.free()                     # ...and the end of the frame: queue_free() has run
		var hung := p.disconnect_calls
		p.simulate_connect()
		assert_eq(p.disconnect_calls, hung + 1, "%s: hung up as soon as it connected" % role)
		assert_false(p.is_peripheral_connected())
		assert_eq(p.connected.get_connections().size(), 0, "and nothing is left listening")
		d.free()


## ...but a device that is paired again owns its address: the old watch goes.
func test_a_let_go_device_paired_again_is_not_hung_up() -> void:
	var d: Node = load("res://devices/device_manager.gd").new()
	var a := FakeAdapter.new()
	d.adapter = a
	var p := FakePeripheral.new()
	p.address = "AA:BB"
	var t := FtmsTrainer.new()
	t.attach(p)
	d.trainer = t
	d._drop_trainer()
	t.free()
	d.pair("AA:BB")
	var hung := p.disconnect_calls
	p.simulate_connect()                   # the backend has one device per address: the old handle hears the new try connect
	assert_eq(p.disconnect_calls, hung, "the new try is left alone")
	a.made[0].connection_failed.emit("gone")
	d.free()
	a.free()


## A bike that is trainer and heart rate in one: letting go of one role while
## the other still uses the device must not hang up on the other's reconnect.
func test_letting_go_of_one_role_of_a_shared_device_leaves_the_other() -> void:
	var d: Node = load("res://devices/device_manager.gd").new()
	var p := FakePeripheral.new()
	p.address = "AA:BB"
	var t := FtmsTrainer.new()
	var hr := BleHeartRate.new()
	t.attach(p)
	hr.attach(p)
	d.trainer = t
	d.heart_rate = hr
	d._drop_trainer()
	t.free()
	var hung := p.disconnect_calls
	p.simulate_connect()
	assert_eq(p.disconnect_calls, hung, "the heart rate's connect stands")
	assert_true(p.is_peripheral_connected())
	hr.free()
	d.free()

class SharedBike extends FakePeripheral:
	var unsubscribes: Array[String] = []
	func unsubscribe(_service_uuid: String, char_uuid: String) -> void:
		unsubscribes.append(Gatt.norm(char_uuid))


## The same with the bike CONNECTED and both roles live, as on a ride: Forget on
## one role (or a strap paired in the heart rate's place) used to hang up the one
## link both shared, and the other role dropped out until it had reconnected.
func test_letting_go_of_one_role_of_a_connected_shared_device_does_not_hang_up() -> void:
	for role in ["trainer", "heart_rate"]:
		var d: Node = load("res://devices/device_manager.gd").new()
		var p := SharedBike.new()
		p.address = "AA:BB"
		var t := FtmsTrainer.new()
		var hr := BleHeartRate.new()
		t.attach(p)
		hr.attach(p)
		d.trainer = t
		d.heart_rate = hr
		p.simulate_connect()
		p.simulate_services(FakePeripheral.ftms_services() + FakePeripheral.hr_services())
		assert_true(t.is_device_connected() and hr.is_device_connected(), "%s: both roles are live" % role)
		t.set_target_power(200)
		var drops: Array = []
		t.disconnected.connect(func() -> void: drops.append("trainer"))
		hr.disconnected.connect(func() -> void: drops.append("heart_rate"))
		if role == "trainer":
			d._drop_trainer()
		else:
			d._drop_heart_rate()
		var gone: Node = t if role == "trainer" else hr
		var kept: Node = hr if role == "trainer" else t
		assert_eq(p.disconnect_calls, 0, "%s let go: the shared link is not hung up" % role)
		assert_true(p.is_peripheral_connected())
		assert_true(kept.is_device_connected(), "the other role is still live")
		assert_eq(drops, [], "and was never told it dropped")
		assert_true(gone.peripheral == null and not gone.is_device_connected(), "the role let go no longer has the device")
		assert_eq(d._given_up.size(), 0, "nothing is waiting to hang up on it")
		# Nothing of the role let go still listens: only the other role's handlers are left.
		for sig: Signal in [p.connected, p.disconnected, p.connection_failed, p.services_discovered, p.notified, p.write_completed]:
			for c in sig.get_connections():
				assert_true(c.callable.get_object() != gone, "no handler of the role let go is left on %s" % sig.get_name())
		if role == "trainer":
			assert_eq(p.writes[-1], Gatt.ftms_set_target_power(0), "the trainer is told to let go of its resistance")
			assert_true(Gatt.FTMS_INDOOR_BIKE_DATA in p.unsubscribes)
			var beats: Array = []
			hr.heart_rate_changed.connect(func(b: int) -> void: beats.append(b))
			p.simulate_notify(Gatt.HEART_RATE_MEASUREMENT, PackedByteArray([0, 141]))
			assert_eq(beats, [141], "heart rate still comes through")
		else:
			assert_eq(p.unsubscribes, [Gatt.norm(Gatt.HEART_RATE_MEASUREMENT)])
			var watts: Array = []
			t.power_changed.connect(func(w: int) -> void: watts.append(w))
			var before := p.writes.size()
			t.set_target_power(250)
			p.simulate_written()
			assert_true(p.writes.size() > before, "the trainer still takes targets")
		gone.free()                        # the end of the frame
		# The other role's own drop and reconnect still work, and nothing hangs up on it.
		p.simulate_disconnect()
		assert_eq(drops, ["heart_rate" if role == "trainer" else "trainer"])
		p.simulate_connect()
		assert_eq(p.disconnect_calls, 0, "%s: the other role's reconnect stands" % role)
		# Letting the last role go does hang up.
		if role == "trainer":
			d._drop_heart_rate()
		else:
			d._drop_trainer()
		assert_eq(p.disconnect_calls, 1, "with no role left the device is hung up")
		kept.free()
		d.free()
