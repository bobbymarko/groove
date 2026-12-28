extends TestCase
## The panel that slides in from the right (SideSheet): open, sliding shut, shut.

const IN_TREE := true            ## it slides on a tween


func _sheet() -> SideSheet:
	var s := SideSheet.new()
	((Engine.get_main_loop() as SceneTree).root as Window).add_child(s)
	return s


## While it slides shut it still counts as open (the ride screen and mods
## ask is_open), and is_closing tells the two apart (the coach's guide:
## what is in a sheet on its way out is about to go).
func test_sliding_shut_is_still_open_and_says_so() -> void:
	var s := _sheet()
	assert_false(s.is_open())
	assert_false(s.is_closing())
	s.show_content(Control.new())
	assert_true(s.is_open())
	assert_false(s.is_closing())
	s.close()
	assert_true(s.is_open(), "visible until the slide ends")
	assert_true(s.is_closing())
	s.show_content(Control.new())      # opened again before it had gone
	assert_true(s.is_open())
	assert_false(s.is_closing())
	s.free()


## A second close (another click on the dimmed part) used to start the slide over.
func test_closing_twice_does_not_start_the_slide_again() -> void:
	var s := _sheet()
	s.show_content(Control.new())
	s.close()
	var slide := s._tween
	s.close()
	assert_true(s._tween == slide and slide.is_valid(), "the first slide carries on")
	s.free()
