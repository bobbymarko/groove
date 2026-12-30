class_name TestCase
extends RefCounted
## Minimal test base. Subclasses in tests/unit define test_* methods.
##
## A test passes only if it checked something and ran to its end. GDScript has
## no exceptions: a script error (a null, a missing function) simply ends the
## function, and every check after it never runs. So a test that ends on a
## script error fails, and so does one that made no check at all; one that
## cannot run here (a model that is missing) says so with skip() and is counted
## apart, by name.

## Hears every error the engine reports, and keeps the script ones. The runner
## hands one to the engine (OS.add_logger) and to `watch`; without it (a
## TestCase run by hand) tests are judged on their checks alone.
class ErrorWatch extends Logger:
	var _lock := Mutex.new()           # errors can be reported from other threads
	var _errors: Array[String] = []

	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		if error_type != ERROR_TYPE_SCRIPT:
			return
		_lock.lock()
		_errors.append("%s (%s:%d in %s)" % [rationale if rationale != "" else code, file.get_file(), line, function])
		_lock.unlock()

	## The script errors heard since the last call.
	func take() -> Array[String]:
		_lock.lock()
		var out := _errors.duplicate()
		_errors.clear()
		_lock.unlock()
		return out


static var watch: ErrorWatch

var failures: Array[String] = []
var skipped: Array[String] = []
var stray: Array[String] = []    ## script errors heard between tests (this file's own setup, something deferred): the runner counts them
var _current := ""
var _checks := 0
var _skipping := false


func run() -> Dictionary:
	var passed := 0
	var failed := 0
	for m in get_method_list():
		var n: String = m.name
		if not n.begins_with("test_"):
			continue
		_current = n
		_checks = 0
		_skipping = false
		var before := failures.size()
		if watch:
			stray.append_array(watch.take())   # (whatever went wrong between tests is the runner's to report)
		setup()
		call(n)
		teardown()
		if watch:
			for e in watch.take():
				fail("stopped on a script error: " + e)
		if failures.size() == before and _skipping:
			continue
		if failures.size() == before and _checks == 0:
			fail("ended without checking anything")
		if failures.size() == before:
			passed += 1
		else:
			failed += 1
	return {"passed": passed, "failed": failed, "skipped": skipped.size()}


func setup() -> void:
	pass


func teardown() -> void:
	pass


## This test cannot run here: say why, then return. It counts as neither
## passed nor failed, and the runner prints its name.
func skip(why: String) -> void:
	if not _skipping:
		_skipping = true
		skipped.append("%s.%s: %s" % [get_script().resource_path.get_file(), _current, why])


func fail(msg: String) -> void:
	_checks += 1
	failures.append("%s.%s: %s" % [get_script().resource_path.get_file(), _current, msg])


func assert_true(cond: bool, msg := "") -> void:
	_checks += 1
	if not cond:
		fail("expected true" + (" — " + msg if msg else ""))


func assert_false(cond: bool, msg := "") -> void:
	assert_true(not cond, msg)


func assert_eq(actual, expected, msg := "") -> void:
	_checks += 1
	if actual != expected:
		fail("expected %s, got %s%s" % [str(expected), str(actual), (" — " + msg if msg else "")])


func assert_near(actual: float, expected: float, tolerance := 0.001, msg := "") -> void:
	_checks += 1
	if absf(actual - expected) > tolerance:
		fail("expected %s ± %s, got %s%s" % [expected, tolerance, actual, (" — " + msg if msg else "")])
