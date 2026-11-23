extends Node
## Rally World — run/session state shared by every UI screen.
##
## Installed as the `Rally` autoload. It is the single source of truth for the
## stage list, the player's car, personal bests and the last run result, so the
## menu, stage select, HUD and results screen all read the same numbers.
##
##   Rally.select_stage(1)
##   Rally.format_time(Rally.get_stage()["gold"])
##   var result := Rally.make_result(418.322, [121.5, 148.2, 148.6], 196.4)

signal stage_selected(index: int)
signal result_recorded(result: Dictionary)

const SECTOR_NAMES_DEFAULT := ["SECTOR 1", "SECTOR 2", "SECTOR 3"]

## The three launch rallies. Times are in seconds (float) so they can be fed
## straight into timers and split math without parsing.
## Six rallies. `seed` drives the procedural layout, so every stage is a
## different road rather than the same corners in a different colour.
## `length_m` is the target centreline length; the generator builds to it.
const STAGES := [
	{
		"id": "nordic_pine",
		"name": "NORDIC PINE FOREST",
		"region": "JÄMTLAND · SWEDEN",
		"biome": 0, "seed": 11, "length_m": 560.0,
		"biome_name": "PINE FOREST",
		"surface": "WET / MUD", "weather": "HEAVY RAIN", "weather_icon": "RAIN",
		"length_km": 0.56, "grip": 0.58,
		"gold": 17.500, "silver": 18.900, "bronze": 20.800,
		"gold_splits": [5.900, 6.000, 5.600],
		"sectors": ["S1 · PINE GATE", "S2 · MUD HOLLOW", "S3 · RIDGE DESCENT"],
	},
	{
		"id": "sun_canyon",
		"name": "SUN-BAKED CANYON",
		"region": "ALMERÍA · SPAIN",
		"biome": 1, "seed": 23, "length_m": 640.0,
		"biome_name": "CANYON",
		"surface": "LOOSE GRAVEL", "weather": "CLEAR / DUST", "weather_icon": "SUN",
		"length_km": 0.64, "grip": 0.66,
		"gold": 20.000, "silver": 21.600, "bronze": 23.800,
		"gold_splits": [6.700, 6.800, 6.500],
		"sectors": ["S1 · MESA DROP", "S2 · DRY WASH", "S3 · QUARRY RUN"],
	},
	{
		"id": "alpine_snow",
		"name": "ALPINE SNOW PEAK",
		"region": "VALAIS · SWITZERLAND",
		"biome": 2, "seed": 37, "length_m": 600.0,
		"biome_name": "ALPINE SNOW",
		"surface": "ICE / SNOW", "weather": "SNOW · -8°C", "weather_icon": "SNOW",
		"length_km": 0.60, "grip": 0.42,
		"gold": 22.500, "silver": 24.300, "bronze": 26.700,
		"gold_splits": [7.600, 7.600, 7.300],
		"sectors": ["S1 · COL DE GLACE", "S2 · HAIRPIN CHAIN", "S3 · SUMMIT TRAVERSE"],
	},
	{
		"id": "frost_valley",
		"name": "FROST VALLEY",
		"region": "LAPLAND · FINLAND",
		"biome": 0, "seed": 51, "length_m": 520.0,
		"biome_name": "PINE FOREST",
		"surface": "PACKED SNOW", "weather": "FREEZING FOG", "weather_icon": "SNOW",
		"length_km": 0.52, "grip": 0.62,
		"gold": 16.200, "silver": 17.500, "bronze": 19.300,
		"gold_splits": [5.500, 5.400, 5.300],
		"sectors": ["S1 · FROZEN BOG", "S2 · LOGGING ROAD", "S3 · VALLEY DROP"],
	},
	{
		"id": "dust_basin",
		"name": "DUST BASIN",
		"region": "ATACAMA · CHILE",
		"biome": 1, "seed": 67, "length_m": 700.0,
		"biome_name": "CANYON",
		"surface": "DRY SAND", "weather": "HEAT HAZE", "weather_icon": "SUN",
		"length_km": 0.70, "grip": 0.70,
		"gold": 21.900, "silver": 23.600, "bronze": 26.000,
		"gold_splits": [7.400, 7.300, 7.200],
		"sectors": ["S1 · SALT FLAT", "S2 · WASH BOARD", "S3 · BASIN EDGE"],
	},
	{
		"id": "glacier_pass",
		"name": "GLACIER PASS",
		"region": "SVALBARD · NORWAY",
		"biome": 2, "seed": 83, "length_m": 660.0,
		"biome_name": "ALPINE SNOW",
		"surface": "BLUE ICE", "weather": "BLOWING SNOW", "weather_icon": "SNOW",
		"length_km": 0.66, "grip": 0.38,
		"gold": 24.800, "silver": 26.800, "bronze": 29.500,
		"gold_splits": [8.400, 8.300, 8.100],
		"sectors": ["S1 · ICE FALL", "S2 · CREVASSE RUN", "S3 · SUMMIT ROAD"],
	},
]

