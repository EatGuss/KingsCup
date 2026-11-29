class_name Season
extends RefCounted
## One run through the league of Miravalle: eight clubs, a double round-robin of 14 matchdays, the table, and the two
## judges of your job, the Citizens (results) and the Eye (Panoptes, the King in the Sky). No nodes; one RNG seeded
## from the season seed, so the same seed and the same matches give the same season. Your match is played elsewhere
## (the match view, or play_headless() in tests) and handed to finish_matchday(); the rest of the matchday resolves
## here, headless.

enum Ending { NONE, CHAMPION, MID_TABLE, SACKED, SMITTEN }

const CLUB_IDS: Array[String] = [
	"veltrona", "fossanese", "ferranda", "lucenzia", "roccabruna", "cavallara", "selvantica", "torrazza",
]
const RACE_IDS: Array[String] = ["orc", "elf", "dwarf"]
const MATCHDAYS: int = 14
const METER_MAX: float = 100.0
## A results entry for a fixture not played yet.
const NO_RESULT: Vector2i = Vector2i(-1, -1)

var season_seed: int
var clubs: Array[ClubData] = []
## squads[club] is that club's 18 SquadGen.Players, generated for this season, in squad order.
var squads: Array[Array] = []
## Your club (an index into clubs) and manager, once choose() has run.
var player_club: int = -1
var player_manager: ManagerData
## fixtures[matchday] is that matchday's four Vector2i(home club, away club).
var fixtures: Array[Array] = []
## results[matchday][i] is fixtures[matchday][i]'s score, Vector2i(home goals, away goals), or NO_RESULT.
var results: Array[Array] = []
var citizens: float
var eye: float
## The matchday to play next; MATCHDAYS once the season is over.
var matchday: int = 0
var ending: Ending = Ending.NONE
## What observe() has counted for your current match: ticks, and pupils locked on each side summed over them.
var observed_ticks: int = 0
var pupil_ticks: Array[int] = [0, 0]

var _balance: BalanceData
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
## One seed per fixture, drawn up front so results don't depend on the order matches are played in.
var _match_seeds: PackedInt64Array = PackedInt64Array()


## Lays out the fixtures, match seeds and every club's squad for `p_clubs` from `p_seed`. Call choose() before playing.
func _init(p_seed: int, balance: BalanceData, p_clubs: Array[ClubData]) -> void:
	season_seed = p_seed
	_balance = balance
	clubs = p_clubs
	_rng.seed = p_seed
	_make_fixtures()
	for k in MATCHDAYS * fixtures[0].size():
		_match_seeds.append(_rng.randi())
	squads = SquadGen.generate(clubs, SquadGen.load_species(), balance, _rng)
	for day in fixtures:
		var none: Array = []
		none.resize(day.size())
		none.fill(NO_RESULT)
		results.append(none)
	citizens = balance.meter_start
	eye = balance.meter_start


## The eight clubs, from data/clubs, in CLUB_IDS order.
static func load_clubs() -> Array[ClubData]:
	var list: Array[ClubData] = []
	for id in CLUB_IDS:
		list.append(load("res://data/clubs/%s.tres" % id) as ClubData)
	return list


## The three manager races, from data/managers, in RACE_IDS order.
static func load_races() -> Array[ManagerData]:
	var list: Array[ManagerData] = []
	for id in RACE_IDS:
		list.append(load("res://data/managers/%s.tres" % id) as ManagerData)
	return list


## You take over club `club` as `manager`.
func choose(club: int, manager: ManagerData) -> void:
	player_club = club
	player_manager = manager


## Index into fixtures[matchday] of your fixture.
func player_fixture_index() -> int:
	var day: Array = fixtures[matchday]
	for i in day.size():
		if day[i].x == player_club or day[i].y == player_club:
			return i
	return -1


## Your fixture this matchday, Vector2i(home club, away club).
func player_fixture() -> Vector2i:
	return fixtures[matchday][player_fixture_index()]


## 0 if you're at home this matchday, 1 if away.
func player_team() -> int:
	return 0 if player_fixture().x == player_club else 1


## A fresh MatchSim for your fixture this matchday, and observation reset for it.
func create_player_match() -> MatchSim:
	observed_ticks = 0
	pupil_ticks = [0, 0]
	return create_match(matchday, player_fixture_index())


## A fresh MatchSim for fixtures[day][i], with both clubs' managers and squads.
func create_match(day: int, i: int) -> MatchSim:
	var f: Vector2i = fixtures[day][i]
	var managers: Array[ManagerData] = [_manager_of(f.x), _manager_of(f.y)]
	var sim := MatchSim.new(_match_seeds[day * fixtures[day].size() + i], _balance, managers)
	SquadGen.apply(sim, squads[f.x], squads[f.y])
	return sim


## The names of a match's players between clubs `home` and `away`, indexed by player id (home squad, then away).
func player_names(home: int, away: int) -> PackedStringArray:
	var names := PackedStringArray()
	for club in [home, away]:
		for p: SquadGen.Player in squads[club]:
			names.append(p.name)
	return names


## Call after every step of your match, from whichever loop plays it: counts its ticks and pupils for the Eye.
func observe(sim: MatchSim) -> void:
	observed_ticks += 1
	pupil_ticks[0] += sim.pupils_on(0)
	pupil_ticks[1] += sim.pupils_on(1)


## Plays `sim` to full time with ShoutAI for both sides and no substitutions; with `observed`, each tick feeds observe().
func play_headless(sim: MatchSim, observed: bool = false) -> void:
	while not sim.is_finished():
		ShoutAI.act(sim, 0)
		ShoutAI.act(sim, 1)
		sim.step()
		if observed:
			observe(sim)


