extends TestCase
## A lambda keeps a local as it is when the lambda is made. Declaring a local, then
## assigning it the result of a call whose lambda uses that same local, hands the lambda
## null: 0.0.13's Settings voice menu, a message in the editor and a crash in an export.

const DIRS := ["res://app", "res://core", "res://scene", "res://ui", "res://camp", "res://devices", "res://connectors"]
const BAD := """func _build() -> void:
	var pick: Button
	pick = HudStyle.button(row, "x", 13, func() -> void:
		menu.popup_below(pick))
"""
const GOOD := """func _build() -> void:
	var pick := HudStyle.button(row, "x", 13, func() -> void: pass)
	pick.pressed.connect(func() -> void:
		menu.popup_below(pick))
	var later: Label
	later = Label.new()
	later.gui_input.connect(func(_e) -> void: later.hide())
"""


## "line: name" for each local a lambda uses before the local is assigned.
static func captured_too_early(source: String) -> PackedStringArray:
	var out := PackedStringArray()
	var lines := source.split("\n")
	var decl := RegEx.create_from_string("^(\\s+)var (\\w+)\\s*:\\s*[\\w.\\[\\]]+\\s*$")
	for i in lines.size():
		var d := decl.search(lines[i])
		if d == null:
			continue
		var name := d.get_string(2)
		var assign := RegEx.create_from_string("^(\\s+)%s\\s*=[^=].*\\bfunc\\b" % name)
		var use := RegEx.create_from_string("\\b%s\\b" % name)
		for j in range(i + 1, lines.size()):
			var a := assign.search(lines[j])
			if a == null:
				continue
			var indent := a.get_string(1).length()
			var k := j + 1                     # the lambda's body: the lines indented past the assignment
			var hit := use.search(lines[j].substr(lines[j].find("func"))) != null
			while not hit and k < lines.size() and (lines[k].strip_edges() == "" or _indent(lines[k]) > indent):
				hit = use.search(lines[k]) != null
				k += 1
			if hit:
				out.append("%d: %s" % [j + 1, name])
			break
	return out


static func _indent(line: String) -> int:
	return line.length() - line.lstrip("\t ").length()


func test_the_pattern_is_found() -> void:
	assert_eq(captured_too_early(BAD), PackedStringArray(["3: pick"]))
	assert_eq(captured_too_early(GOOD), PackedStringArray())


func test_no_script_hands_a_lambda_a_local_before_it_is_set() -> void:
	var found := PackedStringArray()
	for dir in DIRS:
		for path in _scripts(dir):
			for hit in captured_too_early(FileAccess.get_file_as_string(path)):
				found.append("%s:%s" % [path, hit])
	assert_eq(found, PackedStringArray(), "a lambda that will see null")


static func _scripts(dir: String) -> PackedStringArray:
	var out := PackedStringArray()
	if not DirAccess.dir_exists_absolute(dir):
		return out
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".gd"):
			out.append(dir.path_join(f))
	for sub in DirAccess.get_directories_at(dir):
		out.append_array(_scripts(dir.path_join(sub)))
	return out