## Real Group A / Group B rally cars with period specification figures.
## power/torque are the quoted works figures, weights are dry/kerb weights.
const CARS := [
	{
		"id": "sport_quattro_s1_e2",
		"name": "AUDI SPORT QUATTRO S1 E2",
		"class": "GROUP B",
		"year": 1985,
		"engine": "2.1L I5 TURBO 20V",
		"power_hp": 473,
		"torque_nm": 549,
		"weight_kg": 1090,
		"drivetrain": "AWD",
		"gearbox": "6-SPEED",
		"zero_100": 3.1,
		"top_speed_kmh": 249,
		"number": "07",
	},
	{
		"id": "delta_integrale_evo",
		"name": "LANCIA DELTA HF INTEGRALE EVO",
		"class": "GROUP A",
		"year": 1992,
		"engine": "2.0L I4 TURBO 16V",
		"power_hp": 210,
		"torque_nm": 300,
		"weight_kg": 1350,
		"drivetrain": "AWD",
		"gearbox": "5-SPEED",
		"zero_100": 5.7,
		"top_speed_kmh": 220,
		"number": "04",
	},
	{
		"id": "escort_rs_cosworth",
		"name": "FORD ESCORT RS COSWORTH",
		"class": "GROUP A",
		"year": 1993,
		"engine": "2.0L I4 TURBO 16V",
		"power_hp": 227,
		"torque_nm": 299,
		"weight_kg": 1275,
		"drivetrain": "AWD",
		"gearbox": "5-SPEED",
		"zero_100": 5.8,
		"top_speed_kmh": 232,
		"number": "10",
	},
	{
		"id": "impreza_22b",
		"name": "SUBARU IMPREZA 22B STI",
		"class": "GROUP A",
		"year": 1998,
		"engine": "2.2L FLAT-4 TURBO",
		"power_hp": 280,
		"torque_nm": 363,
		"weight_kg": 1270,
		"drivetrain": "AWD",
		"gearbox": "5-SPEED",
		"zero_100": 4.9,
		"top_speed_kmh": 240,
		"number": "22",
	},
	{
		"id": "lancia_037",
		"name": "LANCIA RALLY 037",
		"class": "GROUP B",
		"year": 1983,
		"engine": "2.0L I4 SUPERCHARGED 16V",
		"power_hp": 280,
		"torque_nm": 300,
		"weight_kg": 1170,
		"drivetrain": "RWD",
		"gearbox": "5-SPEED",
		"zero_100": 4.8,
		"top_speed_kmh": 220,
		"number": "01",
	},
]

var selected_car := 0

## The car the player currently drives. Read-only view of CARS[selected_car].
var CAR: Dictionary:
	get:
		return CARS[selected_car]

const CO_DRIVER := "E. LINDQVIST"

## Live driving aids, adjustable from the pause menu mid-stage.
##   countersteer / traction / abs : 0.0 (raw) .. 1.0 (maximum help)
##   notes                        : EARLY / NORMAL / LATE pacenote lead
var assists := {
	"countersteer": 0.55,
	"traction": 0.45,
	"abs": 0.55,
	"notes": "NORMAL",
}

var selected_stage := 0
var last_result: Dictionary = {}

## Damage (0..100) the car carries out of the last stage. The service park on
## the results screen clears it; picking a stage from the menu starts fresh.
var stage_damage := 0.0

## Personal bests per stage id, in seconds. Updated by record_result().
var personal_bests := {
	"nordic_pine": 17.920,
	"sun_canyon": 412.744,
	"alpine_snow": 506.318,
}


# --------------------------------------------------------------- stage data ---

func get_stage_count() -> int:
	return STAGES.size()


func select_car(index: int) -> void:
	selected_car = clampi(index, 0, CARS.size() - 1)


## Power-to-weight in hp per tonne, used by the garage sheet.
func power_to_weight(car: Dictionary = {}) -> int:
	var entry: Dictionary = CAR if car.is_empty() else car
	return roundi(float(entry["power_hp"]) / (float(entry["weight_kg"]) / 1000.0))


func get_stage(index: int = -1) -> Dictionary:
	var i := selected_stage if index < 0 else index
	i = clampi(i, 0, STAGES.size() - 1)
	return STAGES[i]


func set_assist(key: String, value) -> void:
	assists[key] = value


func select_stage(index: int) -> void:
	selected_stage = clampi(index, 0, STAGES.size() - 1)
	stage_damage = 0.0      # A stage picked from the menu is a fresh car.
	stage_selected.emit(selected_stage)


