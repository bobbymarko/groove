extends TestCase
## The pictures of other riders' skins on a group ride: loaded ahead of time for a rider on
## their way (MhCharacter.warm), kept until that rider is built or turns away, then let go.


class FakeGroup extends Node:
	var riders := {}


func _rider(at: float) -> Dictionary:
	var t := RiderTrack.new()
	t.fresh = true
	t.distance = at
	return {"name": "Ada", "track": t, "look": {}, "look_by": 0.0}


## Until the loader is done with every picture of a look (they load on other threads).
func _loaded(paths: PackedStringArray) -> void:
	for path in paths:
		for i in 2000:
			if not MhCharacter._warming.has(path) or ResourceLoader.load_threaded_get_status(CharacterLook.DIR + path) != ResourceLoader.THREAD_LOAD_IN_PROGRESS:
				break
			OS.delay_msec(5)


func _held(paths: PackedStringArray) -> bool:
	for path in paths:
		if not (MhCharacter._textures.has(path) or MhCharacter._warming.has(path)):
			return false
	return true


func test_warmed_pictures_outlast_another_rider_being_let_go() -> void:
	if not CharacterLook.available():
		skip("no character parts here")
		return
	var id := 6
	var paths := MhCharacter.skin_paths(OtherRiders.stand_in(id))
	assert_true(paths.size() > 0, "a stand-in has a skin")
	for path in paths:
		if MhCharacter._textures.has(path):
			skip("another test still wears this skin")
			return
	var scene := RideScene.new()          # (never in the tree: only somewhere for the names to hang)
	var group := FakeGroup.new()
	var others := OtherRiders.new(scene, group)
	group.riders[id] = _rider(1000.0 + OtherRiders.SEE + 60.0)      # not in view yet, but coming
	others.update(0.016, 1000.0)
	assert_true(others._warmed.has(id), "their pictures are asked for ahead of time")
	assert_true(others._shown.is_empty(), "and they are not built yet")
	assert_true(_held(paths), "loading, or loaded")
	_loaded(paths)
	# Someone else is let go: three frames later the pictures nobody wears are dropped.
	others._forget_in = 3
	for i in 4:
		others.update(0.016, 1000.0)
	assert_true(_held(paths), "the rider on their way keeps theirs")
	for path in paths:
		assert_true(MhCharacter._textures.has(path), "taken from the loader, not left with it (%s)" % path)
	# The same look is not asked for twice.
	var asked := MhCharacter._warming.size()
	others.update(0.016, 1000.0)
	assert_eq(MhCharacter._warming.size(), asked, "nothing asked for again")
	# They turn away before we ever saw them: now the pictures go, and coming back warms them again.
	group.riders[id].track.distance = 1000.0 + OtherRiders.SEE + OtherRiders.WARM + OtherRiders.WARM_PAST + 10.0
	for i in 5:
		others.update(0.016, 1000.0)
	assert_false(others._warmed.has(id), "no longer waited for")
	assert_false(_held(paths), "let go")
	group.riders[id].track.distance = 1000.0 + OtherRiders.SEE + 60.0
	others.update(0.016, 1000.0)
	assert_true(others._warmed.has(id) and _held(paths), "warmed again on the way back")
	# They leave the ride without ever being seen.
	group.riders.erase(id)
	others.update(0.016, 1000.0)
	assert_false(others._warmed.has(id), "gone from the list of who is waited for")
	MhCharacter.forget_unused(PackedStringArray(), true)       # (the end of a ride: waits for what is still loading)
	assert_false(_held(paths), "nothing left with the loader or in memory")
	scene.free()
	group.free()


