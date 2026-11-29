extends SceneTree
## Headless whole seasons: fixtures, table, meters, endings, observation and determinism. Exit code 1 on failure.
## Season i uses seed S + i, club i % 8 and race i % 3; your match is played headless like the rest.
## godot_console --headless --path . --script res://tests/run_season.gd -- --seed 1 --seasons 20

const ENDING_CASES: Array = [  # [citizens, eye, expected Season.Ending]
	[15.0, 50.0, Season.Ending.SACKED],
	[50.0, 15.0, Season.Ending.SACKED],
	[25.0, 25.0, Season.Ending.SMITTEN],
	[15.0, 15.0, Season.Ending.SMITTEN],
	[26.0, 25.0, Season.Ending.NONE],
	[16.0, 50.0, Season.Ending.NONE],
]

var _failed: bool = false


func _init() -> void:
	var seed_base := 1
	var seasons := 20
	var args := OS.get_cmdline_user_args()
	for i in args.size() - 1:
		match args[i]:
			"--seed":
				seed_base = args[i + 1].to_int()
			"--seasons":
				seasons = args[i + 1].to_int()
	var started := Time.get_ticks_msec()
	var balance := load("res://data/balance.tres") as BalanceData
	var clubs := Season.load_clubs()
	var races := Season.load_races()
	for c in ENDING_CASES:
		var got := Season.ending_for(c[0], c[1], balance)
		if got != c[2]:
			_fail("ending_for(%.0f, %.0f) is %s, expected %s" % [c[0], c[1], Season.Ending.keys()[got], Season.Ending.keys()[c[2]]])

	var endings: Array[int] = [0, 0, 0, 0, 0]  # by Season.Ending
	var stats := {"cit": [], "eye": [], "cit_final": [], "eye_final": [], "ending_final": [], "goals": 0, "matches": 0,
		"home_wins": 0,
		"draws": 0, "tier_decided": 0, "higher_tier_wins": 0, "player_matches": 0}
	for s in seasons:
		var r := _run(seed_base + s, s % clubs.size(), races[s % races.size()], balance, clubs, stats)
		endings[r["ending"]] += 1

	var first: int = _run(seed_base, 0, races[0], balance, clubs, {})["hash"]
	var second: int = _run(seed_base, 0, races[0], balance, clubs, {})["hash"]
	if first != second:
		_fail("season seed %d played twice gave two different seasons" % seed_base)

	var n := float(maxi(seasons, 1))
	print("seasons: %d  seed: %d  (%d of your matches, %d matches in all)" % [
		seasons, seed_base, stats["player_matches"], stats["matches"]])
	print("endings: champion %d, mid-table %d, sacked %d, smitten %d" % [
		endings[Season.Ending.CHAMPION], endings[Season.Ending.MID_TABLE], endings[Season.Ending.SACKED],
		endings[Season.Ending.SMITTEN]])
	_print_spread("citizens change per match", stats["cit"])
	_print_spread("eye change per match", stats["eye"])
	print("final meters (avg): citizens %.1f, eye %.1f" % [_mean(stats["cit_final"]), _mean(stats["eye_final"])])
	var by_ending := PackedStringArray()
	var eye_sacks := 0
	for e in [Season.Ending.CHAMPION, Season.Ending.MID_TABLE, Season.Ending.SACKED, Season.Ending.SMITTEN]:
		var eyes := PackedStringArray()
		var sorted: Array = []
		for i in stats["eye_final"].size():
			if stats["ending_final"][i] == e:
				sorted.append(stats["eye_final"][i])
				eye_sacks += int(e == Season.Ending.SACKED and stats["eye_final"][i] <= balance.sack_threshold)
		sorted.sort()
		for v: float in sorted:
			eyes.append("%.1f" % v)
		by_ending.append("%s %s" % [Season.Ending.keys()[e].to_lower(), " ".join(eyes) if eyes.size() > 0 else "-"])
	print("final eye by ending: %s (sacked by the eye: %d)" % [" | ".join(by_ending), eye_sacks])
	var m := float(maxi(stats["matches"], 1))
	print("goals per match %.2f | home wins %.1f%%, draws %.1f%% | higher tier wins %.1f%% of decided matches" % [
		stats["goals"] / m, 100.0 * stats["home_wins"] / m, 100.0 * stats["draws"] / m,
		100.0 * stats["higher_tier_wins"] / maxi(stats["tier_decided"], 1)])
	print("wall time: %.1f s (%.2f s per season)" % [(Time.get_ticks_msec() - started) / 1000.0,
		(Time.get_ticks_msec() - started) / 1000.0 / (n + 2.0)])
	if first == second:
		print("determinism: OK")
	if not _failed:
		print("fixture / table / meter range / ending / observation checks: OK")
	quit(1 if _failed else 0)