func set_stage_damage(pct: float) -> void:
	stage_damage = clampf(pct, 0.0, 100.0)


## Service park: between stages the car is rebuilt, so damage never compounds
## into an unwinnable event.
func service_repair() -> void:
	stage_damage = 0.0


func next_stage() -> int:
	selected_stage = (selected_stage + 1) % STAGES.size()
	stage_selected.emit(selected_stage)
	return selected_stage


func get_personal_best(stage_id: String) -> float:
	return float(personal_bests.get(stage_id, INF))


## Best time across every stage -> {time, stage, index}.
func get_overall_best() -> Dictionary:
	var best_time := INF
	var best_index := 0
	for i in STAGES.size():
		var t := get_personal_best(STAGES[i]["id"])
		if t < best_time:
			best_time = t
			best_index = i
	return {
		"time": best_time if best_time < INF else 0.0,
		"stage": STAGES[best_index],
		"index": best_index,
		"driver": "%s / %s" % [CAR["class"], CAR["drivetrain"]],
	}


# ----------------------------------------------------------------- time math ---

## 00:00.000 — always 9 glyphs, computed from integer milliseconds so digits
## never jitter or round over 60.000 while the timer runs.
func format_time(seconds: float) -> String:
	if is_nan(seconds) or is_inf(seconds):
		return "--:--.---"
	var ms := int(round(maxf(seconds, 0.0) * 1000.0))
	var minutes := ms / 60000
	var secs := (ms / 1000) % 60
	var millis := ms % 1000
	return "%02d:%02d.%03d" % [minutes, secs, millis]


## Signed sector delta: -0.42 / +0.85 (two decimals, sign always shown).
func format_delta(seconds: float) -> String:
	var sign_char := "+"
	if seconds < 0.0:
		sign_char = "-"
	return "%s%.2f" % [sign_char, absf(seconds)]


func medal_for(stage: Dictionary, time: float) -> String:
	if time <= float(stage["gold"]):
		return "gold"
	if time <= float(stage["silver"]):
		return "silver"
	if time <= float(stage["bronze"]):
		return "bronze"
	return "none"


func medal_color(medal: String) -> Color:
	match medal:
		"gold":
			return Color("#f5c451")
		"silver":
			return Color("#c7d2de")
		"bronze":
			return Color("#c97c4a")
		_:
			return ThemeManager.TEXT_DIM


# -------------------------------------------------------------------- results ---

## Builds the result dictionary consumed by stage_complete.tscn.
## `sectors` are absolute sector times in seconds; missing entries fall back to
## an even split of `time`.
func make_result(time: float, sectors: Array = [], top_speed: float = 0.0,
		stage_index: int = -1) -> Dictionary:
	var index := selected_stage if stage_index < 0 else stage_index
	var stage: Dictionary = STAGES[clampi(index, 0, STAGES.size() - 1)]
	var gold_splits: Array = stage["gold_splits"]
	var split_times: Array = sectors.duplicate()
	if split_times.is_empty():
		split_times = [time / 3.0, time / 3.0, time / 3.0]

	var sector_rows: Array[Dictionary] = []
	var names: Array = stage.get("sectors", SECTOR_NAMES_DEFAULT)
	for i in split_times.size():
		var split := float(split_times[i])
		var target := float(gold_splits[i]) if i < gold_splits.size() else float(stage["gold"]) / 3.0
		sector_rows.append({
			"name": names[i] if i < names.size() else "SECTOR %d" % (i + 1),
			"time": split,
			"delta": split - target,
		})

	var medal := medal_for(stage, time)
	var pb := get_personal_best(stage["id"])
	var result := {
		"stage_index": index,
		"stage": stage,
		"time": time,
		"medal": medal,
		"sectors": sector_rows,
		"top_speed": top_speed,
		"delta_gold": time - float(stage["gold"]),
		"personal_best": time < pb,
		"previous_best": pb,
		"damage": stage_damage,
	}
	return result


## Stores the run, updates the PB table and notifies listeners.
func record_result(result: Dictionary) -> void:
	last_result = result
	var stage: Dictionary = result["stage"]
	var time := float(result["time"])
	if time < get_personal_best(stage["id"]):
		personal_bests[stage["id"]] = time
	result_recorded.emit(result)


## Preview-only sample result so stage_complete.tscn can be opened on its own.
## Never used when a real run has been recorded.
func preview_result() -> Dictionary:
	var stage: Dictionary = get_stage()
	var gold: float = stage["gold"]
	var time := gold * 0.984
	var splits: Array = []
	for split in stage["gold_splits"]:
		splits.append(float(split) * 0.984)
	return make_result(time, splits, 198.0)


func get_result() -> Dictionary:
	if last_result.is_empty():
		return preview_result()
	return last_result
