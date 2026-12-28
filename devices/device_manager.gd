extends Node
## Autoload "Devices". Owns the Bluetooth adapter, the active trainer and
## heart-rate sensor, pairing, remembered devices, and the simulator fallback.
## UI talks to this; it never touches Bluetooth directly.

signal adapter_state_changed(ok: bool, error: String)
signal scan_state_changed(scanning: bool)
signal device_found(info: Dictionary)          ## {address, name, rssi}
signal trainer_changed(trainer: Trainer)
signal heart_rate_sensor_changed(sensor: HeartRateSensor)
signal status(text: String)

const DEVICES_PATH := "user://devices.cfg"
const AUTO_CONNECT_SCAN_SECONDS := 20.0
## A remembered device that is not yet connected (strap put on after launch,
## trainer powered up late) is looked for again every RESCAN_EVERY seconds.
const RESCAN_EVERY := 15.0
const RESCAN_EAGER := 12           ## searches at the normal pace before easing off (with a trainer connected)
var _rescan_misses := 0            ## searches that found nothing since the trainer came on the line
const RESCAN_SECONDS := 10.0
## A pairing try that neither connects nor fails in this long is given up, as a
## failed one is: or the device stays "Connecting…" and cannot be tried again.
const PAIR_TIMEOUT := 30.0

var trainer: Trainer
var heart_rate: HeartRateSensor
var adapter: BleAdapter
var discovered: Dictionary = {}     ## address -> info
var remembered: Dictionary = {}     ## role ("trainer"|"heart_rate") -> {address, name}

var _pending: Dictionary = {}       ## address -> BlePeripheral being probed
var _probe_hooks: Dictionary = {}   ## BlePeripheral being probed -> its three pairing hooks
var _probe_age: Dictionary = {}     ## BlePeripheral being probed -> seconds it has been tried for
var _given_up: Dictionary = {}      ## address -> [BlePeripheral, hook]: a try that timed out, still watched in case it connects after all
var _adapter_ok := false
var _adapter_error := ""
var _rescan_wait := RESCAN_EVERY


func _ready() -> void:
	_load_remembered()
	status.connect(func(s: String) -> void: print("[devices] ", s))
	if DisplayServer.get_name() == "headless" or OS.get_cmdline_user_args().has("no-radio"):
		return  # tests and tooling: never touch the radio
	adapter = BleAdapter.new()
	adapter.name = "BleAdapter"
	add_child(adapter)
	adapter.ready_changed.connect(_on_adapter_ready)
	adapter.device_found.connect(_on_device_found)
	adapter.scan_started.connect(func() -> void: scan_state_changed.emit(true))
	adapter.scan_stopped.connect(func() -> void: scan_state_changed.emit(false))
	adapter.adapter_error.connect(func(m: String) -> void: status.emit("Bluetooth: " + m))
	adapter.initialize()


func _process(delta: float) -> void:
	_tick_probes(delta)
	if adapter != null:
		# With the trainer on the line the adapter eases off its own search for
		# a device that dropped out (a strap whose battery died mid-ride).
		adapter.spare_radio = trainer is FtmsTrainer and trainer.is_device_connected()
	# Background search for remembered devices that have not turned up, for as
	# long as the app runs: pairing once should mean never opening Devices again.
	# Not while the simulator is chosen: a real trainer turning up must not replace it mid-ride.
	if adapter == null or not _adapter_ok or remembered.is_empty() or _all_remembered_connected() or trainer is SimulatedTrainer:
		_rescan_wait = RESCAN_EVERY
		_rescan_misses = 0
		return
	if adapter.is_scanning():
		return
	_rescan_wait -= delta
	if _rescan_wait <= 0.0:
		# With the trainer already on the line, a strap left at home is not
		# worth scanning for all ride long: scanning shares the radio with the
		# trainer's link. After a few minutes of looking, look less often. The
		# count only runs while a trainer is ours: searches made before it
		# turned up must not use the eager ones up, or a strap put on with the
		# trainer is looked for at the slow pace from the start.
		_rescan_misses = _rescan_misses + 1 if trainer is FtmsTrainer else 0
		var slow := _rescan_misses > RESCAN_EAGER
		_rescan_wait = RESCAN_EVERY * (3.0 if slow else 1.0)
		var missing: Array[String] = []
		for role in remembered:
			if (role == "trainer" and not (trainer is FtmsTrainer)) or (role == "heart_rate" and not (heart_rate is BleHeartRate)):
				missing.append(str(remembered[role].get("name", role)))
		status.emit("Looking for %s…" % " and ".join(missing))
		adapter.start_scan(RESCAN_SECONDS)


