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
		assert_true(str(p.license) in ["CC0", "Groove"], str(p.id))
		for body: String in p.bodies:
			assert_true(ResourceLoader.exists(CharacterLook.DIR + str(p.bodies[body].file)), str(p.bodies[body].file))
			if str(p.bodies[body].get("tex", "")) != "":       # beards and clipped hair are drawn, not pictures
				assert_true(ResourceLoader.exists(CharacterLook.DIR + str(p.bodies[body].tex)), str(p.bodies[body].tex))


func test_cover_bits_are_unique() -> void:
	# On each body: a top for men and one for women may share theirs.
	for body: String in CharacterLook.bodies():
		var seen := {}
		for p: Dictionary in CharacterLook.catalog().parts:
			if p.has("bit") and p.bodies.has(body):
				var bit := int(p.bit)
				assert_true(bit >= 0 and bit < 15, str(p.id))
				assert_false(seen.has(bit), "bit %d used twice" % bit)
				seen[bit] = true


## Our own riding clothes (tools/build_kit.py) have no cover bit: each names the older
## part whose skin it also hides, and that part has to be there on the same body.
func test_riding_clothes_fit_both_bodies() -> void:
	for id: String in ["top_xc", "top_trail", "bottom_bib", "bottom_trail", "shoes_xc", "helmet_trail", "glasses_shield"]:
		var p := CharacterLook.part(id)
		for body: String in CharacterLook.bodies():
			assert_true(p.bodies.has(body), id + " " + body)
			assert_true(ResourceLoader.exists(CharacterLook.DIR + "thumbs/%s/%s.png" % [body, id]), id + " picture")
			if p.has("hides"):
				assert_true(CharacterLook.catalog().parts.any(func(o: Dictionary) -> bool:
					return o.has("bit") and int(o.bit) == int(p.hides) and o.kind == p.kind and o.bodies.has(body)), id + " hides skin on " + body)


func test_an_older_look_has_no_helmet() -> void:
	var old := CharacterLook.default_look()
	old.parts.erase("helmet")
	assert_eq(str(CharacterLook.sanitize(old).parts.helmet.id), "")


## All hair, on both bodies, lies inside the helmet above its rim.
func test_hair_goes_under_the_helmet() -> void:
	for body: String in CharacterLook.bodies():
		var crown: Dictionary = CharacterLook.part("helmet_trail").bodies[body].crown
		var c := Vector3(crown.c[0], crown.c[1], crown.c[2])
		var r := Vector3(crown.r[0], crown.r[1], crown.r[2])
		var top := -INF                   # the highest the rim gets: above it all is helmet
		for k: Array in crown.rim:
			top = maxf(top, float(k[1]))
		var who := MhCharacter.new()
		who.look = CharacterLook.default_look(body)
		for h: Dictionary in CharacterLook.parts_of("hair", body):
			var file := str(h.bodies[body].file)
			var scene: Node = (load(CharacterLook.DIR + file) as PackedScene).instantiate()
			var n := 0
			for mi: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
				var mesh := who._under_helmet(mi.mesh, file, "helmet_trail")
				for s in mesh.get_surface_count():
					for p: Vector3 in mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]:
						if p.y > top:
							n += 1
							if ((p - c) / r).length() > 1.001:
								assert_true(false, "%s sticks out on %s" % [h.id, body])
								break
			assert_true(n > 0, "%s on %s has hair up there" % [h.id, body])
			scene.free()
		who.free()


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


func test_old_hair_colours_become_natural() -> void:
	var look := CharacterLook.default_look()
	look.parts.hair.color = "#D8B06A"
	look.parts.beard = {"id": "beard_full", "color": "#8a5a2a"}
	look.parts.top.color = "#8a5a2a"
	var s := CharacterLook.sanitize(look)
	assert_eq(s.parts.hair.color, "#c9a67d")
	assert_eq(s.parts.beard.color, "#6d5542")
	assert_eq(s.parts.top.color, "#8a5a2a", "only hair")
	for old: String in CharacterLook.NATURAL_HAIR:
		assert_false(CharacterLook.NATURAL_HAIR.has(CharacterLook.NATURAL_HAIR[old]), "settles in one go")


func test_choices_and_colours_survive() -> void:
	var look := CharacterLook.default_look()
	look.body = "female"
	look.skin = "dark"
	look.parts.hair = {"id": "hair_ponytail", "color": "#aabbcc"}
	look.parts.glasses = {"id": "glasses_round", "color": "#000000"}
	look.parts.beard = {"id": "", "color": ""}
	look.parts.top = {"id": "top_tank", "color": "nope"}
	var s := CharacterLook.sanitize(look)
	assert_eq(s.body, "female")
	assert_eq(s.skin, "dark")
	assert_eq(s.parts.hair.color, "#aabbcc")
	assert_eq(s.parts.glasses.id, "glasses_round")
	assert_eq(s.parts.beard.id, "")
	assert_eq(s.parts.top.color, str(CharacterLook.part("top_tank").color), "a bad colour is the part's own")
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


