extends TestCase
## The workout graph's heart-rate line.


## No reading (0 bpm) is a gap: one mark for the whole of it, so the line is drawn
## in pieces instead of straight across the time the strap was off.
func test_heart_rate_line_breaks_where_there_was_no_reading() -> void:
	var g := WorkoutGraph.new()
	g.add_heart_rate(0.0, 0)
	assert_eq(g._hr_values.size(), 0, "nothing before the first beat")
	g.add_heart_rate(1.0, 120)
	g.add_heart_rate(2.0, 121)
	g.add_heart_rate(3.0, 0)
	g.add_heart_rate(4.0, 0)
	g.add_heart_rate(5.0, 130)
	assert_eq(g._hr_values.size(), 4)
	assert_true(is_nan(g._hr_values[2]), "the gap is marked once")
	assert_near(g._hr_values[3], 130.0)
	g.free()