# --- queries ---------------------------------------------------------------------

func adapter_ready() -> bool:
	return _adapter_ok


func adapter_error() -> String:
	return _adapter_error


func is_scanning() -> bool:
	return adapter != null and adapter.is_scanning()


func has_trainer() -> bool:
	return trainer != null and trainer.is_device_connected()


func has_real_trainer() -> bool:
	return trainer != null and trainer is FtmsTrainer


func real_trainer_ready() -> bool:
	return has_real_trainer() and trainer.is_device_connected()


func is_pairing(address: String) -> bool:
	return _pending.has(address)


func role_of(address: String) -> String:
	for role in remembered:
		if remembered[role].get("address", "") == address:
			return role
	return ""


# --- scanning and pairing --------------------------------------------------------

func start_scan(seconds := 15.0) -> void:
	if adapter == null or not _adapter_ok:
		status.emit("Bluetooth is not available" if _adapter_error == "" else _adapter_error)
		return
	adapter.start_scan(seconds)


func stop_scan() -> void:
	if adapter != null:
		adapter.stop_scan()


## Connect to a discovered device and assign it to whatever roles its services
## support (FTMS => trainer, Heart Rate => heart rate).
func pair(address: String) -> void:
	if adapter == null or _pending.has(address):
		return
	_forget_given_up(address)        # (the backend has one device per address: the old try must not hear this one connect)
	var info: Dictionary = discovered.get(address, {})
	var p := adapter.open(address, str(info.get("name", "")))
	_pending[address] = p
	status.emit("Connecting to %s…" % (p.name if p.name != "" else address))
	# Probe hooks: after roles are assigned the profile objects own the
	# peripheral's lifecycle, including reconnects. All three come off together
	# on either outcome: one left on a failed try keeps that peripheral alive
	# and answering when the next try's connects (the backend has one device
	# per address), and the trainer would be built twice and dropped once.
	var hooks: Array[Callable] = [_probe_connected.bind(p), _probe_failed.bind(p), _probe_services.bind(p)]
	_probe_hooks[p] = hooks
	_probe_age[p] = 0.0
	p.connected.connect(hooks[0])
	p.connection_failed.connect(hooks[1])
	p.services_discovered.connect(hooks[2])
	p.connect_peripheral()


## Pairing tries that have had no answer for PAIR_TIMEOUT end as failed ones do.
## Public in effect for tests, which drive it without a scene tree.
func _tick_probes(delta: float) -> void:
	if _probe_age.is_empty():
		return                               # nearly always: nothing is being paired
	for p: BlePeripheral in _probe_age.keys():
		_probe_age[p] += minf(delta, 1.0)    # (a long frame, a screen being built, is not the device's silence)
		if _probe_age[p] > PAIR_TIMEOUT:
			p.disconnect_peripheral()        # hangs up if it had connected, and stops waiting for it to reappear
			_probe_failed("no answer", p)
			# A connect still on its way cannot be called back. If it lands after
			# all, hang up then: left connected with nothing listening, the
			# device stops advertising and is not found again until a restart.
			_forget_given_up(p.address)
			var hook := _hang_up_late.bind(p)
			_given_up[p.address] = [p, hook]
			p.connected.connect(hook)


func _hang_up_late(p: BlePeripheral) -> void:
	_forget_given_up(p.address)
	p.disconnect_peripheral()


func _forget_given_up(address: String) -> void:
	var was: Array = _given_up.get(address, [])
	_given_up.erase(address)
	if was.size() == 2 and was[0].connected.is_connected(was[1]):
		was[0].connected.disconnect(was[1])


func _probe_connected(p: BlePeripheral) -> void:
	p.discover_services()


func _probe_failed(err: String, p: BlePeripheral) -> void:
	_end_probe(p)
	if _pending.get(p.address) == p:
		_pending.erase(p.address)
	status.emit("Could not connect to %s: %s" % [p.name, err])


