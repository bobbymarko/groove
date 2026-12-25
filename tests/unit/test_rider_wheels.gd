extends TestCase
## Riding forward (+Z), the tops of the wheels roll forward, on both bikes.


func test_wheels_roll_forward() -> void:
	for bike: String in ["city", "fat", "bmx"]:
		var r := Rider.new()
		r.look = {"bike": bike}
		r._ready()          # the tree is not running yet, so nothing else calls it
		for wheel: Node3D in [r._front_wheel, r._rear_wheel]:
			var top: Vector3 = wheel.basis.inverse() * Vector3.UP
			r._roll_wheels(0.05)
			assert_true((wheel.basis * top).z > 0.0, "wheel top moves forward (%s)" % bike)
		r.free()
