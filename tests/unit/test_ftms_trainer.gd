extends TestCase

var p: FakePeripheral
var t: FtmsTrainer
var powers: Array[int] = []
var cadences: Array[int] = []
var events: Array[String] = []


func setup() -> void:
	p = FakePeripheral.new()
	p.name = "KICKR CORE TEST"
	p.services_to_report = FakePeripheral.ftms_services()
	t = FtmsTrainer.new()
	t.power_changed.connect(func(w: int): powers.append(w))
	t.cadence_changed.connect(func(c: int): cadences.append(c))
	t.connected.connect(func(): events.append("connected"))
	t.disconnected.connect(func(): events.append("disconnected"))
	powers.clear(); cadences.clear(); events.clear()


func teardown() -> void:
	t.free()


func _bring_up() -> void:
	t.attach(p)
	p.simulate_connect()
	p.simulate_services()


func test_attach_connects_and_discovers() -> void:
	t.attach(p)
	assert_eq(p.connect_calls, 1)
	p.simulate_connect()
	assert_eq(p.discover_calls, 1)
	assert_true(not t.is_device_connected())


func test_setup_subscribes_and_handshakes_in_order() -> void:
	_bring_up()
	assert_true(Gatt.FTMS_CONTROL_POINT in p.subscribes)
	assert_true(Gatt.FTMS_INDOOR_BIKE_DATA in p.subscribes)
	assert_true(Gatt.FTMS_POWER_RANGE in p.reads)
	assert_true(t.is_device_connected())
	assert_eq(events, ["connected"])
	# Only Request Control has been written; Start waits for the ack.
	assert_eq(p.writes.size(), 1)
	assert_eq(p.writes[0][0], Gatt.FtmsOp.REQUEST_CONTROL)
	p.ack_last_write()
	assert_true(t.has_control())
	assert_eq(p.writes.size(), 2)
	assert_eq(p.writes[1][0], Gatt.FtmsOp.START_RESUME)
	p.ack_last_write()
	assert_eq(p.writes.size(), 2)  # nothing else queued


func test_target_before_setup_is_applied_after_handshake() -> void:
	t.set_target_power(180)
	_bring_up()
	p.ack_last_write()   # request control
	p.ack_last_write()   # start
	assert_eq(p.writes.size(), 3)
	assert_eq(Array(p.writes[2]), [0x05, 0xB4, 0x00])


func test_one_write_in_flight_and_newest_target_wins() -> void:
	_bring_up()
	p.ack_last_write()
	p.ack_last_write()
	t.set_target_power(150)
	t.set_target_power(160)
	t.set_target_power(170)
	assert_eq(p.writes.size(), 3)          # 150 in flight, 160 dropped, 170 queued
	p.ack_last_write()
	assert_eq(p.writes.size(), 4)
	assert_eq(p.writes[3].decode_s16(1), 170)
	p.ack_last_write()
	assert_eq(p.writes.size(), 4)


func test_write_timeout_unblocks_queue() -> void:
	_bring_up()
	t.set_target_power(200)
	assert_eq(p.writes.size(), 1)          # request control in flight, never acked
	t.tick(FtmsTrainer.WRITE_TIMEOUT + 0.1)
	assert_eq(p.writes.size(), 2)          # start went out despite the missing ack


func test_telemetry_parsing() -> void:
	_bring_up()
	p.simulate_notify(Gatt.FTMS_INDOOR_BIKE_DATA, PackedByteArray([0x44, 0x00, 0xE8, 0x03, 0xB4, 0x00, 0xF0, 0x00]))
	assert_eq(powers, [240])
	assert_eq(cadences, [90])


func test_power_range_read() -> void:
	_bring_up()
	p.read_completed.emit(Gatt.FTMS_POWER_RANGE, PackedByteArray([0x00, 0x00, 0xD0, 0x07, 0x01, 0x00]))
	assert_eq(t.supported_power_range(), Vector2i(0, 2000))


func test_dropout_reconnects_and_reapplies_target() -> void:
	_bring_up()
	p.ack_last_write()
	p.ack_last_write()
	t.set_target_power(210)
	p.ack_last_write()
	p.simulate_disconnect()
	assert_eq(events, ["connected", "disconnected"])
	assert_true(not t.is_device_connected())
	assert_eq(p.connect_calls, 1)
	t.tick(FtmsTrainer.RECONNECT_DELAY + 0.1)
	assert_eq(p.connect_calls, 2)
	p.simulate_connect()
	p.simulate_services()
	assert_eq(events, ["connected", "disconnected", "connected"])
	var n := p.writes.size()
	p.ack_last_write()   # request control
	p.ack_last_write()   # start
	assert_eq(p.writes.size(), n + 2)
	assert_eq(p.writes[-1].decode_s16(1), 210)   # target re-applied