func test_a_saved_fat_bike_stays() -> void:
	var look := CharacterLook.default_look()
	look.bike = "fat"
	assert_eq(str(CharacterLook.sanitize(look).bike), "fat")


func test_each_body_has_its_own_parts() -> void:
	assert_true(CharacterLook.parts_of("beard", "female").is_empty(), "no beards for the woman")
	assert_true(CharacterLook.parts_of("beard", "male").size() >= 3, "beards for the man")
	var look := CharacterLook.default_look("male")
	look.parts.hair.color = "#aabbcc"
	look.parts.beard = {"id": "beard_full", "color": "#aabbcc"}
	look.body = "female"
	var s := CharacterLook.sanitize(look)
	assert_true(CharacterLook.part(str(s.parts.hair.id)).bodies.has("female"), "changing body changes to hair she has")
	assert_eq(s.parts.hair.color, "#aabbcc", "in the same colour")
	assert_eq(s.parts.beard.id, "", "and no beard")
	for body: String in CharacterLook.bodies():
		var d := CharacterLook.default_look(body)
		assert_eq(CharacterLook.sanitize(d), d, body + " default")
		for slot: String in ["hair", "top", "bottom", "shoes"]:
			assert_true(CharacterLook.parts_of(slot, body).size() >= 3, body + " has a choice of " + slot)


func test_random_looks_only_use_the_bodys_parts() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for i in 200:
		var l := CharacterEditor.random_look(CharacterLook.default_look(), "", rng)
		assert_eq(CharacterLook.sanitize(l), l)
		for slot: String in CharacterLook.SLOTS:
			if str(l.parts[slot].id) != "":
				assert_true(CharacterLook.part(str(l.parts[slot].id)).bodies.has(l.body), "%s on %s" % [l.parts[slot].id, l.body])
	for i in CharacterEditor.PRESETS.size():
		var p := CharacterEditor.preset_look(i, "city")
		for slot: String in CharacterEditor.PRESETS[i].parts:
			assert_eq(str(p.parts[slot].id), str(CharacterEditor.PRESETS[i].parts[slot][0]), "preset " + str(CharacterEditor.PRESETS[i].name))


func test_new_riders_start_on_the_hardtail() -> void:
	assert_eq(CharacterLook.default_look().bike, "hardtail")
	assert_eq(CharacterLook.sanitize({"bike": "city"}).bike, "city", "a saved bike stays")


func test_the_bmx_and_its_paint() -> void:
	var look := CharacterLook.default_look()
	look.bike = "bmx"
	look.bike_color = "#2f6fd0"
	assert_eq(CharacterLook.sanitize(look).bike, "bmx")
	assert_eq(CharacterLook.sanitize(look).bike_color, "#2f6fd0")
	look.bike_color = "shiny"
	assert_eq(CharacterLook.sanitize(look).bike_color, CharacterLook.DEFAULT_PAINT)


func test_mod_people_are_listed_and_kept() -> void:
	var file := ProjectSettings.globalize_path(RiderBody.SCENE_PATH)
	assert_eq(CharacterLook.register_mod_person("test", "hero", "Hero", file), "", "a rigged model is fine")
	var look := CharacterLook.default_look()
	look.person = "test/hero"
	assert_eq(CharacterLook.sanitize(look).person, "test/hero")
	assert_eq(CharacterLook.person_to_build(look).name, "Hero")
	var who := ModPerson.new()
	assert_true(who.build(CharacterLook.person_to_build(look)), "it builds: " + who.problem)
	assert_true(IdlePose.new(who.skeleton).ok(), "with every bone the game poses")
	var g := func(b: String) -> Vector3: return who.skeleton.get_bone_global_rest(who.skeleton.find_bone(b)).origin
	assert_near(g.call("thigh_l").distance_to(g.call("calf_l")) + g.call("calf_l").distance_to(g.call("foot_l")), ModPerson.LEG, 0.01, "legs that fit the bikes")
	assert_true(g.call("thigh_l").x > 0.0 and g.call("ball_l").z > g.call("foot_l").z, "facing forward")
	who.free()
	CharacterLook.unregister_mod("test")
	assert_true(CharacterLook.person_to_build(look).is_empty(), "without the mod: the rider made here")
	assert_eq(CharacterLook.sanitize(look).person, "test/hero", "but remembered")
	look.person = "../../etc"
	assert_eq(CharacterLook.sanitize(look).person, "", "junk is not a person")


