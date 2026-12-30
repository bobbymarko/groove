extends TestCase
## .mrc / .erg course files.

const MRC := """[COURSE HEADER]
VERSION = 2
UNITS = ENGLISH
DESCRIPTION = Two steps and a ramp
FILE NAME = sweetspot.mrc
MINUTES PERCENT
[END COURSE HEADER]
[COURSE DATA]
0.00	50
5.00	80
5.00	90
15.00	90
15.00	50
20.00	50
[END COURSE DATA]
[COURSE TEXT]
0	Spin easy	10
300	Sweet spot now	10
[END COURSE TEXT]
"""

const ERG := """[COURSE HEADER]
VERSION = 2
UNITS = ENGLISH
DESCRIPTION = watts file
FTP = 250
MINUTES WATTS
[END COURSE HEADER]
[COURSE DATA]
0.00	125
10.00	125
10.00	250
20.00	250
[END COURSE DATA]
"""


func test_mrc_segments() -> void:
	var w := ErgParser.parse(MRC, "mrc", 200)
	assert_true(w != null, ErgParser.last_error)
	assert_eq(w.segments.size(), 3)
	assert_eq(w.segments[0].kind, WorkoutSegment.Kind.WARMUP)
	assert_near(w.segments[0].power_low, 0.5)
	assert_near(w.segments[0].power_high, 0.8)
	assert_near(w.segments[1].duration, 600.0)
	assert_near(w.segments[1].power_low, 0.9)
	assert_eq(w.segments[1].kind, WorkoutSegment.Kind.STEADY)
	assert_near(w.total_duration(), 1200.0)
	assert_eq(w.name, "sweetspot")
	assert_eq(w.description, "Two steps and a ramp")
	assert_eq(w.text_events.size(), 2)
	assert_eq(w.text_events[1].message, "Sweet spot now")
	assert_near(float(w.text_events[1].time), 300.0)


## 65 % of 250 W is 162.5 W, shown as 163. Kept in a Vector2 (half-size
## numbers) it was 0.64999998, and came out as 162.
func test_targets_keep_their_full_precision() -> void:
	var w := ErgParser.parse("[COURSE DATA]\n0.00\t65\n5.00\t65\n[END COURSE DATA]\n", "mrc", 250)
	assert_true(w != null, ErgParser.last_error)
	assert_true(w.segments[0].power_low == 0.65, "exactly what the file says, not %.10f" % w.segments[0].power_low)
	assert_eq(int(round(w.segments[0].power_low * 250.0)), 163)
	assert_eq(w.segments[0].kind, WorkoutSegment.Kind.STEADY)


func test_erg_uses_file_ftp() -> void:
	var w := ErgParser.parse(ERG, "erg", 999)
	assert_true(w != null, ErgParser.last_error)
	assert_eq(w.segments.size(), 2)
	assert_near(w.segments[0].power_low, 0.5)
	assert_near(w.segments[1].power_low, 1.0)


func test_erg_without_ftp_uses_rider_ftp() -> void:
	# A Windows checkout gives this file CRLF line ends, and the header line must go either way.
	var no_ftp := ERG.replace("\r", "").replace("FTP = 250\n", "")
	assert_false("FTP" in no_ftp)
	var w := ErgParser.parse(no_ftp, "erg", 125)
	assert_true(w != null)
	assert_near(w.segments[1].power_low, 2.0)


func test_garbage() -> void:
	assert_true(ErgParser.parse("hello", "mrc", 200) == null)


## Split on spaces, the message is every word between the time and a closing duration.
func test_text_split_on_spaces_keeps_the_whole_message() -> void:
	var lines := ["[COURSE HEADER]", "MINUTES PERCENT", "[END COURSE HEADER]", "[COURSE DATA]", "0 50", "5 50", "[END COURSE DATA]",
		"[COURSE TEXT]", "0 Spin easy 10", "60 Hold it there", "120 Go 5", "[END COURSE TEXT]"]
	var w := ErgParser.parse("\n".join(lines), "mrc", 200)
	assert_true(w != null, ErgParser.last_error)
	assert_eq(w.text_events[0].message, "Spin easy")
	assert_eq(w.text_events[1].message, "Hold it there")
	assert_eq(w.text_events[2].message, "Go")
	var tabbed := ErgParser.parse(MRC, "mrc", 200)
	assert_eq(tabbed.text_events[0].message, "Spin easy")
