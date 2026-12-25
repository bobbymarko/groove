class_name TogetherPage
extends Control
## Home's Together tab (R52): the group ride servers the rider keeps, each over
## its scenery with who is there, to join or leave.

const SHOWN_NAMES := 6

var home: Control
var _list: VBoxContainer
var _name: LineEdit
var _shown := ""                   ## what the cards say now: built again only when it changes


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_list = HomeUI.scroller(self)
	refresh()


static func title_of(s: Dictionary) -> String:
	return str(s.title) if str(s.title) != "" else str(s.address)


func refresh() -> void:
	if _name and _name.has_focus():
		return                      # typing
	var now := str([App.group_servers, App.group_name, home.peek.answers, Group.state, Group.address, Group.problem,
		Group.riders.values().map(func(r: Dictionary) -> String: return r.name)])
	if now == _shown:
		return
	_shown = now
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	var head := HomeUI.section(_list, "Servers")
	_name = HudStyle.input(head, App.group_name, "Your name")
	_name.size_flags_horizontal = Control.SIZE_SHRINK_END
	_name.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_name.custom_minimum_size.x = 210
	_name.max_length = GroupProtocol.MAX_NAME
	_name.add_theme_font_size_override("font_size", 19)
	_name.text_submitted.connect(func(_t: String) -> void: _name.release_focus())
	_name.focus_exited.connect(_on_name)
	HomeUI.pill(head, "Add server", func() -> void: home.open_server({}))
	var g := HomeUI.grid(_list, 2)
	for s: Dictionary in App.group_servers:
		_server(g, s)
	HomeUI.fill(g)
	if Group.problem != "":
		HomeUI.text(_list, Group.problem, 17, 520, Color(1, 0.6, 0.6))
	HomeUI.space(_list, 90)


func _on_name() -> void:
	var n := _name.text.strip_edges()
	if n == App.group_name:
		return
	App.group_name = GroupProtocol.clean_name(n) if n != "" else ""
	App.save_settings()
	if Group.joined():                 # others see the new one at once
		App.join_group(Group.address, App.group_password(Group.address))


func _server(g: GridContainer, s: Dictionary) -> void:
	var address := str(s.address)
	var mine: bool = Group.state != Group.State.OFF and Group.address == address
	var info: Dictionary = home.peek.answers.get(address, {})
	var c := HomeCard.new(290.0)
	c.mouse_default_cursor_shape = Control.CURSOR_ARROW
	g.add_child(c)
	c.scenery(RidePlace.picture(str(s.scene)))
	c.title(title_of(s), 38)
	var names: Array[String] = []
	var count := 0
	var out := 0
	if mine and Group.joined():
		names.append(App.group_name if App.group_name != "" else "You")
		for r in Group.riders.values():
			names.append(str(r.name))
	else:
		for r: Dictionary in info.get("riders", []):
			count += 1
			out += int(r.riding)
			if r.name != "":
				names.append(r.name)
	var who := "     ".join(names.slice(0, SHOWN_NAMES))
	if names.size() > SHOWN_NAMES:
		who += "     +%d" % (names.size() - SHOWN_NAMES)
	if names.is_empty() and count > 0:
		who = ServerPeek.count_text(out, count)
	elif names.is_empty() and info.get("known", false):
		who = "Nobody here" if info.get("up", false) else "Not answering"
	var l := HomeUI.text(c._head, who, 21, 520)
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 16)
	bar.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bar.offset_left = 20.0
	bar.offset_bottom = -20.0
	bar.offset_top = -20.0
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.add_child(bar)
	if not mine:
		HomeUI.pill(bar, "Join", func() -> void: home.join(address), 19, true)
	else:
		HomeUI.pill(bar, "Joining…" if Group.state == Group.State.CONNECTING else "Leave", App.leave_group)
	var where := str(ScenePreset.get_preset(s.scene).name) if ScenePreset.PRESETS.has(s.scene) else ""
	if info.get("locked", false):
		where += "     Password"
	HomeUI.text(bar, where, 19, 520).size_flags_vertical = Control.SIZE_SHRINK_CENTER
	c.menu(func(m: GlassMenu) -> void:
		m.add_item("Edit", 0)
		m.add_item("Remove", 1)
		m.id_pressed.connect(func(id: int) -> void:
			if id == 0:
				home.open_server(s)
			else:
				App.forget_group_server(address)
				home.servers_changed()))