func _probe_services(_services: Array, p: BlePeripheral) -> void:
	_end_probe(p)
	if _pending.get(p.address) != p:
		return                       # a try given up on: the one after it has the device
	_assign_roles(p)


func _end_probe(p: BlePeripheral) -> void:
	var hooks: Array = _probe_hooks.get(p, [])
	_probe_hooks.erase(p)
	_probe_age.erase(p)
	if hooks.size() == 3:
		p.connected.disconnect(hooks[0])
		p.connection_failed.disconnect(hooks[1])
		p.services_discovered.disconnect(hooks[2])


func forget(role: String) -> void:
	remembered.erase(role)
	_save_remembered()
	match role:
		"trainer":
			if trainer is FtmsTrainer:
				_drop_trainer()
		"heart_rate":
			if heart_rate is BleHeartRate:
				_drop_heart_rate()


func use_simulated_devices() -> void:
	var fresh := not (trainer is SimulatedTrainer)
	if fresh:
		_drop_trainer()
		var t := SimulatedTrainer.new()
		t.name = "SimulatedTrainer"
		add_child(t)
		trainer = t
		t.connect_device()
		trainer_changed.emit(trainer)
	# (A pretend heart rate already following this trainer stays: remaking it
	# restarts its pulse from resting and tells every listener twice.)
	if heart_rate == null or (fresh and heart_rate is SimulatedHeartRate):
		_drop_heart_rate()
		var hr := SimulatedHeartRate.new()
		hr.name = "SimulatedHeartRate"
		add_child(hr)
		hr.follow(trainer)
		heart_rate = hr
		hr.connect_device()
		heart_rate_sensor_changed.emit(heart_rate)
	status.emit("Using simulated trainer")


# --- internals -------------------------------------------------------------------

func _on_adapter_ready(ok: bool, error: String) -> void:
	_adapter_ok = ok
	_adapter_error = error
	adapter_state_changed.emit(ok, error)
	if ok and not remembered.is_empty():
		status.emit("Looking for your devices…")
		adapter.start_scan(AUTO_CONNECT_SCAN_SECONDS)
	elif not ok:
		status.emit("Bluetooth unavailable: " + error)


func _on_device_found(info: Dictionary) -> void:
	var address: String = info.address
	discovered[address] = info
	device_found.emit(info)
	# Auto-connect remembered devices whose role is still empty. A chosen
	# simulator counts as filled: the trainer turning up must not replace it
	# mid-ride (the background rescan already holds back; this covers the
	# search that starts with the app). Pairing from Devices still works.
	var role := role_of(address)
	if role == "":
		return
	var slot_free := (role == "trainer" and not (trainer is FtmsTrainer) and not (trainer is SimulatedTrainer)) \
		or (role == "heart_rate" and not (heart_rate is BleHeartRate))
	if slot_free and not _pending.has(address):
		pair(address)


func _assign_roles(p: BlePeripheral) -> void:
	_pending.erase(p.address)
	var assigned: Array[String] = []
	if p.has_service(Gatt.FTMS_SERVICE) and trainer is FtmsTrainer and trainer.peripheral == p:
		assigned.append("trainer")   # already ours; a reconnect must not rebuild it
	elif p.has_service(Gatt.FTMS_SERVICE):
		_drop_trainer()
		# The simulator's heart rate goes with its trainer: left behind it keeps
		# inventing beats, into the ride file too.
		if heart_rate is SimulatedHeartRate:
			_drop_heart_rate()
		var t := FtmsTrainer.new()
		t.name = "FtmsTrainer"
		add_child(t)
		t.status_changed.connect(func(s: String) -> void: status.emit(s))
		t.attach(p)
		trainer = t
		remembered["trainer"] = {"address": p.address, "name": p.name}
		assigned.append("trainer")
		trainer_changed.emit(trainer)
	if p.has_service(Gatt.HEART_RATE_SERVICE) and heart_rate is BleHeartRate and heart_rate.peripheral == p:
		assigned.append("heart_rate")
	elif p.has_service(Gatt.HEART_RATE_SERVICE) and p.has_service(Gatt.FTMS_SERVICE) and _has_own_strap(p):
		pass                         # a bike that also speaks heart rate leaves the rider's strap its role
	elif p.has_service(Gatt.HEART_RATE_SERVICE):
		_drop_heart_rate()
		var hr := BleHeartRate.new()
		hr.name = "BleHeartRate"
		add_child(hr)
		hr.status_changed.connect(func(s: String) -> void: status.emit(s))
		hr.attach(p)
		heart_rate = hr
		remembered["heart_rate"] = {"address": p.address, "name": p.name}
		assigned.append("heart_rate")
		heart_rate_sensor_changed.emit(heart_rate)
	_forget_given_up(p.address)      # (a profile replaced just now may have had this same device: it is ours again)
	if assigned.is_empty():
		status.emit("%s is not a trainer or heart-rate sensor" % (p.name if p.name != "" else p.address))
		p.disconnect_peripheral()
		return
	_save_remembered()
	# The trainer has just come: "a few minutes of looking" for the strap starts now.
	if "trainer" in assigned:
		_rescan_misses = 0
		_rescan_wait = RESCAN_EVERY
	status.emit("%s paired as %s" % [p.name if p.name != "" else p.address, " and ".join(assigned)])
	if _all_remembered_connected():
		adapter.stop_scan()