## Your match `player_sim` is over: records it, plays the rest of the matchday headless, moves both meters, and moves on
## a matchday. Afterwards `ending` says whether the run is over: sacked or smitten, or at the end of the season,
## champion or mid-table.
func finish_matchday(player_sim: MatchSim) -> void:
	assert(ending == Ending.NONE and player_club >= 0, "finish_matchday() after the run ended, or before choose()")
	var day: Array = fixtures[matchday]
	var mine := player_fixture_index()
	for i in day.size():
		var sim := player_sim
		if i != mine:
			sim = create_match(matchday, i)
			play_headless(sim)
		results[matchday][i] = Vector2i(sim.score[0], sim.score[1])
	var team := player_team()
	citizens = clampf(citizens + citizens_delta(player_sim, team), 0.0, METER_MAX)
	eye = clampf(eye + eye_delta(team), 0.0, METER_MAX)
	matchday += 1
	ending = ending_for(citizens, eye, _balance)
	if ending == Ending.NONE and matchday == MATCHDAYS:
		ending = Ending.CHAMPION if table()[0]["club"] == player_club else Ending.MID_TABLE


## How your finished match `sim` (you were side `team`) moves the Citizens.
func citizens_delta(sim: MatchSim, team: int) -> float:
	var b := _balance
	var f: Vector2i = fixtures[matchday][player_fixture_index()]
	var their_tier := clubs[f.y if team == 0 else f.x].tier
	var my_tier := clubs[player_club].tier
	var ours := sim.score[team]
	var theirs := sim.score[1 - team]
	if ours > theirs:
		return b.citizens_win + (b.citizens_upset_win if their_tier > my_tier else 0.0)
	if ours == theirs:
		return b.citizens_draw
	return b.citizens_loss + (b.citizens_upset_loss if their_tier < my_tier else 0.0)


## How your match (you were side `team`) moves the Eye: your side's share of the pupils over the match, from the
## pupil-ticks observe() counted, against an even split, times eye_pupil_mult; plus eye_drift, so an even match still
## costs you. No pupil ever locked counts as even.
## (Average favour at full time drifts back to 50 by design, so it barely moved the Eye; the pupils are what you watch.)
func eye_delta(team: int) -> float:
	var total := pupil_ticks[0] + pupil_ticks[1]
	var share := 0.5 if total == 0 else float(pupil_ticks[team]) / total
	return (share - 0.5) * _balance.eye_pupil_mult + _balance.eye_drift


## The run's end for these meter values, if they end it: both at or below smite_threshold, or the Eye alone at or below
## sack_threshold, is SMITTEN (a god doesn't sack you); the Citizens at or below sack_threshold is SACKED; else NONE.
static func ending_for(p_citizens: float, p_eye: float, balance: BalanceData) -> Ending:
	if (p_citizens <= balance.smite_threshold and p_eye <= balance.smite_threshold) or p_eye <= balance.sack_threshold:
		return Ending.SMITTEN
	if p_citizens <= balance.sack_threshold:
		return Ending.SACKED
	return Ending.NONE


## The league table from the results so far, best first: points, then goal difference, then goals for, then name.
## Each row: club, played, won, drawn, lost, gf, ga, gd, points.
func table() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for c in clubs.size():
		rows.append({"club": c, "played": 0, "won": 0, "drawn": 0, "lost": 0, "gf": 0, "ga": 0, "gd": 0, "points": 0})
	for d in fixtures.size():
		for i in fixtures[d].size():
			var r: Vector2i = results[d][i]
			if r == NO_RESULT:
				continue
			var f: Vector2i = fixtures[d][i]
			_add_result(rows[f.x], r.x, r.y)
			_add_result(rows[f.y], r.y, r.x)
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["points"] != b["points"]:
			return a["points"] > b["points"]
		if a["gd"] != b["gd"]:
			return a["gd"] > b["gd"]
		if a["gf"] != b["gf"]:
			return a["gf"] > b["gf"]
		return clubs[a["club"]].display_name < clubs[b["club"]].display_name)
	return rows


## Club `club`'s place (1 = top) in `rows` from table().
static func position_in(rows: Array[Dictionary], club: int) -> int:
	for i in rows.size():
		if rows[i]["club"] == club:
			return i + 1
	return -1


func _add_result(row: Dictionary, scored: int, conceded: int) -> void:
	row["played"] += 1
	row["gf"] += scored
	row["ga"] += conceded
	row["gd"] = row["gf"] - row["ga"]
	if scored > conceded:
		row["won"] += 1
		row["points"] += 3
	elif scored == conceded:
		row["drawn"] += 1
		row["points"] += 1
	else:
		row["lost"] += 1


func _manager_of(club: int) -> ManagerData:
	return player_manager if club == player_club else clubs[club].manager


## Double round-robin by the circle method over a shuffled club order: rounds 1-7, then the same rounds with home and
## away swapped, so every club meets every other once at home and once away.
func _make_fixtures() -> void:
	var order: Array[int] = []
	for c in clubs.size():
		order.append(c)
	for i in range(order.size() - 1, 0, -1):  # Fisher-Yates on the season RNG
		var j := _rng.randi_range(0, i)
		var swap := order[i]
		order[i] = order[j]
		order[j] = swap
	var n := order.size()
	var first_leg: Array[Array] = []
	for r in n - 1:
		var day: Array = []
		for i in n / 2:
			var a := order[i]
			var b := order[n - 1 - i]
			day.append(Vector2i(a, b) if (r + i) % 2 == 0 else Vector2i(b, a))
		first_leg.append(day)
		order.insert(1, order.pop_back())  # the first club stays put, the rest rotate
	for day in first_leg:
		fixtures.append(day)
	for day in first_leg:
		var swapped: Array = []
		for f: Vector2i in day:
			swapped.append(Vector2i(f.y, f.x))
		fixtures.append(swapped)
