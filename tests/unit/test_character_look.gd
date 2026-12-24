extends TestCase
## The rider's look (CharacterLook): the MakeHuman parts catalog is whole, and
## a look from anywhere (settings, another rider in multiplayer, a newer
## Groove, a mod not installed here) always comes out as a rider we can build.


func test_catalog_files_are_there() -> void:
	assert_true(CharacterLook.available(), "parts.json")
	assert_eq(CharacterLook.bodies().size(), 2)
	for body: String in CharacterLook.bodies():
		assert_true(ResourceLoader.exists(CharacterLook.DIR + str(CharacterLook.body_info(body).file)), body)
		assert_true(CharacterLook.skins(body).size() >= 3, body + " skins")
		for s: Dictionary in CharacterLook.skins(body):
			assert_true(ResourceLoader.exists(CharacterLook.DIR + str(s.tex)), str(s.tex))
	for e: Dictionary in CharacterLook.eyes():
		assert_true(ResourceLoader.exists(CharacterLook.DIR + str(e.tex)), str(e.tex))
	for p: Dictionary in CharacterLook.catalog().parts:
		assert_true(str(p.kind) in CharacterLook.SLOTS, str(p.id))
		assert_eq(str(p.license), "CC0", str(p.id))
		for body: String in p.bodies:
			assert_true(ResourceLoader.exists(CharacterLook.DIR + str(p.bodies[body].file)), str(p.bodies[body].file))
			assert_true(ResourceLoader.exists(CharacterLook.DIR + str(p.bodies[body].tex)), str(p.bodies[body].tex))


func test_cover_bits_are_unique() -> void:
	var seen := {}
	for p: Dictionary in CharacterLook.catalog().parts:
		if p.has("bit"):
			var bit := int(p.bit)
			assert_true(bit >= 0 and bit < 16, str(p.id))
			assert_false(seen.has(bit), "bit %d used twice" % bit)
			seen[bit] = true


func test_default_look_is_whole() -> void:
	var d := CharacterLook.default_look()
	assert_eq(CharacterLook.sanitize(d), d)
	for slot: String in CharacterLook.REQUIRED:
		assert_true(str(d.parts[slot].id) != "", slot)


func test_junk_becomes_the_default() -> void:
	assert_eq(CharacterLook.sanitize(null), CharacterLook.default_look())
	assert_eq(CharacterLook.sanitize("hello"), CharacterLook.default_look())
	var odd := CharacterLook.sanitize({"body": "dragon", "skin": "plaid", "eyes": "laser",
		"parts": {"top": {"id": "space_suit", "color": "red"}, "hair": {"id": "top_polo", "color": "#123456"}}})
	assert_eq(odd.body, "male")
	assert_eq(odd.eyes, CharacterLook.default_look().eyes)
	assert_eq(odd.parts.top.id, CharacterLook.default_look().parts.top.id, "an unknown top is the default top")
	assert_eq(odd.parts.hair.id, CharacterLook.default_look().parts.hair.id, "a top is not hair")


func test_choices_and_colours_survive() -> void:
	var look := CharacterLook.default_look()
	look.body = "female"
	look.skin = "dark"
	look.parts.hair = {"id": "hair_ponytail", "color": "#aabbcc"}
	look.parts.glasses = {"id": "glasses_round", "color": "#000000"}
	look.parts.beard = {"id": "", "color": ""}
	look.parts.top = {"id": "top_polo", "color": "nope"}
	var s := CharacterLook.sanitize(look)
	assert_eq(s.body, "female")
	assert_eq(s.skin, "dark")
	assert_eq(s.parts.hair.color, "#aabbcc")
	assert_eq(s.parts.glasses.id, "glasses_round")
	assert_eq(s.parts.beard.id, "")
	assert_eq(s.parts.top.color, str(CharacterLook.part("top_polo").color), "a bad colour is the part's own")
	var round_trip: Variant = JSON.parse_string(JSON.stringify(CharacterLook.to_net(s)))
	assert_eq(CharacterLook.sanitize(round_trip), s, "what multiplayer sends builds the same rider")


func test_mod_bike_needs_the_mod() -> void:
	var id := CharacterLook.register_mod_bike("test-mod", "horse", "Horse", func(_r: Node3D) -> Node3D: return null)
	var look := CharacterLook.default_look()
	look.bike = id
	assert_eq(CharacterLook.sanitize(look).bike, id, "installed: kept")
	assert_true(CharacterLook.bikes().any(func(b: Dictionary) -> bool: return b.id == id), "listed with the bikes")
	assert_eq(CharacterLook.bike_to_build(look), id, "installed: ridden")
	CharacterLook.unregister_mod("test-mod")
	assert_eq(CharacterLook.sanitize(look).bike, id, "not installed (yet): still saved, so a mod that loads later finds it")
	assert_eq(CharacterLook.bike_to_build(look), CharacterLook.DEFAULT_BIKE, "not installed: the default bike is ridden")
	look.bike = "../../etc/passwd"
	assert_eq(CharacterLook.sanitize(look).bike, CharacterLook.DEFAULT_BIKE, "junk is not a mod's id")
	look.bike = "dragon"
	assert_eq(CharacterLook.sanitize(look).bike, CharacterLook.DEFAULT_BIKE, "an unknown game bike is the default")


func test_the_old_fat_bike_becomes_the_city_bike() -> void:
	var look := CharacterLook.default_look()
	look.bike = "fat"
	assert_eq(str(CharacterLook.sanitize(look).bike), "city", "a saved fat bike")