func test_failed_reconnect_retries() -> void:
	_bring_up()
	p.simulate_disconnect()
	p.fail_next_connect = true
	t.tick(FtmsTrainer.RECONNECT_DELAY + 0.1)
	assert_eq(p.connect_calls, 2)
	t.tick(FtmsTrainer.RECONNECT_DELAY + 0.1)
	assert_eq(p.connect_calls, 2)             # backoff: second wait is doubled
	t.tick(FtmsTrainer.RECONNECT_DELAY + 0.1)
	assert_eq(p.connect_calls, 3)


func test_disconnect_device_stops_reconnecting() -> void:
	_bring_up()
	t.disconnect_device()
	assert_eq(p.disconnect_calls, 1)
	t.tick(FtmsTrainer.RECONNECT_DELAY + 1.0)
	assert_eq(p.connect_calls, 1)


func test_erg_off_sends_sim_grade() -> void:
	_bring_up()
	p.ack_last_write()
	p.ack_last_write()
	t.set_resistance(0.5)
	assert_eq(p.writes[-1][0], Gatt.FtmsOp.SET_SIM_PARAMS)
	assert_eq(p.writes[-1].decode_s16(3), 400)   # 0.5 => 4.00 %


func test_control_refused_is_reported() -> void:
	var msgs: Array[String] = []
	t.status_changed.connect(func(s: String): msgs.append(s))
	_bring_up()
	p.ack_last_write(Gatt.FtmsResult.CONTROL_NOT_PERMITTED)
	assert_true(not t.has_control())
	assert_true(msgs[-1].contains("refused control"))


func test_device_without_ftms_is_not_ready() -> void:
	p.services_to_report = FakePeripheral.hr_services()
	_bring_up()
	assert_true(not t.is_device_connected())
	assert_eq(events, [])


func test_data_silence_is_treated_as_disconnect() -> void:
	_bring_up()
	p.ack_last_write()
	p.ack_last_write()
	t.set_target_power(220)
	p.ack_last_write()
	# Data keeps the watchdog quiet.
	for i in 3:
		t.tick(4.0)
		p.simulate_notify(Gatt.FTMS_INDOOR_BIKE_DATA, PackedByteArray([0x44, 0x00, 0, 0, 0, 0, 0xDC, 0x00]))
	assert_true(t.is_device_connected())
	assert_eq(events, ["connected"])
	# Silence triggers a probe read first...
	p.reads.clear()
	t.tick(FtmsTrainer.DATA_TIMEOUT + 0.1)
	assert_eq(p.reads, [Gatt.FTMS_POWER_RANGE])
	assert_true(t.is_device_connected())
	# ...and an unanswered probe means the link is gone.
	t.tick(FtmsTrainer.PROBE_TIMEOUT + 0.1)
	assert_true(not t.is_device_connected())
	assert_eq(events, ["connected", "disconnected"])
	# ...and the normal reconnect path re-applies the target.
	t.tick(FtmsTrainer.RECONNECT_DELAY + 0.1)
	assert_eq(p.connect_calls, 2)
	p.simulate_connect()
	p.simulate_services()
	p.ack_last_write()
	p.ack_last_write()
	assert_eq(p.writes[-1].decode_s16(1), 220)


func test_answered_probe_keeps_link_alive() -> void:
	_bring_up()
	t.tick(FtmsTrainer.DATA_TIMEOUT + 0.1)
	assert_eq(p.reads.count(Gatt.FTMS_POWER_RANGE), 2)  # one at setup, one probe
	p.read_completed.emit(Gatt.FTMS_POWER_RANGE, PackedByteArray([0, 0, 0xD0, 0x07, 1, 0]))
	t.tick(FtmsTrainer.PROBE_TIMEOUT + 0.1)
	assert_true(t.is_device_connected())
	assert_eq(events, ["connected"])


func test_hung_connect_attempt_is_retried() -> void:
	t.attach(p)
	assert_eq(p.connect_calls, 1)
	t.tick(FtmsTrainer.CONNECT_TIMEOUT + 0.1)       # no connected/failed ever arrives
	t.tick(FtmsTrainer.RECONNECT_DELAY + 0.1)
	assert_eq(p.connect_calls, 2)


func test_route_grade_goes_out_as_sim_grade() -> void:
	_bring_up()
	p.ack_last_write()   # request control
	p.ack_last_write()   # start
	t.set_grade(-3.5)
	assert_eq(p.writes[-1][0], Gatt.FtmsOp.SET_SIM_PARAMS)
	assert_eq(p.writes[-1].decode_s16(3), -350)     # 0.01 % units, downhill negative


