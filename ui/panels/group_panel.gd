class_name GroupPanel
extends VBoxContainer
## Ride together (R52): a name, a server and Join; once in, who is there.

var _form: VBoxContainer
var _name: LineEdit
var _server: LineEdit
var _join: Button
var _problem: Label
var _in: VBoxContainer
var _where: Label
var _who: VBoxContainer


func _ready() -> void:
	add_theme_constant_override("separation", 14)
	_form = VBoxContainer.new()
	_form.add_theme_constant_override("separation", 12)
	add_child(_form)
	_name = HudStyle.input(HudStyle.row(_form, "Name"), App.group_name)
	_name.max_length = GroupProtocol.MAX_NAME
	_server = HudStyle.input(HudStyle.row(_form, "Server"), App.group_server)
	_server.text_submitted.connect(func(_t: String) -> void: _on_join())
	_join = HudStyle.button(_form, "Join", 14, _on_join, "primary")
	_problem = HudStyle.label(_form, "", 13, 500, Color(1, 0.6, 0.6))
	_problem.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_in = VBoxContainer.new()
	_in.add_theme_constant_override("separation", 12)
	add_child(_in)
	_where = HudStyle.label(_in, "", 15, 600)
	_who = VBoxContainer.new()
	_in.add_child(_who)
	HudStyle.button(_in, "Leave", 14, Group.leave)
	Group.changed.connect(_refresh)
	_refresh()


func _on_join() -> void:
	App.group_name = GroupProtocol.clean_name(_name.text)
	App.group_server = _server.text.strip_edges()
	App.save_settings()
	Group.join(App.group_server, App.group_name)


func _refresh() -> void:
	_form.visible = not Group.joined()
	_in.visible = Group.joined()
	_join.disabled = Group.state == Group.State.CONNECTING
	_join.text = "Joining…" if _join.disabled else "Join"
	_problem.text = Group.problem
	_problem.visible = Group.problem != ""
	if not Group.joined():
		return
	_where.text = "Reconnecting…" if Group.state == Group.State.LOST else str(ScenePreset.PRESETS[Group.scene].get("name", Group.scene.capitalize()))
	for c in _who.get_children():
		c.queue_free()
	HudStyle.label(_who, "%s (you)" % App.group_name, 14)
	for id in Group.riders:
		HudStyle.label(_who, str(Group.riders[id].name), 14)