## Plays one whole season as club `club` with `race`, checking it as it goes, and adds to `stats` (if not empty).
func _run(season_seed: int, club: int, race: ManagerData, balance: BalanceData, clubs: Array[ClubData],
		stats: Dictionary) -> Dictionary:
	var season := Season.new(season_seed, balance, clubs)
	season.choose(club, race)
	_check_fixtures(season)
	var trace: Array = []
	while season.ending == Season.Ending.NONE:
		var day := season.matchday
		var sim := season.create_player_match()
		season.play_headless(sim, true)
		if season.observed_ticks != sim.tick:
			_fail("seed %d matchday %d: observed %d ticks of a %d-tick match" % [season_seed, day, season.observed_ticks, sim.tick])
		var before := Vector2(season.citizens, season.eye)
		season.finish_matchday(sim)
		trace.append_array([season.citizens, season.eye])
		if not stats.is_empty():
			stats["cit"].append(season.citizens - before.x)
			stats["eye"].append(season.eye - before.y)
			stats["player_matches"] += 1
		for meter in [season.citizens, season.eye]:
			if meter < 0.0 or meter > Season.METER_MAX:
				_fail("seed %d matchday %d: a meter is at %.2f" % [season_seed, day, meter])
		var due := Season.ending_for(season.citizens, season.eye, balance)
		if due != Season.Ending.NONE and season.ending != due:
			_fail("seed %d matchday %d: meters %.1f / %.1f call for %s but the run says %s" % [season_seed, day,
				season.citizens, season.eye, Season.Ending.keys()[due], Season.Ending.keys()[season.ending]])
		if due == Season.Ending.NONE and season.ending in [Season.Ending.SACKED, Season.Ending.SMITTEN]:
			_fail("seed %d matchday %d: run ended %s with meters %.1f / %.1f" % [season_seed, day,
				Season.Ending.keys()[season.ending], season.citizens, season.eye])
		if season.matchday != day + 1:
			_fail("seed %d: matchday went from %d to %d" % [season_seed, day, season.matchday])
	if season.matchday < Season.MATCHDAYS and not season.ending in [Season.Ending.SACKED, Season.Ending.SMITTEN]:
		_fail("seed %d: run ended %s after matchday %d" % [season_seed, Season.Ending.keys()[season.ending], season.matchday])
	for d in range(season.matchday, Season.MATCHDAYS):  # nothing is played after the run ends
		for r: Vector2i in season.results[d]:
			if r != Season.NO_RESULT:
				_fail("seed %d: matchday %d has a result after the run ended" % [season_seed, d])
	_check_table(season)
	for d in season.matchday:
		for i in season.fixtures[d].size():
			var f: Vector2i = season.fixtures[d][i]
			var r: Vector2i = season.results[d][i]
			trace.append(r)
			if stats.is_empty():
				continue
			stats["matches"] += 1
			stats["goals"] += r.x + r.y
			stats["home_wins"] += int(r.x > r.y)
			stats["draws"] += int(r.x == r.y)
			var tiers := Vector2i(clubs[f.x].tier, clubs[f.y].tier)
			if r.x != r.y:
				stats["tier_decided"] += 1
				stats["higher_tier_wins"] += int((r.x > r.y) == (tiers.x > tiers.y))
	if not stats.is_empty():
		stats["cit_final"].append(season.citizens)
		stats["eye_final"].append(season.eye)
		stats["ending_final"].append(season.ending)
	trace.append(season.ending)
	return {"ending": season.ending, "hash": trace.hash()}


