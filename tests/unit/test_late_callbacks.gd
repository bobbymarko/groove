extends TestCase
## The renderer hands back what `texture_get_data_async` and `buffer_get_data_async`
## asked for a few frames later, or while the game shuts down. If the callback is a
## method of a node, and the node is gone by then, an exported game crashes (the
## editor only prints an error): 0.0.14 crashed on quit about one time in seven,
## from the light meter of the realistic look. A lambda is no better, it still
## runs during shutdown. The callback has to be the `append` of an Array that the
## node reads on a later frame (see RealLook._meter_inbox).

const DIRS := ["res://app", "res://core", "res://scene", "res://ui", "res://camp", "res://devices", "res://connectors"]
const BAD := """func _expose() -> void:
	_busy = rd.texture_get_data_async(tex, 0, _on_meter) == OK
	rd.buffer_get_data_async(buf, self._on_data)
"""
const GOOD := """func _expose() -> void:
	_busy = rd.texture_get_data_async(tex, 0, _meter_inbox.append) == OK
	rd.buffer_get_data_async(buf, inbox.append)
"""


## The lines that hand the renderer a method as its late callback.
static func methods_as_late_callbacks(source: String) -> PackedInt32Array:
	var out := PackedInt32Array()
	var bare := RegEx.create_from_string("_get_data_async\\(.*,\\s*(?![\\w.]*\\.append\\s*\\))[\\w.]+\\s*\\)")
	var lines := source.split("\n")
	for i in lines.size():
		if bare.search(lines[i]) != null:
			out.append(i + 1)
	return out


func test_the_pattern_is_found() -> void:
	assert_eq(methods_as_late_callbacks(BAD), PackedInt32Array([2, 3]))
	assert_eq(methods_as_late_callbacks(GOOD), PackedInt32Array())


func test_no_script_hands_the_renderer_a_method_as_a_late_callback() -> void:
	var found := PackedStringArray()
	for dir in DIRS:
		for path in _scripts(dir):
			for line in methods_as_late_callbacks(FileAccess.get_file_as_string(path)):
				found.append("%s:%d" % [path, line])
	assert_eq(found, PackedStringArray(), "a callback that may outlive its node")


func test_the_light_meter_takes_its_reading_from_the_inbox() -> void:
	var look := RealLook.new()
	var reply: Callable = look._meter_inbox.append
	look._meter_busy = true
	reply.call(PackedByteArray())
	assert_true(look._meter_busy, "nothing runs in the look when the renderer answers")
	look._take_readings()
	assert_false(look._meter_busy, "the reading reached the look on its next frame")
	assert_true(look._meter_inbox.is_empty())
	look.free()
	assert_true(reply.is_valid(), "the answer still has somewhere to go once the look is gone")
	reply.call(PackedByteArray())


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