func test_mod_people_bones_are_found_by_name() -> void:
	var rigs := {
		"mixamo": ["mixamorig_Hips", "mixamorig_Spine", "mixamorig_Head", "mixamorig_%sArm", "mixamorig_%sForeArm", "mixamorig_%sHand", "mixamorig_%sUpLeg", "mixamorig_%sLeg", "mixamorig_%sFoot"],
		"plain": ["Hips", "Spine", "Head", "%sUpperArm", "%sLowerArm", "%sHand", "%sUpperLeg", "%sLowerLeg", "%sFoot"],
		"biped": ["Bip001 Pelvis", "Bip001 Spine", "Bip001 Head", "Bip001 %.1s UpperArm", "Bip001 %.1s Forearm", "Bip001 %.1s Hand", "Bip001 %.1s Thigh", "Bip001 %.1s Calf", "Bip001 %.1s Foot"],
		"rigify": ["DEF-hips", "DEF-spine", "DEF-head", "DEF-upper_arm.%.1s", "DEF-forearm.%.1s", "DEF-hand.%.1s", "DEF-thigh.%.1s", "DEF-shin.%.1s", "DEF-foot.%.1s"],
		"vrm": ["J_Bip_C_Hips", "J_Bip_C_Spine", "J_Bip_C_Head", "J_Bip_%.1s_UpperArm", "J_Bip_%.1s_LowerArm", "J_Bip_%.1s_Hand", "J_Bip_%.1s_UpperLeg", "J_Bip_%.1s_LowerLeg", "J_Bip_%.1s_Foot"],
	}
	for rig: String in rigs:
		var names: Array = []
		for n: String in rigs[rig]:
			for side: String in (["Left", "Right"] if "%" in n else [""]):
				names.append(n.replace("%.1s", side.left(1)).replace("%s", side))
		assert_eq(ModPerson.missing(ModPerson.find_bones(names)), "", rig)
	assert_eq(ModPerson.find_bones(["mixamorig_LeftHandIndex2"]).get("index_02_l", ""), "mixamorig_LeftHandIndex2")
	assert_true("the head" in ModPerson.missing({"pelvis": "a", "upperarm_l": "a", "lowerarm_l": "a", "hand_l": "a", "thigh_l": "a", "calf_l": "a", "foot_l": "a", "upperarm_r": "a", "lowerarm_r": "a", "hand_r": "a", "thigh_r": "a", "calf_r": "a"}), "says what is missing")
	assert_eq(ModPerson.find_bones(["Noggin"], {"head": "Noggin"}).get("head", ""), "Noggin", "a named bone wins")


## Releases leave out camp/, tools/, tests/, design/ and build/ (export_presets.cfg): from there the BMX came out as the city bike.
func test_nothing_a_rider_loads_is_left_out_of_releases() -> void:
	assert_true(ResourceLoader.exists("res://assets/bike/bmx.glb"), "the BMX is there")
	for f in DirAccess.get_files_at("res://scene/rider"):
		if f.get_extension() == "gd":
			var code := FileAccess.get_file_as_string("res://scene/rider/" + f)
			for dir: String in ["camp", "tools", "tests", "design", "build"]:
				assert_true(not ('"res://%s/' % dir) in code, "%s loads from %s/" % [f, dir])


## The men's grown hair (tools/build_hair.py) is all there, grows on the head, and stays out of his eyes.
func test_hair_keeps_out_of_their_eyes() -> void:
	_out_of_the_eyes("male", 0.80, 10)
	_out_of_the_eyes("female", 0.76, 7)


## Hair may lie on the chest: only from the brow to the chin counts.
func _out_of_the_eyes(body: String, brow: float, styles: int) -> void:
	var grown := 0
	for h: Dictionary in CharacterLook.parts_of("hair", body):
		var entry: Dictionary = h.bodies[body]
		for file: String in [entry.file, entry.get("fuzz", ""), entry.get("ride", "")]:
			if file == "":
				continue
			var root := (load(CharacterLook.DIR + file) as PackedScene).instantiate()
			var near := 0
			var count := 0
			for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
				for v: Vector3 in mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
					count += 1
					near += int(v.z > 0.125 and v.y < brow and v.y > brow - 0.14 and absf(v.x) < 0.055)
			assert_true(count > 300, "%s has hair in %s" % [h.id, file])
			assert_eq(near, 0, "%s is in the eyes (%s)" % [h.id, body])
			root.free()
		grown += 1
	assert_eq(grown, styles)


func test_bags_take_a_colour_or_come_off() -> void:
	var look := CharacterLook.default_look()
	look.erase("bags")
	assert_eq(CharacterLook.sanitize(look).bags, CharacterLook.DEFAULT_BAGS, "looks from before there was a choice keep their bags")
	look.bags = "muddy"
	assert_eq(CharacterLook.sanitize(look).bags, CharacterLook.DEFAULT_BAGS)
	look.bike = "packer"
	for bags: String in ["#2b3c55", ""]:
		look.bags = bags
		assert_eq(CharacterLook.sanitize(look).bags, bags)
