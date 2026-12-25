class_name GroupPanel
extends VBoxContainer
## A group ride server's sheet (R52): a name, its address, a password when it
## wants one, and Join. Home's Together keeps the servers and shows who is there.

signal joined

var server := {}                 ## the one to join or change; {} for a new one
var _name: LineEdit
var _server: LineEdit
var _password: LineEdit
var _password_row: Control
var _join: Button
var _problem: Label
var _asked := false              ## Join was pressed here


func _ready() -> void:
	add_theme_constant_override("separation", 12)
	_name = HudStyle.input(HudStyle.row(self, "Name"), App.group_name)
	_name.max_length = GroupProtocol.MAX_NAME
	_server = HudStyle.input(HudStyle.row(self, "Server"), str(server.get("address", "")))
	_server.text_submitted.connect(func(_t: String) -> void: _on_join())
	_password_row = HudStyle.row(self, "Password")     # only once a server asks for one
	_password = HudStyle.input(_password_row, App.group_password(_server.text) if _server.text != "" else "", "", true)
	_password.text_submitted.connect(func(_t: String) -> void: _on_join())
	_password_row.visible = _password.text != ""
	_server.text_changed.connect(func(_t: String) -> void:   # a password belongs to one server
		_password.text = ""
		_password_row.visible = false)
	_join = HudStyle.button(self, "Join", 14, _on_join, "primary")
	_problem = HudStyle.label(self, "", 13, 500, Color(1, 0.6, 0.6))
	_problem.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	Group.changed.connect(refresh)
	refresh()


func _on_join() -> void:
	App.group_name = GroupProtocol.clean_name(_name.text)
	var to := _server.text.strip_edges()
	if to == "":
		_server.grab_focus()
		return
	if not server.is_empty() and str(server.address) != to:    # its address was changed
		var old := App.group_entry(server.address)
		if not old.is_empty() and App.group_entry(to).is_empty():
			old.address = to
	_asked = true
	App.join_group(to, _password.text)


func refresh() -> void:
	_join.disabled = Group.state == Group.State.CONNECTING
	_join.text = "Joining…" if _join.disabled else "Join"
	var about_this := Group.address == _server.text.strip_edges()
	_password_row.visible = _password_row.visible or (Group.wants_password and about_this)
	_problem.text = Group.problem if about_this else ""
	_problem.visible = _problem.text != ""
	if _asked and Group.joined():
		_asked = false
		joined.emit()