## A trainer that drops out says nothing more: the last reading must not stand.
func test_dropout_zeroes_the_readings() -> void:
	_bring_up()
	p.simulate_notify(Gatt.FTMS_INDOOR_BIKE_DATA, PackedByteArray([0x44, 0x00, 0xE8, 0x03, 0xB4, 0x00, 0xF0, 0x00]))
	p.simulate_disconnect()
	assert_eq(powers, [240, 0])
	assert_eq(cadences, [90, 0])


## Another app takes control mid-block: once it is ours again the target is said again.
func test_target_is_resent_once_control_is_back() -> void:
	_bring_up()
	p.ack_last_write()   # request control
	p.ack_last_write()   # start
	t.set_target_power(230)
	p.ack_last_write(Gatt.FtmsResult.CONTROL_NOT_PERMITTED)
	assert_eq(p.writes[-1][0], Gatt.FtmsOp.REQUEST_CONTROL)
	p.ack_last_write()
	assert_eq(p.writes[-1][0], Gatt.FtmsOp.START_RESUME)
	p.ack_last_write()
	assert_eq(p.writes[-1][0], Gatt.FtmsOp.SET_TARGET_POWER)
	assert_eq(p.writes[-1].decode_s16(1), 230)
	var n := p.writes.size()
	p.ack_last_write()
	assert_eq(p.writes.size(), n, "and that is the end of it")


## A trainer that hands control back and still says no is not asked for ever.
func test_control_is_not_asked_back_without_end() -> void:
	_bring_up()
	p.ack_last_write()
	p.ack_last_write()
	t.set_target_power(230)
	for i in 40:
		if p.writes[-1][0] == Gatt.FtmsOp.SET_TARGET_POWER:
			p.ack_last_write(Gatt.FtmsResult.CONTROL_NOT_PERMITTED)
		else:
			p.ack_last_write()
	var n := p.writes.size()
	p.ack_last_write()
	p.ack_last_write()
	assert_true(p.writes.size() <= n + 1, "still writing after %d" % n)


## The backend reports the hang-up mark_lost asked for: said once, not twice.
func test_a_lost_link_is_reported_once() -> void:
	var g := BleAdapter.GdblePeripheral.new()
	g.setup(null, null, "AA:BB", "Trainer")
	var said := [0]
	g.disconnected.connect(func() -> void: said[0] += 1)
	g._on_connected()
	g.mark_lost()
	g._on_disconnected()
	assert_eq(said[0], 1)
	g._needs_rediscovery = false     # seen again, connecting
	g._on_connected()
	g._on_disconnected()
	assert_eq(said[0], 2, "a later drop is still said")


## The first target of a ride can go out before the trainer has said what it can
## hold. Once the range is known a target outside it is said again, clamped:
## the trainer refused the first and would hold its old resistance.
func test_a_target_set_before_the_range_is_known_is_clamped_and_resent() -> void:
	t.set_target_power(1200)
	_bring_up()
	p.ack_last_write()   # request control
	p.ack_last_write()   # start
	assert_eq(p.writes[-1].decode_s16(1), 1200, "the range is not known yet")
	p.ack_last_write(Gatt.FtmsResult.INVALID_PARAMETER)
	var n := p.writes.size()
	p.read_completed.emit(Gatt.FTMS_POWER_RANGE, PackedByteArray([0x32, 0x00, 0x20, 0x03, 0x01, 0x00]))   # 50..800 W
	assert_eq(p.writes.size(), n + 1, "said again")
	assert_eq(p.writes[-1].decode_s16(1), 800)
	p.ack_last_write()
	p.read_completed.emit(Gatt.FTMS_POWER_RANGE, PackedByteArray([0x32, 0x00, 0x20, 0x03, 0x01, 0x00]))
	assert_eq(p.writes.size(), n + 1, "a target already inside the range is not sent twice")
	t.set_target_power(20)
	assert_eq(p.writes[-1].decode_s16(1), 50, "and later ones are clamped as they are set")


