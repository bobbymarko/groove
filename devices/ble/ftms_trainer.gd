class_name FtmsTrainer
extends Trainer
## Smart trainer over the Bluetooth Fitness Machine Service. Owns one
## BlePeripheral, runs the FTMS control handshake, serializes Control Point
## writes (one in flight, until the write itself is acknowledged), and reconnects on its own
## after a dropout, re-applying the last target so the ride carries on.

const RECONNECT_DELAY := 3.0
const RECONNECT_MAX := 30.0
## A connect attempt that neither succeeds nor fails in this long is retried.
const CONNECT_TIMEOUT := 20.0
const WRITE_TIMEOUT := 2.5
## Trainers stream Indoor Bike Data about once a second even at rest. Silence
## this long means the link is gone, whether or not the backend says so.
const DATA_TIMEOUT := 6.0
## After DATA_TIMEOUT of silence, a read is issued; if it gets no answer in this
## long the link is declared lost.
const PROBE_TIMEOUT := 3.0
## Times in a row control is asked back and the refused target said again, before
## giving up until the next target (a trainer that grants control and still says no).
const CONTROL_RETRIES := 3

var peripheral: BlePeripheral
var auto_reconnect := true

var _want_connection := false
var _setup_done := false
var _has_control := false
var _target := -1          # last ERG target, -1 = none
var _grade := NAN          # last sim grade (ERG off), NAN = none
var _queue: Array[PackedByteArray] = []
var _in_flight := false
var _write_elapsed := 0.0
var _reconnect_wait := 0.0
var _reconnect_attempts := 0
var _connecting_elapsed := 0.0
var _power_range := Vector2i(0, 0)
var _since_data := 0.0
var _probing := false
var _probe_elapsed := 0.0
var _resend_after_control := false   # control was taken away: say the target again once it is back
var _control_retries := 0
var _sent := PackedByteArray()       # the command in flight, kept so a target that fails to go out can be said again
var _write_retries := 0
## Times a target whose write failed or was never acknowledged is sent again.
const WRITE_RETRIES := 2
## Fitness Machine Status (0x2ADA) codes that mean our control is gone.
const STATUS_RESET := 0x01
const STATUS_CONTROL_LOST := 0xFF
## Set true to print raw Indoor Bike Data packets when their values change.
var debug_telemetry := false
var _debug_packets := 0
var _debug_last := ""


func attach(p: BlePeripheral) -> void:
	peripheral = p
	p.connected.connect(_on_connected)
	p.disconnected.connect(_on_disconnected)
	p.connection_failed.connect(_on_connection_failed)
	p.services_discovered.connect(_on_services)
	p.notified.connect(_on_notified)
	p.read_completed.connect(_on_read)
	p.write_completed.connect(_on_written)
	p.operation_failed.connect(_on_failed)
	_want_connection = true
	if p.is_peripheral_connected():
		if p.get_services().is_empty():
			p.discover_services()
		else:
			_on_services(p.get_services())
	else:
		p.connect_peripheral()
		_connecting_elapsed = 0.0


# --- Trainer interface ---------------------------------------------------------

func display_name() -> String:
	return peripheral.name if peripheral != null and peripheral.name != "" else "Trainer"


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
## heart rate in one, when only the trainer role is let go: the link is the
## heart rate's too. Our handlers come off (this node lives to the end of the
## frame and a packet could still reach _send_next), and the trainer is told to
## let go of its resistance, as hanging up would have made it.
func let_go() -> void:
	_want_connection = false
	_reconnect_wait = 0.0
	var p := peripheral
	if p == null:
		return
	if _setup_done and p.is_peripheral_connected():
		if _target > 0:
			p.write(Gatt.FTMS_SERVICE, Gatt.FTMS_CONTROL_POINT, Gatt.ftms_set_target_power(0), true)
		elif not is_nan(_grade):
			p.write(Gatt.FTMS_SERVICE, Gatt.FTMS_CONTROL_POINT, Gatt.ftms_set_sim_grade(0.0), true)
		p.unsubscribe(Gatt.FTMS_SERVICE, Gatt.FTMS_CONTROL_POINT)
		p.unsubscribe(Gatt.FTMS_SERVICE, Gatt.FTMS_INDOOR_BIKE_DATA)
		p.unsubscribe(Gatt.FTMS_SERVICE, Gatt.FTMS_STATUS)
	_setup_done = false
	_has_control = false
	_in_flight = false
	_queue.clear()
	for sig: Signal in [p.connected, p.disconnected, p.connection_failed, p.services_discovered, p.notified, p.read_completed, p.write_completed, p.operation_failed]:
		for c in sig.get_connections():
			if c.callable.get_object() == self:
				sig.disconnect(c.callable)
	peripheral = null