## A heart-rate strap other than p is connected or remembered.
func _has_own_strap(p: BlePeripheral) -> bool:
	if heart_rate is BleHeartRate and heart_rate.peripheral != p:
		return true
	var known := str(remembered.get("heart_rate", {}).get("address", ""))
	return known != "" and known != p.address


func _all_remembered_connected() -> bool:
	for role in remembered:
		if role == "trainer" and not (trainer is FtmsTrainer):
			return false
		if role == "heart_rate" and not (heart_rate is BleHeartRate):
			return false
	return true


func _drop_trainer() -> void:
	if trainer != null:
		if _shares_link(trainer, heart_rate):
			trainer.let_go()             # the heart rate still uses this link: do not hang up
		else:
			trainer.disconnect_device()
		if trainer is FtmsTrainer:
			_watch_let_go(trainer.peripheral, heart_rate)
		trainer.queue_free()
		trainer = null
		trainer_changed.emit(null)


func _drop_heart_rate() -> void:
	if heart_rate != null:
		if _shares_link(heart_rate, trainer):
			heart_rate.let_go()          # the trainer still uses this link: do not hang up
		else:
			heart_rate.disconnect_device()
		if heart_rate is BleHeartRate:
			_watch_let_go(heart_rate.peripheral, trainer)
		heart_rate.queue_free()
		heart_rate = null
		heart_rate_sensor_changed.emit(null)


## A bike that is trainer and heart rate in one: both roles hold one device, and
## hanging up for one would drop the other (a paused workout, some seconds of
## no power) until it had reconnected.
func _shares_link(going: Object, staying: Object) -> bool:
	if not (going is FtmsTrainer or going is BleHeartRate) or not (staying is FtmsTrainer or staying is BleHeartRate):
		return false
	return going.peripheral != null and going.peripheral == staying.peripheral


## A real device is being let go (Forget, "Use simulator", another one paired in
## its place). If a connect to it is still on its way it cannot be called back,
## and the profile that would hang up when it lands is deleted at the end of this
## frame. So watch for it here, as for a pairing try that was given up: left
## connected with nothing listening, the device stops advertising and is not
## found again until a restart. `other` is the device in the other role: a bike
## that is trainer and heart rate in one is still in use by it.
func _watch_let_go(p: BlePeripheral, other: Object) -> void:
	if p == null or p.is_peripheral_connected() or _pending.has(p.address):
		return                       # (connected: disconnect_device has hung up. Being paired again: that try owns the address)
	if other != null and other.get("peripheral") is BlePeripheral and other.get("peripheral").address == p.address:
		return
	_forget_given_up(p.address)
	var hook := _hang_up_late.bind(p)
	_given_up[p.address] = [p, hook]
	p.connected.connect(hook)


func _load_remembered() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(DEVICES_PATH) != OK:
		return
	for role in ["trainer", "heart_rate"]:
		var addr := str(cfg.get_value(role, "address", ""))
		if addr != "":
			remembered[role] = {"address": addr, "name": str(cfg.get_value(role, "name", ""))}


func _save_remembered() -> void:
	var cfg := ConfigFile.new()
	for role in remembered:
		cfg.set_value(role, "address", remembered[role].address)
		cfg.set_value(role, "name", remembered[role].name)
	cfg.save(DEVICES_PATH)
