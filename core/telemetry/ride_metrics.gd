class_name RideMetrics
extends RefCounted
## Summary numbers for a ride from its 1 Hz samples.

## Returns {duration_s, avg_power, max_power, normalized_power, intensity_factor,
## tss, kj, avg_heart_rate, max_heart_rate, avg_cadence, distance_m,
## cadence_target_s, cadence_on_target_s}. The last two count seconds with a
## cadence target, and of those, seconds within CADENCE_TOLERANCE rpm of it.
const CADENCE_TOLERANCE := 5   # rpm either side of the target (matches the HUD)


## Share of targeted seconds ridden on cadence, 0..1, or -1 when nothing asked for a cadence.
static func cadence_compliance(m: Dictionary) -> float:
	var t := int(m.get("cadence_target_s", 0))
	return float(m.get("cadence_on_target_s", 0)) / t if t > 0 else -1.0


static func compute(samples: Array, ftp: int) -> Dictionary:
	var n := samples.size()
	if n == 0:
		return {"duration_s": 0, "avg_power": 0, "max_power": 0, "normalized_power": 0,
			"intensity_factor": 0.0, "tss": 0.0, "kj": 0.0, "avg_heart_rate": 0,
			"max_heart_rate": 0, "avg_cadence": 0, "distance_m": 0.0, "cadence_target_s": 0, "cadence_on_target_s": 0}
	var sum_p := 0
	var max_p := 0
	var sum_h := 0
	var n_h := 0
	var max_h := 0
	var sum_c := 0
	var n_c := 0
	var dist := 0.0
	var ct_s := 0
	var ct_on := 0
	for s in samples:
		var ct := int(s.get("ct", 0))
		if ct > 0:
			ct_s += 1
			if absi(int(s.get("c", 0)) - ct) <= CADENCE_TOLERANCE:
				ct_on += 1
		var p := int(s.get("p", 0))
		sum_p += p
		max_p = maxi(max_p, p)
		var h := int(s.get("h", 0))
		if h > 0:
			sum_h += h
			n_h += 1
			max_h = maxi(max_h, h)
		var c := int(s.get("c", 0))
		if c > 0:
			sum_c += c
			n_c += 1
		dist += float(s.get("v", 0.0)) / 3.6
		if s.has("d"):
			dist = float(s.d)   # a route ride: distance along the real route, as the ride file has it
	var avg_p := float(sum_p) / n
	var np := normalized_power(samples)
	var intensity := np / ftp if ftp > 0 else 0.0
	var tss := (n * np * intensity) / (ftp * 3600.0) * 100.0 if ftp > 0 else 0.0
	return {
		"duration_s": n,
		"avg_power": int(round(avg_p)),
		"max_power": max_p,
		"normalized_power": int(round(np)),
		"intensity_factor": intensity,
		"tss": tss,
		"kj": sum_p / 1000.0,
		"avg_heart_rate": int(round(float(sum_h) / n_h)) if n_h > 0 else 0,
		"max_heart_rate": max_h,
		"avg_cadence": int(round(float(sum_c) / n_c)) if n_c > 0 else 0,
		"distance_m": dist,
		"cadence_target_s": ct_s,
		"cadence_on_target_s": ct_on,
	}


## Coggan normalized power: 30 s rolling average, fourth power, mean, fourth root.
## Rides shorter than 30 s fall back to average power.
static func normalized_power(samples: Array) -> float:
	var n := samples.size()
	if n == 0:
		return 0.0
	if n < 30:
		var sum := 0.0
		for s in samples:
			sum += float(s.get("p", 0))
		return sum / n
	var window := 0.0
	var acc := 0.0
	var count := 0
	for i in n:
		window += float(samples[i].get("p", 0))
		if i >= 30:
			window -= float(samples[i - 30].get("p", 0))
		if i >= 29:
			var avg := window / 30.0
			acc += pow(avg, 4)
			count += 1
	return pow(acc / count, 0.25)


## Food energy from mechanical work: a cyclist is about 24 % efficient, so
## 1 kJ at the pedals costs about 1 kcal (1 / 4.184 / 0.24 = 0.996).
static func kcal_from_kj(kj: float) -> float:
	return kj * 0.996


const PIZZA_SLICE_KCAL := 285.0   # one slice of a 14-inch cheese pizza


static func pizza_slices(kcal: float) -> float:
	return kcal / PIZZA_SLICE_KCAL