func is_device_connected() -> bool:
	return peripheral != null and peripheral.is_peripheral_connected() and _setup_done


func set_target_power(watts: int) -> void:
	_target = maxi(watts, 0)
	# Keep a real target inside what the trainer said it can hold; 0 stays 0
	# (it means "let go"). A range of 0..0 means the trainer never told us.
	if _target > 0 and _power_range.y > 0:
		_target = clampi(_target, _power_range.x, _power_range.y)
	_grade = NAN
	if _setup_done:
		_enqueue(Gatt.ftms_set_target_power(_target))


## ERG off: emulate a hill. level 0..1 maps to a 0–8 % grade.
func set_resistance(level: float) -> void:
	_grade = clampf(level, 0.0, 1.0) * 8.0
	_target = -1
	if _setup_done:
		_enqueue(Gatt.ftms_set_sim_grade(_grade))


## Free ride on a route: the real grade (scaled by the hill feel) as an FTMS sim grade.
func set_grade(percent: float) -> void:
	_grade = clampf(percent, -40.0, 40.0)
	_target = -1
	if _setup_done:
		_enqueue(Gatt.ftms_set_sim_grade(_grade))


func supported_power_range() -> Vector2i:
	return _power_range


func has_control() -> bool:
	return _has_control


# --- peripheral events ---------------------------------------------------------

func _on_connected() -> void:
	if not _want_connection:
		# Forgotten while the connect was on its way: hang up, or the trainer
		# stays connected to this computer with nothing in Groove listening.
		peripheral.disconnect_peripheral()
		return
	status_changed.emit("Connected to %s, discovering services" % display_name())
	peripheral.discover_services()


func _on_services(_services: Array) -> void:
	if not peripheral.has_service(Gatt.FTMS_SERVICE):
		status_changed.emit("%s has no Fitness Machine service" % display_name())
		return
	peripheral.subscribe(Gatt.FTMS_SERVICE, Gatt.FTMS_CONTROL_POINT)
	peripheral.subscribe(Gatt.FTMS_SERVICE, Gatt.FTMS_INDOOR_BIKE_DATA)
	peripheral.subscribe(Gatt.FTMS_SERVICE, Gatt.FTMS_STATUS)
	peripheral.read(Gatt.FTMS_SERVICE, Gatt.FTMS_POWER_RANGE)
	_queue.clear()
	_in_flight = false
	_has_control = false
	_setup_done = true
	_reconnect_attempts = 0
	_since_data = 0.0
	_probing = false
	_resend_after_control = false
	_control_retries = 0
	_write_retries = 0
	_enqueue(Gatt.ftms_request_control())
	_enqueue(Gatt.ftms_start())
	_enqueue_target()
	status_changed.emit("%s ready" % display_name())
	connected.emit()


func _on_disconnected() -> void:
	var was_ready := _setup_done
	_setup_done = false
	_has_control = false
	_in_flight = false
	_queue.clear()
	if was_ready:
		# Nothing more will be heard: without these the last reading stands, on
		# the screen and in the ride file, for as long as the trainer is away.
		power_changed.emit(0)
		cadence_changed.emit(0)
		speed_changed.emit(0.0)
		disconnected.emit()
	if _want_connection and auto_reconnect:
		_schedule_reconnect()
		status_changed.emit("%s disconnected, reconnecting…" % display_name())
	else:
		status_changed.emit("%s disconnected" % display_name())


