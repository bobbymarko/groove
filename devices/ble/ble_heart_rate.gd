class_name BleHeartRate
extends HeartRateSensor
## Heart-rate strap over the Bluetooth Heart Rate Service, with auto-reconnect.

const RECONNECT_DELAY := 3.0
const RECONNECT_MAX := 30.0
## A connect attempt that neither succeeds nor fails in this long is retried.
const CONNECT_TIMEOUT := 20.0
const DATA_TIMEOUT := 10.0

var peripheral: BlePeripheral
var auto_reconnect := true

var _want_connection := false
var _ready_flag := false
var _reconnect_wait := 0.0
var _reconnect_attempts := 0
var _connecting_elapsed := 0.0
var _since_data := 0.0


func attach(p: BlePeripheral) -> void:
	peripheral = p
	p.connected.connect(_on_connected)
	p.disconnected.connect(_on_disconnected)
	p.connection_failed.connect(func(_e: String) -> void: if _want_connection and auto_reconnect: _schedule_reconnect())
	p.services_discovered.connect(_on_services)
	p.notified.connect(_on_notified)
	_want_connection = true
	if p.is_peripheral_connected():
		if p.get_services().is_empty():
			p.discover_services()
		else:
			_on_services(p.get_services())
	else:
		p.connect_peripheral()
		_connecting_elapsed = 0.0


func display_name() -> String:
	return peripheral.name if peripheral != null and peripheral.name != "" else "Heart rate"


func connect_device() -> void:
	_want_connection = true
	if peripheral != null and not peripheral.is_peripheral_connected():
		peripheral.connect_peripheral()
		_connecting_elapsed = 0.0


func disconnect_device() -> void:
	_want_connection = false
	_reconnect_wait = 0.0
	if peripheral != null:
		peripheral.disconnect_peripheral()


## Stop using the device without hanging up. For a bike that is trainer and
## heart rate in one, when only the heart-rate role is let go: the link is the
## trainer's too. Our handlers come off, so nothing of ours answers its events.
func let_go() -> void:
	_want_connection = false
	_reconnect_wait = 0.0
	var p := peripheral
	if p == null:
		return
	if _ready_flag and p.is_peripheral_connected():
		p.unsubscribe(Gatt.HEART_RATE_SERVICE, Gatt.HEART_RATE_MEASUREMENT)
	_ready_flag = false
	for sig: Signal in [p.connected, p.disconnected, p.connection_failed, p.services_discovered, p.notified]:
		for c in sig.get_connections():
			if c.callable.get_object() == self:
				sig.disconnect(c.callable)
	peripheral = null


func is_device_connected() -> bool:
	return peripheral != null and peripheral.is_peripheral_connected() and _ready_flag


func _on_connected() -> void:
	if not _want_connection:
		peripheral.disconnect_peripheral()   # forgotten while the connect was on its way: do not leave it connected and unheard
		return
	peripheral.discover_services()


func _on_services(_services: Array) -> void:
	if not peripheral.has_service(Gatt.HEART_RATE_SERVICE):
		return
	peripheral.subscribe(Gatt.HEART_RATE_SERVICE, Gatt.HEART_RATE_MEASUREMENT)
	_ready_flag = true
	_reconnect_attempts = 0
	_since_data = 0.0
	connected.emit()


func _on_disconnected() -> void:
	var was_ready := _ready_flag
	_ready_flag = false
	if was_ready:
		heart_rate_changed.emit(0)   # or the last beat stands for the rest of the ride (0 is "none" in the ride file)
		disconnected.emit()
	if _want_connection and auto_reconnect:
		_schedule_reconnect()


func _on_notified(char_uuid: String, data: PackedByteArray) -> void:
	if not _ready_flag:
		return       # a beat still on its way when the link dropped: the "none" just sent must stand
	_since_data = 0.0
	if char_uuid == Gatt.HEART_RATE_MEASUREMENT:
		var bpm := Gatt.parse_heart_rate(data)
		if bpm >= 0:
			heart_rate_changed.emit(bpm)


func _process(delta: float) -> void:
	tick(delta)


func tick(delta: float) -> void:
	if _ready_flag:
		_since_data += delta
		if _since_data > DATA_TIMEOUT:
			peripheral.mark_lost()
	if _reconnect_wait > 0.0:
		_reconnect_wait -= delta
		if _reconnect_wait <= 0.0 and _want_connection and peripheral != null and not peripheral.is_peripheral_connected():
			peripheral.connect_peripheral()
			_connecting_elapsed = 0.0
	elif _want_connection and peripheral != null and not peripheral.is_peripheral_connected():
		_connecting_elapsed += delta
		if _connecting_elapsed > CONNECT_TIMEOUT:
			_connecting_elapsed = 0.0
			status_changed.emit("%s: connection attempt timed out, retrying" % display_name())
			_schedule_reconnect()


func _schedule_reconnect() -> void:
	_reconnect_wait = minf(RECONNECT_DELAY * pow(2.0, _reconnect_attempts), RECONNECT_MAX)
	_reconnect_attempts += 1
