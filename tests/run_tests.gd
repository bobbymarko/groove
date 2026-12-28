extends SceneTree
## Headless test runner:  godot --headless --path . -s tests/run_tests.gd
## Loads every tests/unit/test_*.gd, runs its test_* methods, exits 1 on failure.
## Files with `const IN_TREE := true` run last, a frame in: only then is the scene
## tree live, and a Skeleton3D outside it keeps its rest pose whatever it is told.
##
## A script error anywhere in the run fails it (see TestCase): inside a test it
## fails that test, outside one (a test file's own setup, a script that will not
## load, something a test deferred to a later frame) it is counted as one more
## failure. Two frames are run after the last test so that deferred calls and
## queued frees are heard too. What the exit code still cannot see is a thread
## that outlives the run, which is why tools/test.sh also searches the output
## for "SCRIPT ERROR".

func _initialize() -> void:
	var total_passed := 0
	var total_failed := 0
	var all_failures: Array[String] = []
	var all_skipped: Array[String] = []
	var watch := TestCase.ErrorWatch.new()
	OS.add_logger(watch)
	TestCase.watch = watch
	var dir := DirAccess.open("res://tests/unit")
	if dir == null:
		push_error("tests/unit not found")
		quit(2)
		return
	var files := Array(dir.get_files())
	files.sort()
	var later: Array = files.filter(func(f: String) -> bool:
		return f.begins_with("test_") and f.ends_with(".gd") and FileAccess.get_file_as_string("res://tests/unit/" + f).contains("\nconst IN_TREE := true"))
	files = files.filter(func(f: String) -> bool: return not f in later) + later
	for f in files:
		if not (f.begins_with("test_") and f.ends_with(".gd")):
			continue
		if f in later and f == later[0]:
			await process_frame
			# Nothing the files so far deferred has run until this frame.
			for e in watch.take():
				total_failed += 1
				all_failures.append("script error in something deferred by the files before %s: %s" % [f, e])
		var script: GDScript = load("res://tests/unit/" + f)
		if script == null or not script.can_instantiate():
			# A file that will not parse must fail the run, never stall it.
			total_failed += 1
			all_failures.append("%s: script failed to load (see parse errors above)" % f)
			watch.take()
			continue
		var tc: TestCase = script.new()
		var r := tc.run()
		total_passed += r.passed
		total_failed += r.failed
		all_failures.append_array(tc.failures)
		all_skipped.append_array(tc.skipped)
		# Script errors heard outside any test: while this file loaded or was
		# made, between two of its tests, or after its last one.
		for e in tc.stray + watch.take():
			total_failed += 1
			all_failures.append("%s: script error outside a test: %s" % [f, e])
		print("%-40s %d passed, %d failed%s" % [f, r.passed, r.failed, ", %d skipped" % r.skipped if r.skipped > 0 else ""])
	# Let what the last files deferred (calls, frees, timers of one frame) run and be heard.
	await process_frame
	await process_frame
	for e in watch.take():
		total_failed += 1
		all_failures.append("script error after the last test: %s" % e)
	for msg in all_skipped:
		print("  SKIP ", msg)
	for msg in all_failures:
		print("  FAIL ", msg)
	print("\n%d passed, %d failed%s" % [total_passed, total_failed, ", %d skipped" % all_skipped.size() if not all_skipped.is_empty() else ""])
	TestCase.watch = null
	OS.remove_logger(watch)
	quit(0 if total_failed == 0 else 1)