func test_a_ride_end_takes_what_is_still_loading() -> void:
	if not CharacterLook.available():
		skip("no character parts here")
		return
	var look := OtherRiders.stand_in(7)
	var paths := MhCharacter.skin_paths(look)
	for path in paths:
		if MhCharacter._textures.has(path):
			skip("another test still wears this skin")
			return
	MhCharacter.warm(look)
	MhCharacter.warm(look)                # (asked twice: loaded once)
	assert_true(_held(paths), "loading")
	MhCharacter.forget_unused(paths)
	assert_true(_held(paths), "kept while waited for")
	assert_false(MhCharacter.forget_unused(PackedStringArray(), true), "nothing left loading")
	assert_false(_held(paths), "and nothing kept")
	for path in paths:
		assert_true(ResourceLoader.load_threaded_get_status(CharacterLook.DIR + path) != ResourceLoader.THREAD_LOAD_IN_PROGRESS, "the loader is done with %s" % path)


## What a mod may put in RideScene.others on a solo ride (a steering lane): a script
## that extends OtherRiders and shows nobody, there only to move the rider aside.
class LaneOfAMod extends OtherRiders:
	func update(_delta: float, _distance: float) -> void:
		pass


func test_only_the_games_own_riders_make_a_group_ride() -> void:
	var scene := RideScene.new()          # (never in the tree)
	var group := FakeGroup.new()
	assert_false(scene.is_group_ride(), "alone: nobody there")
	scene.others = LaneOfAMod.new(scene, group)
	assert_false(scene.is_group_ride(), "alone with a mod's own object in `others`: still no group (its end must not drop the player's own pictures)")
	scene.others = OtherRiders.new(scene, group)
	assert_true(scene.is_group_ride(), "the game's own riders: a group ride")
	scene.others = null
	scene.free()
	group.free()


func test_only_riders_near_enough_to_be_drawn_are_given_room() -> void:
	var scene := RideScene.new()
	var group := FakeGroup.new()
	var others := OtherRiders.new(scene, group)
	# (Their looks are still on their way, so nothing is loaded or built for them here.)
	for pair: Array in [[1, 1000.0 + OtherRiders.SEE + 10.0], [2, 1000.0 - OtherRiders.SEE_BACK - 10.0], [3, 21000.0], [4, 1000.0 - OtherRiders.SEE_BACK - 400.0]]:
		var g := _rider(pair[1])
		g.look_by = Time.get_ticks_msec() / 1000.0 + 600.0
		group.riders[pair[0]] = g
	others.update(0.016, 1000.0)
	assert_true(others._shown.is_empty(), "nobody built")
	assert_true(others._bunch.spots.has(Bunch.US), "we have our place")
	assert_true(others._bunch.spots.has(1) and others._bunch.spots.has(2), "those about to come into view have theirs already")
	assert_false(others._bunch.spots.has(3) or others._bunch.spots.has(4), "those far up or down the road are not in the bunch")
	group.riders[3].track.distance = 1000.0 + 30.0
	others._make_clock = -100.0          # (nobody is built in this test)
	others.update(0.016, 1000.0)
	assert_true(others._bunch.spots.has(3), "and get a place when they come near")
	scene.free()
	group.free()


func test_a_weapon_gets_plain_paint_for_the_realistic_look() -> void:
	var w := Weapon.build(3)
	var parts := w.find_children("*", "MeshInstance3D", true, false)
	assert_true(parts.size() > 0, "a chainsaw has parts")
	var colour: Variant = (parts[0] as MeshInstance3D).material_override.get_shader_parameter("albedo")
	OtherRiders.light_bike(w)
	for mi: MeshInstance3D in parts:
		assert_true(mi.material_override is StandardMaterial3D, "no banded paint left on %s" % mi.name)
	var lit: StandardMaterial3D = (parts[0] as MeshInstance3D).material_override
	assert_true(absf(lit.albedo_color.r - colour.x) < 0.001 and absf(lit.albedo_color.g - colour.y) < 0.001 and absf(lit.albedo_color.b - colour.z) < 0.001, "in the same colour")
	OtherRiders.light_bike(w)
	assert_true((parts[0] as MeshInstance3D).material_override == lit, "going over it again changes nothing")
	w.free()
