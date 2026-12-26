class_name ScenePreset
extends RefCounted
## The selectable looks for the world. Each preset recolours the Palette,
## picks which Quaternius props to scatter, and says whether it snows.
## Winter is the reference look; the others reuse the same trail, terrain and
## mountains with different colours, trees and ground cover.

const ORDER := ["winter", "summer", "autumn", "spring", "desert", "birchwood", "coast", "dunes", "tropical", "apocalypse"]
const DEFAULT_TREE_SCALE := Vector2(0.45, 0.8)   # MegaKit pines are ~7 m tall at 1.0

const PRESETS := {
	"winter": {
		"name": "Winter", "description": "Groomed fat-bike trail through snowy pines",
		"colors": {},   # the Palette defaults
		"trees": ["Pine_1", "Pine_2", "Pine_3", "Pine_4", "Pine_5"],
		"dead": ["DeadTree_1", "DeadTree_2", "DeadTree_3", "DeadTree_4", "DeadTree_5"],
		"rocks": ["Rock_Medium_1", "Rock_Medium_2", "Rock_Medium_3"],
		"cover": [],
		"snow": true, "prop_snow": true, "sun_lift": 0.0, "dead_share": 0.04, "rain_chance": 0.0,
	},
	"summer": {
		"name": "Summer", "description": "Dusty singletrack under leafy trees",
		"colors": {
			"SKY_TOP": "4f8fd9", "SKY_MID": "8fb8e6", "SKY_LOW": "c9def0", "SKY_HORIZON": "e6eef5", "FOG": "d3e0ea",
			"SNOW": "7fb04f", "SNOW_MID": "6e9f43", "SNOW_SHADE": "5c8b3a", "SNOW_SHADOW": "56765e", "SNOW_BRIGHT": "9cc466",
			"TRAIL": "a08256", "TRAIL_DARK": "7f6443", "ROCK": "8b8f97", "ROCK_DARK": "5d6168",
			"MOUNTAIN_FAR": "c5d3df", "MOUNTAIN_FAR2": "aebfd0", "MOUNTAIN_MID": "8fa6ba", "MOUNTAIN_MID2": "7590a5", "MOUNTAIN_NEAR": "5b7a86",
			"MOUNTAIN_SNOW": "eef2f6",
			"PINE": "4d8f3c", "PINE_LIGHT": "9ccd5a", "PINE_DARK": "2c5a25", "TRUNK": "5a4634", "BRANCH": "6f5741", "BERRY": "d04a4a",
			"FLOWER": "e8e070", "FLOWER_DARK": "b08a30",
		},
		"trees": ["CommonTree_1", "CommonTree_2", "CommonTree_3", "CommonTree_4", "CommonTree_5", "Pine_2", "Pine_4"],
		"dead": [],
		"rocks": ["Rock_Medium_1", "Rock_Medium_2", "Rock_Medium_3"],
		"cover": ["Grass_Common_Tall", "Grass_Wispy_Tall", "Bush_Common", "Bush_Common_Flowers"],
		"snow": false, "prop_snow": false, "sun_lift": 28.0, "dead_share": 0.0, "rain_chance": 0.1,
	},
	"autumn": {
		"name": "Autumn", "description": "Amber woods, cool air, soft late light",
		"colors": {
			"SKY_TOP": "6f9ad4", "SKY_MID": "a9bfe0", "SKY_LOW": "e0cdbc", "SKY_HORIZON": "f3dfc8", "FOG": "e5d4c2",
			"SNOW": "b39a4c", "SNOW_MID": "a08a42", "SNOW_SHADE": "8a7638", "SNOW_SHADOW": "6a5a3c", "SNOW_BRIGHT": "c8b060",
			"TRAIL": "7d5c3c", "TRAIL_DARK": "5f4530", "ROCK": "8e8478", "ROCK_DARK": "5f574d",
			"MOUNTAIN_FAR": "d9c8c8", "MOUNTAIN_FAR2": "c4aeb4", "MOUNTAIN_MID": "a9909d", "MOUNTAIN_MID2": "8c7a8c", "MOUNTAIN_NEAR": "6f6a7e",
			"MOUNTAIN_SNOW": "f1ebe6",
			"PINE": "c2652a", "PINE_LIGHT": "eaa83c", "PINE_DARK": "7a3a18", "TRUNK": "4f3a2e", "BRANCH": "654a3a", "BERRY": "b8302e",
			"FLOWER": "d9a441", "FLOWER_DARK": "8a5a20",
		},
		"trees": ["CommonTree_1", "CommonTree_2", "CommonTree_3", "CommonTree_4", "CommonTree_5", "TwistedTree_1", "TwistedTree_2", "TwistedTree_3"],
		"dead": ["DeadTree_1", "DeadTree_2", "DeadTree_3"],
		"rocks": ["Rock_Medium_1", "Rock_Medium_2", "Rock_Medium_3"],
		"cover": ["Mushroom_Common", "Bush_Common", "Grass_Wispy_Tall"],
		"snow": false, "prop_snow": false, "sun_lift": 14.0, "dead_share": 0.06, "rain_chance": 0.25,
	},
	"spring": {
		"name": "Spring", "description": "Fresh green meadows and wildflowers",
		"colors": {
			"SKY_TOP": "6aa6e6", "SKY_MID": "a4c8ef", "SKY_LOW": "d8e6f4", "SKY_HORIZON": "eef4f8", "FOG": "dde8ef",
			"SNOW": "8cc45c", "SNOW_MID": "7ab24e", "SNOW_SHADE": "669c42", "SNOW_SHADOW": "4f7f4a", "SNOW_BRIGHT": "a8d86c",
			"TRAIL": "8f7a58", "TRAIL_DARK": "705e45", "ROCK": "8d929a", "ROCK_DARK": "60656d",
			"MOUNTAIN_FAR": "d6d5e6", "MOUNTAIN_FAR2": "bfc0da", "MOUNTAIN_MID": "9fa8c8", "MOUNTAIN_MID2": "8290b4", "MOUNTAIN_NEAR": "667c98",
			"MOUNTAIN_SNOW": "f6f6fa",
			"PINE": "5ea64a", "PINE_LIGHT": "b5e078", "PINE_DARK": "35702c", "TRUNK": "5a4634", "BRANCH": "6f5741", "BERRY": "e86aa0",
			"FLOWER": "f2a6c8", "FLOWER_DARK": "b0407a",
		},
		"trees": ["CommonTree_1", "CommonTree_2", "CommonTree_3", "CommonTree_4", "CommonTree_5", "Pine_1", "Pine_3"],
		"dead": [],
		"rocks": ["Rock_Medium_1", "Rock_Medium_2", "Rock_Medium_3"],
		"cover": ["Flower_3_Group", "Flower_4_Group", "Grass_Common_Tall", "Bush_Common_Flowers"],
		"snow": false, "prop_snow": false, "sun_lift": 22.0, "dead_share": 0.0, "rain_chance": 0.4,
	},
	"desert": {
		"name": "Desert", "description": "Sonoran desert: saguaros, cholla and granite",
		"colors": {
			"SKY_TOP": "6fa8e6", "SKY_MID": "a8cbee", "SKY_LOW": "e6d7c0", "SKY_HORIZON": "f4e3c8", "FOG": "eadbc4",
			"SNOW": "d8b77c", "SNOW_MID": "cba86a", "SNOW_SHADE": "b8935a", "SNOW_SHADOW": "8f7a5a", "SNOW_BRIGHT": "e8cd92",
			"TRAIL": "b08a58", "TRAIL_DARK": "8e6c42", "ROCK": "b0664a", "ROCK_DARK": "7a4432",
			"MOUNTAIN_FAR": "e6cdb8", "MOUNTAIN_FAR2": "d8b59d", "MOUNTAIN_MID": "c99a80", "MOUNTAIN_MID2": "b98066", "MOUNTAIN_NEAR": "a86a4c",
			"MOUNTAIN_SNOW": "eedcc6",
			"PINE": "5f9a4e", "PINE_LIGHT": "9cc86a", "PINE_DARK": "3a6a30", "TRUNK": "6a4a34", "BRANCH": "8a6446", "BERRY": "d04a4a",
			"FLOWER": "f07090", "FLOWER_DARK": "b03060",
		},
		"trees": ["un/Cactus_1.obj", "un/Cactus_2.obj", "un/Cactus_3.obj", "un/Cactus_4.obj", "un/Cactus_5.obj",
			"un/CactusFlowers_2.obj", "un/CactusFlowers_3.obj", "un/CactusFlowers_4.obj", "un/CactusFlowers_5.obj",
			"un/PalmTree_1.obj", "un/PalmTree_2.obj", "un/PalmTree_3.obj", "un/PalmTree_4.obj"],
		"tree_scale": [1.4, 2.2],
		"dead": [],
		"rocks": ["un/Rock_1.obj", "un/Rock_2.obj", "un/Rock_3.obj", "un/Rock_4.obj", "un/Rock_5.obj", "un/Rock_6.obj", "un/Rock_7.obj"],
		"cover": ["un/Plant_1.obj", "un/Plant_2.obj", "un/Plant_3.obj", "un/Grass.obj"],
		"snow": false, "prop_snow": false, "sun_lift": 40.0, "dead_share": 0.0, "rain_chance": 0.0, "tree_density": 0.28,
	},
	"canyon": {
		"name": "Canyon", "description": "Red rock walls, juniper and sage",
		"colors": {
			"SKY_TOP": "6fa8e6", "SKY_MID": "a8cbee", "SKY_LOW": "e6d7c0", "SKY_HORIZON": "f4e3c8", "FOG": "eadbc4",
			"SNOW": "d8b77c", "SNOW_MID": "cba86a", "SNOW_SHADE": "b8935a", "SNOW_SHADOW": "8f7a5a", "SNOW_BRIGHT": "e8cd92",
			"TRAIL": "b08a58", "TRAIL_DARK": "8e6c42", "ROCK": "b0664a", "ROCK_DARK": "7a4432",
			"MOUNTAIN_FAR": "e6cdb8", "MOUNTAIN_FAR2": "d8b59d", "MOUNTAIN_MID": "c99a80", "MOUNTAIN_MID2": "b98066", "MOUNTAIN_NEAR": "a86a4c",
			"MOUNTAIN_SNOW": "eedcc6",
			"PINE": "5f9a4e", "PINE_LIGHT": "9cc86a", "PINE_DARK": "3a6a30", "TRUNK": "6a4a34", "BRANCH": "8a6446", "BERRY": "d04a4a",
			"FLOWER": "f07090", "FLOWER_DARK": "b03060",
		},
		"trees": ["un/Cactus_1.obj", "un/Cactus_2.obj", "un/Cactus_3.obj", "un/Cactus_4.obj", "un/Cactus_5.obj",
			"un/CactusFlowers_2.obj", "un/CactusFlowers_3.obj", "un/CactusFlowers_4.obj", "un/CactusFlowers_5.obj",
			"un/PalmTree_1.obj", "un/PalmTree_2.obj", "un/PalmTree_3.obj", "un/PalmTree_4.obj"],
		"tree_scale": [1.4, 2.2],
		"dead": [],
		"rocks": ["un/Rock_1.obj", "un/Rock_2.obj", "un/Rock_3.obj", "un/Rock_4.obj", "un/Rock_5.obj", "un/Rock_6.obj", "un/Rock_7.obj"],
		"cover": ["un/Plant_1.obj", "un/Plant_2.obj", "un/Plant_3.obj", "un/Grass.obj"],
		"snow": false, "prop_snow": false, "sun_lift": 40.0, "dead_share": 0.0, "rain_chance": 0.0, "tree_density": 0.28,
	},
	"alpine": {
		"name": "Alpine", "description": "Flower meadows, moraine and glaciers",
		"colors": {
			"SKY_TOP": "4f8fd9", "SKY_MID": "8fb8e6", "SKY_LOW": "c9def0", "SKY_HORIZON": "e6eef5", "FOG": "d3e0ea",
			"SNOW": "7fb04f", "SNOW_MID": "6e9f43", "SNOW_SHADE": "5c8b3a", "SNOW_SHADOW": "56765e", "SNOW_BRIGHT": "9cc466",
			"TRAIL": "a08256", "TRAIL_DARK": "7f6443", "ROCK": "8b8f97", "ROCK_DARK": "5d6168",
			"MOUNTAIN_FAR": "c5d3df", "MOUNTAIN_FAR2": "aebfd0", "MOUNTAIN_MID": "8fa6ba", "MOUNTAIN_MID2": "7590a5", "MOUNTAIN_NEAR": "5b7a86",
			"MOUNTAIN_SNOW": "eef2f6",
			"PINE": "4d8f3c", "PINE_LIGHT": "9ccd5a", "PINE_DARK": "2c5a25", "TRUNK": "5a4634", "BRANCH": "6f5741", "BERRY": "d04a4a",
			"FLOWER": "e8e070", "FLOWER_DARK": "b08a30",
		},
		"trees": ["CommonTree_1", "CommonTree_2", "CommonTree_3", "CommonTree_4", "CommonTree_5", "Pine_2", "Pine_4"],
		"dead": [],
		"rocks": ["Rock_Medium_1", "Rock_Medium_2", "Rock_Medium_3"],
		"cover": ["Grass_Common_Tall", "Grass_Wispy_Tall", "Bush_Common", "Bush_Common_Flowers"],
		"snow": false, "prop_snow": false, "sun_lift": 28.0, "dead_share": 0.0, "rain_chance": 0.1,
	},
	"birchwood": {
		"name": "Birchwood", "description": "White birches and willows over soft green",
		"colors": {
			"SKY_TOP": "78aee4", "SKY_MID": "aacdee", "SKY_LOW": "dbe8f2", "SKY_HORIZON": "eef4f7", "FOG": "dfe9ee",
			"SNOW": "8fb85e", "SNOW_MID": "7ea650", "SNOW_SHADE": "6a9244", "SNOW_SHADOW": "50784c", "SNOW_BRIGHT": "aacf70",
			"TRAIL": "8a7050", "TRAIL_DARK": "6c563e", "ROCK": "8d929a", "ROCK_DARK": "60656d",
			"MOUNTAIN_FAR": "d3d8e6", "MOUNTAIN_FAR2": "bcc4d8", "MOUNTAIN_MID": "9daac4", "MOUNTAIN_MID2": "8292b0", "MOUNTAIN_NEAR": "687e98",
			"MOUNTAIN_SNOW": "f4f4f8",
			"PINE": "5da24a", "PINE_LIGHT": "b0dc78", "PINE_DARK": "35702c", "TRUNK": "e9e7e2", "BRANCH": "6f5741", "BERRY": "d0404a",
			"FLOWER": "f2d05a", "FLOWER_DARK": "b08a20",
		},
		"trees": ["un/BirchTree_1.obj", "un/BirchTree_2.obj", "un/BirchTree_3.obj", "un/BirchTree_4.obj", "un/BirchTree_5.obj",
			"un/Willow_1.obj", "un/Willow_2.obj", "un/Willow_3.obj"],
		"tree_scale": [1.3, 1.9],
		"dead": ["un/TreeStump.obj", "un/WoodLog.obj"],
		"rocks": ["Rock_Medium_1", "Rock_Medium_2", "Rock_Medium_3"],
		"cover": ["un/Flowers.obj", "un/Plant_1.obj", "un/BushBerries_1.obj", "Grass_Common_Tall"],
		"snow": false, "prop_snow": false, "sun_lift": 24.0, "dead_share": 0.05, "rain_chance": 0.3,
	},
	"coast": {
		"name": "Coast", "description": "Rocky headlands over the open sea",
		"colors": {
			"SKY_TOP": "5a93d6", "SKY_MID": "93bde6", "SKY_LOW": "cfe0ee", "SKY_HORIZON": "e8f0f5", "FOG": "d6e2ea",
			"SNOW": "9aa458", "SNOW_MID": "88924c", "SNOW_SHADE": "737e42", "SNOW_SHADOW": "5a6a5c", "SNOW_BRIGHT": "b8bc6e",
			"TRAIL": "a08a68", "TRAIL_DARK": "806c50", "ROCK": "9a958e", "ROCK_DARK": "6a6660",
			"MOUNTAIN_FAR": "c8d4e0", "MOUNTAIN_FAR2": "b0c0d2", "MOUNTAIN_MID": "90a4bc", "MOUNTAIN_MID2": "7690a8", "MOUNTAIN_NEAR": "5c7888",
			"MOUNTAIN_SNOW": "eef2f6",
			"PINE": "3f7a44", "PINE_LIGHT": "7fae5a", "PINE_DARK": "264a2a", "TRUNK": "5a4634", "BRANCH": "6f5741", "BERRY": "d04a4a",
			"FLOWER": "f0c040", "FLOWER_DARK": "b08a20",
		},
		"trees": ["Pine_1", "Pine_3", "Pine_4"],
		"dead": [],
		"rocks": ["Rock_Medium_1", "Rock_Medium_2", "Rock_Medium_3", "un/Rock_2.obj", "un/Rock_5.obj"],
		"cover": ["Grass_Common_Tall", "un/Plant_1.obj"],
		"snow": false, "prop_snow": false, "sun_lift": 24.0, "dead_share": 0.0, "rain_chance": 0.3, "tree_density": 0.45,
		"real_only": true,     # the sea is drawn only in the realistic look; Pixel and Smooth do not offer it
	},
	"dunes": {
		"name": "Dunes", "description": "Grassy dunes above a long sandy beach",
		"colors": {
			"SKY_TOP": "5a93d6", "SKY_MID": "93bde6", "SKY_LOW": "cfe0ee", "SKY_HORIZON": "e8f0f5", "FOG": "d6e2ea",
			"SNOW": "b5ac68", "SNOW_MID": "88924c", "SNOW_SHADE": "737e42", "SNOW_SHADOW": "5a6a5c", "SNOW_BRIGHT": "b8bc6e",
			"TRAIL": "a08a68", "TRAIL_DARK": "806c50", "ROCK": "9a958e", "ROCK_DARK": "6a6660",
			"MOUNTAIN_FAR": "c8d4e0", "MOUNTAIN_FAR2": "b0c0d2", "MOUNTAIN_MID": "90a4bc", "MOUNTAIN_MID2": "7690a8", "MOUNTAIN_NEAR": "5c7888",
			"MOUNTAIN_SNOW": "eef2f6",
			"PINE": "3f7a44", "PINE_LIGHT": "7fae5a", "PINE_DARK": "264a2a", "TRUNK": "5a4634", "BRANCH": "6f5741", "BERRY": "d04a4a",
			"FLOWER": "f0c040", "FLOWER_DARK": "b08a20",
		},
		"trees": ["Pine_1", "Pine_3", "Pine_4"],
		"dead": [],
		"rocks": ["Rock_Medium_1", "Rock_Medium_2", "Rock_Medium_3", "un/Rock_2.obj", "un/Rock_5.obj"],
		"cover": ["Grass_Common_Tall", "un/Plant_1.obj"],
		"snow": false, "prop_snow": false, "sun_lift": 24.0, "dead_share": 0.0, "rain_chance": 0.3, "tree_density": 0.45,
		"real_only": true,     # the sea is drawn only in the realistic look; Pixel and Smooth do not offer it
	},
	"tropical": {
		"name": "Tropical", "description": "Palms, white sand and a turquoise lagoon",
		"colors": {
			"SKY_TOP": "5a93d6", "SKY_MID": "93bde6", "SKY_LOW": "cfe0ee", "SKY_HORIZON": "e8f0f5", "FOG": "d6e2ea",
			"SNOW": "9aa458", "SNOW_MID": "88924c", "SNOW_SHADE": "737e42", "SNOW_SHADOW": "5a6a5c", "SNOW_BRIGHT": "b8bc6e",
			"TRAIL": "a08a68", "TRAIL_DARK": "806c50", "ROCK": "9a958e", "ROCK_DARK": "6a6660",
			"MOUNTAIN_FAR": "c8d4e0", "MOUNTAIN_FAR2": "b0c0d2", "MOUNTAIN_MID": "90a4bc", "MOUNTAIN_MID2": "7690a8", "MOUNTAIN_NEAR": "5c7888",
			"MOUNTAIN_SNOW": "eef2f6",
			"PINE": "3f7a44", "PINE_LIGHT": "7fae5a", "PINE_DARK": "264a2a", "TRUNK": "5a4634", "BRANCH": "6f5741", "BERRY": "d04a4a",
			"FLOWER": "f0c040", "FLOWER_DARK": "b08a20",
		},
		"trees": ["Pine_1", "Pine_3", "Pine_4"],
		"dead": [],
		"rocks": ["Rock_Medium_1", "Rock_Medium_2", "Rock_Medium_3", "un/Rock_2.obj", "un/Rock_5.obj"],
		"cover": ["Grass_Common_Tall", "un/Plant_1.obj"],
		"snow": false, "prop_snow": false, "sun_lift": 36.0, "dead_share": 0.0, "rain_chance": 0.2, "tree_density": 0.45,
		"real_only": true,     # the sea is drawn only in the realistic look; Pixel and Smooth do not offer it
	},
	"apocalypse": {
		"name": "Apocalypse", "description": "Ash, dead wood and a horde that grows with your effort",
		"colors": {
			"SKY_TOP": "2a1e22", "SKY_MID": "5a3532", "SKY_LOW": "8a4e3a", "SKY_HORIZON": "b46a44", "FOG": "7a4e42",
			"SNOW": "6f6a66", "SNOW_MID": "5e5955", "SNOW_SHADE": "4c4844", "SNOW_SHADOW": "3a3436", "SNOW_BRIGHT": "807b76",
			"TRAIL": "574f4a", "TRAIL_DARK": "3f3936", "ROCK": "6a5e58", "ROCK_DARK": "463c38",
			"MOUNTAIN_FAR": "9c7a70", "MOUNTAIN_FAR2": "846258", "MOUNTAIN_MID": "6c4c48", "MOUNTAIN_MID2": "573e3c", "MOUNTAIN_NEAR": "463236",
			"MOUNTAIN_SNOW": "8d7d78",
			"PINE": "5a5148", "PINE_LIGHT": "78706a", "PINE_DARK": "3a332e", "TRUNK": "2e2624", "BRANCH": "3e3430", "BERRY": "a03030",
			"FLOWER": "b04040", "FLOWER_DARK": "601818",
		},
		"trees": ["DeadTree_1", "DeadTree_2", "DeadTree_3", "DeadTree_4", "DeadTree_5", "un/TreeStump.obj", "un/WoodLog.obj"],
		"tree_scale": [0.7, 1.1],
		"dead": [],
		"rocks": ["un/Rock_1.obj", "un/Rock_2.obj", "un/Rock_3.obj", "un/Rock_4.obj", "un/Rock_5.obj", "un/Rock_6.obj", "un/Rock_7.obj"],
		"cover": ["un/Grass.obj"],
		"snow": false, "prop_snow": false, "sun_lift": 6.0, "dead_share": 0.0, "rain_chance": 0.15, "tree_density": 0.6,
		"zombies": true, "dust_dark": true,
	},
}


## Prop names are MegaKit glTFs unless they carry an extension ("un/Cactus_1.obj"
## is the Ultimate Nature Pack).
static func prop_path(n: String) -> String:
	return "res://assets/quaternius/" + (n if n.get_extension() != "" else n + ".gltf")


static func get_preset(id: String) -> Dictionary:
	return PRESETS.get(id, PRESETS["winter"])
