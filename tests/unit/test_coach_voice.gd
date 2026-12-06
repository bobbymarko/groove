extends TestCase
## The coach's voice (Settings → Coach voice): what is spoken, and the model download.


func test_notes_lose_the_symbols_that_only_read_well_on_screen() -> void:
	assert_eq(CoachVoice.spoken("Wednesday = Zwift intensity."), "Wednesday is Zwift intensity.")
	assert_eq(CoachVoice.spoken("Workout complete   → Summary"), "Workout complete Summary")
	assert_eq(CoachVoice.spoken("Hold 95 rpm."), "Hold 95 rpm.")


func test_the_model_is_pinned_and_its_weights_are_checked() -> void:
	var voice := preload("res://core/voice/voice_model.gd")
	assert_eq(voice.COMMIT.length(), 40)
	for f in voice.FILES:
		if str(f[0]).ends_with(".gguf") or str(f[0]).ends_with(".safetensors"):
			assert_eq(str(f[2]).length(), 64, "%s has a sha256" % f[0])
	assert_eq(voice.size_text(), "65 MB")
