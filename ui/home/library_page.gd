class_name LibraryPage
extends Control
## Home's Library tab: every workout, then every route: Groove's own, then the imported ones.

const FILTER_LABELS := ["Any length", "Under 30 min", "30 to 60 min", "Over 60 min", "", "All", "Imported", "Bundled"]

static var _length := 0            ## 0 any, 1 under 30 min, 2 30-60, 3 over 60 (kept while Groove is open)
static var _source := 0            ## 0 all, 1 imported, 2 bundled
static var _shown := {}            ## file -> [when it was read, the workout or route]: for cards and lists, read once until it changes

var home: Control
var _list: VBoxContainer
var _workouts: GridContainer
var _filter: Button


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_list = HomeUI.scroller(self)
	refresh()


func refresh() -> void:
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	var head := HomeUI.section(_list, "Workouts")
	_filter = HomeUI.pill(head, FILTER_LABELS[_length] if _length > 0 else (FILTER_LABELS[5 + _source] if _source > 0 else "Filter"), _open_filter)
	HomeUI.pill(head, "Import", home.open_import)
	_workouts = HomeUI.grid(_list)
	for f in App.list_workout_files():
		var w := shown_workout(f, App.ftp)
		if w == null or not passes(w.total_duration() / 60.0, App.is_user_workout(f), _length, _source):
			continue
		var c := HomeCard.workout(_workouts, w)
		c.pressed.connect(func() -> void: home.open_workout(WorkoutLoader.load_file(f, App.ftp)))
		if App.is_user_workout(f):
			c.menu(func(m: GlassMenu) -> void:
				m.add_item("Delete", 1)
				m.id_pressed.connect(func(_id: int) -> void:
					home.confirm_delete("Delete workout?", w.name, func() -> bool: return App.delete_workout(f))))
	HomeUI.fill(_workouts)
	var routes := RouteLibrary.all()
	if not routes.is_empty():
		HomeUI.space(_list, 12)
		HomeUI.section(_list, "Routes")
		var g := HomeUI.grid(_list)
		for path in routes:
			_route(g, path)
		HomeUI.fill(g)
	HomeUI.space(_list, 90)


## A workout to show (its card, its line in a list), never to ride or change:
## whoever asks gets the same one. The page is built again each time a sheet
## closes, and read every file again each time; now only a file that changed.
static func shown_workout(path: String, ftp: int) -> Workout:
	var slot := "%s:%d" % [path, ftp]          # (Today's suggestion asks at 200 W, the cards at the rider's FTP)
	var at := changed_at(path)
	var known: Array = _shown.get(slot, [])
	if known.is_empty() or known[0] != at:
		known = [at, WorkoutLoader.load_file(path, ftp)]
		_shown[slot] = known
	return known[1]


## The same for a route, as it looks this month (its scenery is in the file beside it).
static func shown_route(path: String) -> Route:
	var key := "%d:%d:%d" % [changed_at(path), changed_at(RouteLibrary.sidecar_path(path)), int(Time.get_date_dict_from_system().month)]
	var known: Array = _shown.get(path, [])
	if known.is_empty() or known[0] != key:
		known = [key, RouteLibrary.load_route(path)]
		_shown[path] = known
	return known[1]


## When a file last changed; 0 for what comes with Groove (it does not change
## while Groove runs, and inside the app's pack there is no time to ask for) or is not there.
static func changed_at(path: String) -> int:
	if path.begins_with("res://") or not FileAccess.file_exists(path):
		return 0
	return FileAccess.get_modified_time(path)


static func passes(minutes: float, imported: bool, length: int, source: int) -> bool:
	match length:
		1: if minutes >= 30.0: return false
		2: if minutes < 30.0 or minutes > 60.0: return false
		3: if minutes <= 60.0: return false
	return not (source == 1 and not imported or source == 2 and imported)


func _open_filter() -> void:
	var menu := GlassMenu.new()
	for i in FILTER_LABELS.size():
		if FILTER_LABELS[i] == "":
			menu.add_separator()
		else:
			menu.add_radio_check_item(FILTER_LABELS[i], i, i == _length or i == 5 + _source)
	menu.id_pressed.connect(func(id: int) -> void:
		if id <= 3:
			_length = id
		else:
			_source = id - 5
		refresh())
	menu.popup_below(_filter, true)


## A route: its length over its scenery, its hills along the foot.
func _route(g: GridContainer, path: String) -> void:
	var r := shown_route(path)
	if r == null:
		return
	var c := HomeCard.new()
	g.add_child(c)
	c.scenery(RidePlace.picture(RidePlace.route_preset(r)))
	c.figure(App.distance_text(r.length), App.distance_unit().to_lower())
	c.title(r.name)
	var prof := RouteProfile.new()
	prof.set_route(r)
	c.foot(prof)
	if App.is_looking_up(path):
		var note := c.note("Finding its scenery…")
		var cb := func(_f: float) -> void:
			if App.is_looking_up(path) and App.lookup_status() != "":
				note.text = App.lookup_status()
		App.lookup_progress.connect(cb)
		note.tree_exiting.connect(func() -> void: App.lookup_progress.disconnect(cb))
	c.pressed.connect(func() -> void: home.open_route(path))
	if Showcase.is_showcase(path):
		if Showcase.info(path).get("virtual", false):
			c.note("Virtual only")
		return                      # comes with Groove: not the rider's to delete
	c.menu(func(m: GlassMenu) -> void:
		m.add_item("Delete", 1)
		m.id_pressed.connect(func(_id: int) -> void:
			home.confirm_delete("Delete route?", r.name, func() -> bool:
				RouteLibrary.delete(path)
				return true)))


## The first workout, for the coach's guide to point at.
func first_card() -> Control:
	return _workouts.get_child(0) as Control if _workouts.get_child_count() > 0 else _workouts