## Every club plays 14: 7 at home, 7 away, and each other club once at home and once away.
func _check_fixtures(season: Season) -> void:
	var n := season.clubs.size()
	if season.fixtures.size() != Season.MATCHDAYS:
		_fail("seed %d: %d matchdays" % [season.season_seed, season.fixtures.size()])
	var home: Array[int] = []
	var away: Array[int] = []
	home.resize(n)
	away.resize(n)
	var met := {}  # Vector2i(home, away) -> times
	for day in season.fixtures:
		var seen := {}
		for f: Vector2i in day:
			home[f.x] += 1
			away[f.y] += 1
			met[f] = met.get(f, 0) + 1
			if seen.has(f.x) or seen.has(f.y) or f.x == f.y:
				_fail("seed %d: a club plays twice on one matchday" % season.season_seed)
			seen[f.x] = true
			seen[f.y] = true
	for c in n:
		if home[c] != 7 or away[c] != 7:
			_fail("seed %d: club %d has %d home and %d away" % [season.season_seed, c, home[c], away[c]])
		for o in n:
			if o != c and met.get(Vector2i(c, o), 0) != 1:
				_fail("seed %d: club %d hosts club %d %d times" % [season.season_seed, c, o, met.get(Vector2i(c, o), 0)])


## The table must add up to the results, recounted here from scratch.
func _check_table(season: Season) -> void:
	var played := {}
	var points := {}
	var gf := {}
	var ga := {}
	for d in season.fixtures.size():
		for i in season.fixtures[d].size():
			var r: Vector2i = season.results[d][i]
			if r == Season.NO_RESULT:
				continue
			var f: Vector2i = season.fixtures[d][i]
			for side in 2:
				var club := f.x if side == 0 else f.y
				var scored := r.x if side == 0 else r.y
				var conceded := r.y if side == 0 else r.x
				played[club] = played.get(club, 0) + 1
				gf[club] = gf.get(club, 0) + scored
				ga[club] = ga.get(club, 0) + conceded
				points[club] = points.get(club, 0) + (3 if scored > conceded else (1 if scored == conceded else 0))
	var rows := season.table()
	for i in rows.size():
		var row: Dictionary = rows[i]
		var c: int = row["club"]
		if row["played"] != played.get(c, 0) or row["points"] != points.get(c, 0) or row["gf"] != gf.get(c, 0) \
				or row["ga"] != ga.get(c, 0) or row["gd"] != gf.get(c, 0) - ga.get(c, 0) \
				or row["won"] + row["drawn"] + row["lost"] != row["played"]:
			_fail("seed %d: table row for club %d doesn't match the results: %s" % [season.season_seed, c, row])
		if i > 0 and rows[i - 1]["points"] < row["points"]:
			_fail("seed %d: table out of order at row %d" % [season.season_seed, i])


func _print_spread(label: String, values: Array) -> void:
	var abs_sum := 0.0
	var lo := INF
	var hi := -INF
	for v: float in values:
		abs_sum += absf(v)
		lo = minf(lo, v)
		hi = maxf(hi, v)
	print("%s: mean %+.2f, mean |change| %.2f, min %+.2f, max %+.2f" % [label, _mean(values),
		abs_sum / maxi(values.size(), 1), lo, hi])


func _mean(values: Array) -> float:
	var total := 0.0
	for v: float in values:
		total += v
	return total / maxi(values.size(), 1)


func _fail(message: String) -> void:
	if not _failed:
		printerr("FAIL: " + message)
	_failed = true
