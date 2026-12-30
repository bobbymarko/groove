extends TestCase

var p: FakePeripheral
var hr: BleHeartRate
var bpms: Array[int] = []


func setup() -> void:
	p = FakePeripheral.new()
	p.services_to_report = FakePeripheral.hr_services()
	hr = BleHeartRate.new()
	hr.heart_rate_changed.connect(func(b: int): bpms.append(b))
	bpms.clear()


func teardown() -> void:
	hr.free()


func test_subscribes_and_reports() -> void:
	hr.attach(p)
	p.simulate_connect()
	p.simulate_services()
	assert_true(hr.is_device_connected())
	assert_eq(p.subscribes, [Gatt.HEART_RATE_MEASUREMENT])
	p.simulate_notify(Gatt.HEART_RATE_MEASUREMENT, PackedByteArray([0x00, 0x8C]))
	assert_eq(bpms, [140])


func test_reconnects_after_dropout() -> void:
	hr.attach(p)
	p.simulate_connect()
	p.simulate_services()
	p.simulate_disconnect()
	assert_true(not hr.is_device_connected())
	hr.tick(BleHeartRate.RECONNECT_DELAY + 0.1)
	assert_eq(p.connect_calls, 2)


func test_data_silence_is_treated_as_disconnect() -> void:
	var events: Array[String] = []
	hr.disconnected.connect(func(): events.append("disconnected"))
	hr.attach(p)
	p.simulate_connect()
	p.simulate_services()
	hr.tick(BleHeartRate.DATA_TIMEOUT + 0.1)
	assert_true(not hr.is_device_connected())
	assert_eq(events, ["disconnected"])
	hr.tick(BleHeartRate.RECONNECT_DELAY + 0.1)
	assert_eq(p.connect_calls, 2)


## A strap whose battery dies must not leave its last beat on the ride.
func test_dropout_reports_no_heart_rate() -> void:
	hr.attach(p)
	p.simulate_connect()
	p.simulate_services()
	p.simulate_notify(Gatt.HEART_RATE_MEASUREMENT, PackedByteArray([0x00, 0xA5]))
	p.simulate_disconnect()
	assert_eq(bpms, [165, 0])


## A beat that arrives after the link dropped must not undo the "none" just sent.
func test_a_late_beat_after_a_dropout_is_ignored() -> void:
	hr.attach(p)
	p.simulate_connect()
	p.simulate_services()
	p.simulate_notify(Gatt.HEART_RATE_MEASUREMENT, PackedByteArray([0x00, 0xA5]))
	p.simulate_disconnect()
	p.simulate_notify(Gatt.HEART_RATE_MEASUREMENT, PackedByteArray([0x00, 0xA5]))
	assert_eq(bpms, [165, 0])


## A strap that says it is off the skin gives no reading, not the noise it counts.
func test_no_skin_contact_is_no_reading() -> void:
	hr.attach(p)
	p.simulate_connect()
	p.simulate_services()
	p.simulate_notify(Gatt.HEART_RATE_MEASUREMENT, PackedByteArray([0x06, 0x8C]))   # contact sensed
	p.simulate_notify(Gatt.HEART_RATE_MEASUREMENT, PackedByteArray([0x04, 0x37]))   # can sense contact, and has none
	assert_eq(bpms, [140, 0])


## Forgotten while a connect was on its way: when it lands, hang up.
func test_a_connect_that_lands_after_forgetting_is_hung_up() -> void:
	hr.attach(p)
	hr.disconnect_device()
	var hung := p.disconnect_calls
	p.simulate_connect()
	assert_eq(p.disconnect_calls, hung + 1)
	assert_eq(p.discover_calls, 0)
