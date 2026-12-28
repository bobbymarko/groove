extends TestCase
## The screenshot viewer (Lightbox).

const IN_TREE := true            ## it is built in _ready
const PICTURE := "res://assets/images/splash.png"
const NOT_A_PICTURE := "res://tests/fixtures/sample.gpx"


## A shot that will not load (cut short by a crash, or deleted meanwhile) used
## to leave the one before it on screen under the new file's name.
func test_a_shot_that_will_not_load_shows_nothing() -> void:
	var lb := Lightbox.new()
	lb._paths = [PICTURE, NOT_A_PICTURE] as Array[String]
	((Engine.get_main_loop() as SceneTree).root as Window).add_child(lb)
	assert_true(lb._image.texture != null, "the first shot is shown")
	assert_true(lb._caption.text.begins_with("splash.png"), lb._caption.text)
	lb._step(1)
	assert_true(lb._caption.text.begins_with("sample.gpx"), lb._caption.text)
	assert_true(lb._image.texture == null, "no picture under the name of one that did not load")
	lb._step(1)                        # and round to the first again
	assert_true(lb._image.texture != null, "the first shot is back")
	lb.free()