## Control taken away with no command of ours waiting (a steady block): the
## trainer says so on Fitness Machine Status, and that alone must bring it back.
func test_control_lost_on_a_steady_block_is_asked_back() -> void:
	_bring_up()
	p.ack_last_write()
	p.ack_last_write()
	t.set_target_power(230)
	p.ack_last_write()
	var n := p.writes.size()
	p.simulate_notify(Gatt.FTMS_STATUS, PackedByteArray([0x08, 0xE6, 0x00]))   # "target power changed": nothing to do
	p.simulate_notify(Gatt.FTMS_STATUS, PackedByteArray([0x12, 0, 0, 0, 0, 0, 0]))   # "simulation parameters changed": nor here
	assert_eq(p.writes.size(), n)
	p.simulate_notify(Gatt.FTMS_STATUS, PackedByteArray([FtmsTrainer.STATUS_CONTROL_LOST]))
	assert_eq(p.writes[-1][0], Gatt.FtmsOp.REQUEST_CONTROL)
	assert_false(t.has_control())
	p.ack_last_write()
	assert_eq(p.writes[-1][0], Gatt.FtmsOp.START_RESUME)
	p.ack_last_write()
	assert_eq(p.writes[-1].decode_s16(1), 230, "the target is said again")
	# A trainer that says "lost" over and over is not answered for ever.
	n = p.writes.size()
	for i in 20:
		p.simulate_notify(Gatt.FTMS_STATUS, PackedByteArray([FtmsTrainer.STATUS_CONTROL_LOST]))
	t.tick(FtmsTrainer.WRITE_TIMEOUT + 0.1)
	t.tick(FtmsTrainer.WRITE_TIMEOUT + 0.1)
	t.tick(FtmsTrainer.WRITE_TIMEOUT + 0.1)
	t.tick(FtmsTrainer.WRITE_TIMEOUT + 0.1)
	assert_true(p.writes.size() <= n + 5, "%d more writes" % (p.writes.size() - n))


## A target whose write fails, or is never acknowledged, is said again: on a
## steady block nothing else would correct the trainer.
func test_a_target_that_fails_to_go_out_is_sent_again() -> void:
	_bring_up()
	p.ack_last_write()
	p.ack_last_write()
	t.set_target_power(240)
	var n := p.writes.size()
	p.operation_failed.emit("write", "radio busy")
	assert_eq(p.writes.size(), n + 1, "sent again after a failed write")
	assert_eq(p.writes[-1].decode_s16(1), 240)
	t.tick(FtmsTrainer.WRITE_TIMEOUT + 0.1)
	assert_eq(p.writes.size(), n + 2, "and after one that was never acknowledged")
	t.tick(FtmsTrainer.WRITE_TIMEOUT + 0.1)
	assert_eq(p.writes.size(), n + 2, "but not for ever")
	# A newer target waiting makes the lost one old news.
	t.set_target_power(250)
	p.ack_last_write()
	t.set_target_power(260)
	t.set_target_power(270)                # 260 in flight, 270 waiting
	n = p.writes.size()
	p.operation_failed.emit("write", "radio busy")
	assert_eq(p.writes.size(), n + 1)
	assert_eq(p.writes[-1].decode_s16(1), 270, "the newer target goes, the lost one is not repeated")


## A bike without ERG need not have a power range to read. The "are you there"
## read then goes to Fitness Machine Feature, which every FTMS machine has; a
## read of something that is not there fails at once and looked like a dead link.
func test_the_probe_reads_something_the_trainer_has() -> void:
	p.services_to_report = [{"uuid": Gatt.FTMS_SERVICE, "characteristics": [
		{"uuid": Gatt.FTMS_CONTROL_POINT, "properties": {"write": true, "indicate": true}},
		{"uuid": Gatt.FTMS_INDOOR_BIKE_DATA, "properties": {"notify": true}},
		{"uuid": "2acc", "properties": {"read": true}}]}]
	_bring_up()
	p.reads.clear()
	t.tick(FtmsTrainer.DATA_TIMEOUT + 0.1)
	assert_eq(p.reads, [Gatt.FTMS_FEATURE])
	p.read_completed.emit(Gatt.FTMS_FEATURE, PackedByteArray([0, 0, 0, 0, 0, 0, 0, 0]))
	t.tick(FtmsTrainer.PROBE_TIMEOUT + 0.1)
	assert_true(t.is_device_connected(), "an answer keeps the link")
	assert_eq(events, ["connected"])


## A packet that arrives after the link dropped must not put the old watts back.
func test_a_late_packet_after_a_dropout_is_ignored() -> void:
	_bring_up()
	p.simulate_notify(Gatt.FTMS_INDOOR_BIKE_DATA, PackedByteArray([0x44, 0x00, 0xE8, 0x03, 0xB4, 0x00, 0xF0, 0x00]))
	p.simulate_disconnect()
	p.simulate_notify(Gatt.FTMS_INDOOR_BIKE_DATA, PackedByteArray([0x44, 0x00, 0xE8, 0x03, 0xB4, 0x00, 0xF0, 0x00]))
	assert_eq(powers, [240, 0])
	assert_eq(cadences, [90, 0])


## Forgotten while a connect was on its way: when it lands, hang up.
func test_a_connect_that_lands_after_forgetting_is_hung_up() -> void:
	t.attach(p)
	t.disconnect_device()
	var hung := p.disconnect_calls
	p.simulate_connect()
	assert_eq(p.disconnect_calls, hung + 1)
	assert_eq(p.discover_calls, 0, "and nothing is set up")
	assert_false(p.is_peripheral_connected())