func _on_connection_failed(err: String) -> void:
	status_changed.emit("Connection failed: %s" % err)
	if _want_connection and auto_reconnect:
		_schedule_reconnect()


func _on_notified(char_uuid: String, data: PackedByteArray) -> void:
	if not _setup_done:
		return       # a packet still on its way when the link dropped: the zeros just sent must stand
	_since_data = 0.0
	match char_uuid:
		Gatt.FTMS_STATUS:
			# Another app took the trainer over, or it reset itself. No command of
			# ours is waiting to be refused, so on a steady block nothing would
			# notice for many minutes: ask for control back and say the target again.
			if data.size() > 0 and data[0] in [STATUS_RESET, STATUS_CONTROL_LOST] and _control_retries < CONTROL_RETRIES:
				_control_retries += 1
				_has_control = false
				_resend_after_control = true
				_enqueue(Gatt.ftms_request_control())
		Gatt.FTMS_INDOOR_BIKE_DATA:
			var r := Gatt.parse_indoor_bike_data(data)
			if debug_telemetry:
				_debug_packets += 1
				var key := "%s/%s" % [str(r.get("cadence_rpm", "")), str(r.get("power_w", ""))]
				if _debug_packets <= 3 or key != _debug_last:
					_debug_last = key
					print("[ftms] ibd %s -> %s" % [_hex(data), str(r)])
			if r.has("power_w"):
				power_changed.emit(int(r.power_w))
			if r.has("cadence_rpm"):
				cadence_changed.emit(int(round(r.cadence_rpm)))
			if r.has("speed_kph"):
				speed_changed.emit(float(r.speed_kph))
		Gatt.FTMS_CONTROL_POINT:
			var resp := Gatt.parse_control_response(data)
			if resp.is_empty():
				return
			if resp.op == Gatt.FtmsOp.REQUEST_CONTROL:
				_has_control = resp.ok
				if not resp.ok:
					_resend_after_control = false
					status_changed.emit("Trainer refused control: %s" % Gatt.result_name(resp.result))
				elif _resend_after_control:
					# Control is back: the target refused meanwhile is said again, or the
					# trainer holds the old resistance until the workout next changes it.
					_resend_after_control = false
					_enqueue(Gatt.ftms_start())
					_enqueue_target()
			elif not resp.ok:
				status_changed.emit("Trainer rejected command 0x%02X: %s" % [resp.op, Gatt.result_name(resp.result)])
				if resp.result == Gatt.FtmsResult.CONTROL_NOT_PERMITTED:
					if _control_retries < CONTROL_RETRIES:
						_control_retries += 1
						_resend_after_control = true
					_enqueue(Gatt.ftms_request_control())
			elif resp.op in [Gatt.FtmsOp.SET_TARGET_POWER, Gatt.FtmsOp.SET_SIM_PARAMS]:
				_control_retries = 0     # a target taken: the next refusal starts counting afresh


func _on_read(char_uuid: String, data: PackedByteArray) -> void:
	if char_uuid == Gatt.FTMS_FEATURE:
		_probing = false
		_since_data = 0.0
	elif char_uuid == Gatt.FTMS_POWER_RANGE:
		_probing = false
		_since_data = 0.0
		var r := Gatt.parse_power_range(data)
		if not r.is_empty():
			_power_range = Vector2i(r.min, r.max)
			# A target set before the range was known went out as it was. If it
			# is outside the range the trainer refused it and holds its old
			# resistance: say it again, clamped.
			if _target > 0 and _power_range.y > 0:
				var inside := clampi(_target, _power_range.x, _power_range.y)
				if inside != _target:
					_target = inside
					if _setup_done:
						_enqueue(Gatt.ftms_set_target_power(_target))


