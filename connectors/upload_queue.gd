extends Node
## Autoload "Sync". Persists pending uploads and pushes them to connectors,
## retrying on launch and on demand. A ride that fails to upload is never
## lost: the FIT file stays in the rides folder and the job stays queued.

signal changed
signal job_finished(job: Dictionary, ok: bool, message: String)

const QUEUE_PATH := "user://uploads.cfg"
const MAX_ATTEMPTS := 20

var connectors: Dictionary = {}     ## id -> Connector
var calendar: IntervalsCalendar     ## planned workouts from intervals.icu
var jobs: Array[Dictionary] = []    ## {id, connector, fit_path, name, description, status, attempts, last_error, remote_id}

var _active: Dictionary = {}
var _held: Dictionary = {}          ## connector ids that failed this pass: left alone until something asks again


func _ready() -> void:
	var icu := IntervalsConnector.new()
	icu.name = "IntervalsConnector"
	add_child(icu)
	icu.upload_finished.connect(_on_upload_finished.bind(icu.id()))
	connectors[icu.id()] = icu
	var strava := StravaConnector.new()
	strava.name = "StravaConnector"
	add_child(strava)
	strava.upload_finished.connect(_on_upload_finished.bind(strava.id()))
	strava.auth_state_changed.connect(func(_c: bool, _m: String) -> void: _save_strava_tokens(); process_next())
	connectors[strava.id()] = strava
	calendar = IntervalsCalendar.new()
	calendar.name = "IntervalsCalendar"
	calendar.connector = icu
	add_child(calendar)
	_load()
	call_deferred("process_next")


func intervals() -> IntervalsConnector:
	return connectors["intervals"]


func configure_intervals(api_key: String) -> void:
	intervals().api_key = api_key
	calendar.refresh()
	process_next()


func strava() -> StravaConnector:
	return connectors["strava"]


func configure_strava(client_id: String, client_secret: String) -> void:
	var s := strava()
	s.client_id = client_id
	s.client_secret = client_secret
	s.access_token = App.get_secret("strava_access_token")
	s.refresh_token = App.get_secret("strava_refresh_token")
	s.expires_at = int(App.get_secret("strava_expires_at")) if App.get_secret("strava_expires_at") != "" else 0
	s.athlete_name = App.get_secret("strava_athlete")
	process_next()


func _save_strava_tokens() -> void:
	var s := strava()
	# (together: one at a time wrote and encrypted the secrets file four times over)
	App.set_secrets({
		"strava_access_token": s.access_token,
		"strava_refresh_token": s.refresh_token,
		"strava_expires_at": str(s.expires_at),
		"strava_athlete": s.athlete_name,
	})


## Connectors that are ready to receive uploads.
func configured_connectors() -> Array[Connector]:
	var out: Array[Connector] = []
	for c in connectors.values():
		if c.is_configured():
			out.append(c)
	return out


func enqueue(connector_id: String, fit_path: String, activity_name: String, description: String) -> Dictionary:
	# Two shares in the same second (several rides ticked in History) must not
	# share an id: it names the job's section in the saved queue.
	var job_id := "%s-%d" % [connector_id, Time.get_unix_time_from_system()]
	var n := 1
	while jobs.any(func(j: Dictionary) -> bool: return j.id == job_id):
		n += 1
		job_id = "%s-%d-%d" % [connector_id, Time.get_unix_time_from_system(), n]
	var job := {
		"id": job_id,
		"connector": connector_id, "fit_path": fit_path, "name": activity_name,
		"description": description, "status": "pending", "attempts": 0, "last_error": "", "remote_id": "",
	}
	jobs.append(job)
	_save()
	changed.emit()
	process_next()
	return job


func jobs_for(fit_path: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for j in jobs:
		if j.fit_path == fit_path:
			out.append(j)
	return out


func retry(job_id: String) -> void:
	for j in jobs:
		if j.id == job_id:
			j.status = "pending"
			j.attempts = 0
	_save()
	process_next()


func process_next() -> void:
	if not _active.is_empty():
		return
	_held.clear()
	_start_next()


func _start_next() -> void:
	if not _active.is_empty():
		return
	var gave_up := false
	for j in jobs:
		if j.status != "pending" or _held.has(j.connector):
			continue
		var c: Connector = connectors.get(j.connector)
		if c == null or not c.is_configured():
			continue
		if int(j.attempts) >= MAX_ATTEMPTS:
			# Saved and said, as every other end of a job is: it stood as
			# "pending" in the file, and nothing showing the queue heard of it.
			j.status = "failed"
			gave_up = true
			continue
		if gave_up:
			_save()
		_active = j
		j.status = "uploading"
		j.attempts = int(j.attempts) + 1
		changed.emit()
		c.upload_fit(j.fit_path, j.name, j.description)
		return
	if gave_up:
		_save()
		changed.emit()


func _on_upload_finished(ok: bool, message: String, remote_id: String, from := "") -> void:
	if _active.is_empty():
		return
	if from != "" and str(_active.connector) != from:
		return                       # another connector's news (a failed token refresh, say): not this job's
	var j := _active
	_active = {}
	if ok:
		j.status = "done"
		j.remote_id = remote_id
		j.last_error = ""
	else:
		j.status = "pending" if int(j.attempts) < MAX_ATTEMPTS else "failed"
		j.last_error = message
	_save()
	changed.emit()
	job_finished.emit(j, ok, message)
	# Do not hammer a failing service: its other jobs wait for the next time
	# something asks. The other services' jobs go on, or one that is down
	# (a token taken back, say) would keep everything behind it waiting.
	if not ok:
		_held[j.connector] = true
	_start_next()


func _load() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(QUEUE_PATH) != OK:
		return
	for section in cfg.get_sections():
		var j := {"id": section}
		for k in ["connector", "fit_path", "name", "description", "status", "last_error", "remote_id"]:
			j[k] = str(cfg.get_value(section, k, ""))
		j["attempts"] = int(cfg.get_value(section, "attempts", 0))
		if j.status == "uploading":
			j.status = "pending"
		jobs.append(j)


func _save() -> void:
	var cfg := ConfigFile.new()
	for j in jobs:
		for k in j:
			if k != "id":
				cfg.set_value(j.id, k, j[k])
	cfg.save(QUEUE_PATH)