func _on_written(char_uuid: String) -> void:
	if char_uuid == Gatt.FTMS_CONTROL_POINT:
		_in_flight = false
		_write_retries = 0
		_send_next()


func _on_failed(operation: String, err: String) -> void:
	status_changed.emit("%s failed: %s" % [operation, err])
	if operation == "write":
		_write_lost()
	elif operation == "read" and _probing:
		_lost()


# --- write queue and timers ------------------------------------------------------

## The last target asked for, ERG or grade, if there is one.
func _enqueue_target() -> void:
	if _target >= 0:
		_enqueue(Gatt.ftms_set_target_power(_target))
	elif not is_nan(_grade):
		_enqueue(Gatt.ftms_set_sim_grade(_grade))


## The write in flight failed or was never acknowledged. A lost target is put
## back (a few times at most), unless a newer one is already waiting: otherwise
## the trainer holds the old resistance until the workout next changes it,
## which on a steady block is the whole block.
func _write_lost() -> void:
	_in_flight = false
	if _sent.size() > 0 and _sent[0] in [Gatt.FtmsOp.SET_TARGET_POWER, Gatt.FtmsOp.SET_SIM_PARAMS] and _write_retries < WRITE_RETRIES:
		var newer := false
		for c in _queue:
			if c[0] in [Gatt.FtmsOp.SET_TARGET_POWER, Gatt.FtmsOp.SET_SIM_PARAMS]:
				newer = true
		if not newer:
			_write_retries += 1
			_queue.push_front(_sent)
	_send_next()


## What to read to ask "are you still there": the power range where the trainer
## lists it, else Fitness Machine Feature, which every FTMS machine must have
## (a bike without ERG need not have a power range, and a read of something
## that is not there fails at once and would look like a dead link).
func _probe_char() -> String:
	var listed := false
	for s in peripheral.get_services():
		if s.get("uuid", "") != Gatt.FTMS_SERVICE:
			continue
		for c in s.get("characteristics", []):
			listed = true
			if c.get("uuid", "") == Gatt.FTMS_POWER_RANGE:
				return Gatt.FTMS_POWER_RANGE
	return Gatt.FTMS_FEATURE if listed else Gatt.FTMS_POWER_RANGE


func _enqueue(cmd: PackedByteArray) -> void:
	# A newer target supersedes any queued target of the same opcode.
	for i in range(_queue.size() - 1, -1, -1):
		if _queue[i][0] == cmd[0] and cmd[0] != Gatt.FtmsOp.REQUEST_CONTROL:
			_queue.remove_at(i)
	_queue.append(cmd)
	_send_next()


func _send_next() -> void:
	if _in_flight or _queue.is_empty() or not _setup_done:
		return
	var cmd: PackedByteArray = _queue.pop_front()
	_sent = cmd
	_in_flight = true
	_write_elapsed = 0.0
	peripheral.write(Gatt.FTMS_SERVICE, Gatt.FTMS_CONTROL_POINT, cmd, true)


func _process(delta: float) -> void:
	tick(delta)


## Time-driven bookkeeping. Public so tests can drive it without a scene tree.
func tick(delta: float) -> void:
	if _setup_done:
		_since_data += delta
		if _probing:
			_probe_elapsed += delta
			if _probe_elapsed > PROBE_TIMEOUT:
				status_changed.emit("%s: no data for %d s and no reply to a probe, treating as disconnected" % [display_name(), int(DATA_TIMEOUT + PROBE_TIMEOUT)])
				_lost()
		elif _since_data > DATA_TIMEOUT:
			_probing = true
			_probe_elapsed = 0.0
			peripheral.read(Gatt.FTMS_SERVICE, _probe_char())
	if _in_flight:
		_write_elapsed += delta
		if _write_elapsed > WRITE_TIMEOUT:
			_write_lost()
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


func _lost() -> void:
	_probing = false
	peripheral.mark_lost()


static func _hex(b: PackedByteArray) -> String:
	var parts: Array[String] = []
	for x in b:
		parts.append("%02x" % x)
	return " ".join(parts)
