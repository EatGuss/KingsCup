class_name MatchSim
extends RefCounted
## Deterministic match simulation with no scene tree. Call step() once per tick until is_finished().
## Same seed + same BalanceData + same managers + same fire_shout() calls = same match.

const PITCH_SIZE: Vector2 = Vector2(105.0, 68.0)
const CENTRE: Vector2 = Vector2(52.5, 34.0)
const SQUAD_SIZE: int = 18
const STARTERS: int = 11
# shortcut: hardcoded 4-4-2 in the attack frame (own goal at x = 0); load from data/formations/ once formations exist.
const FORMATION_442: Array[Vector2] = [
	Vector2(4, 34),
	Vector2(18, 10), Vector2(18, 26), Vector2(18, 42), Vector2(18, 58),
	Vector2(35, 10), Vector2(35, 26), Vector2(35, 42), Vector2(35, 58),
	Vector2(50, 28), Vector2(50, 40),
]
# shortcut: the two FWD slots are the runners; formation data will mark runners per slot.
const FORWARD_SLOTS: Array[int] = [9, 10]
# shortcut: the four DEF slots are the back line; formation data will mark back-line slots.
const BACK_LINE_SLOTS: Array[int] = [1, 2, 3, 4]
# shortcut: the four MID slots are the midfield line; formation data will mark midfield slots.
const MIDFIELD_SLOTS: Array[int] = [5, 6, 7, 8]
# shortcut: a fixed bench of GK, D, D, M, M, F, F (the starter slot whose position each bench player plays); squads
# from data will set it.
const BENCH_ROLE_SLOTS: Array[int] = [0, 1, 2, 5, 6, 9, 10]
## Unit offsets (attack frame) checked around a spot when looking for space; scaled by space_probe.
const SPACE_PROBES: Array[Vector2] = [
	Vector2(0, 0), Vector2(0, 1), Vector2(0, -1), Vector2(1, 0), Vector2(1, 1), Vector2(1, -1),
]
# shortcut: bench parked in fixed spots just off the touchline; the view will own dugout placement.
const BENCH_Y: float = -5.0
const BENCH_X_START: float = 30.0
const BENCH_X_STEP: float = 3.0
## Attack-frame x where the final third starts.
const FINAL_THIRD_X: float = 70.0
const GOAL_HALF_WIDTH: float = 3.66
const SIX_YARD_DEPTH: float = 5.5
## Cosmetic: how far past the goal line a shot's flight ends, and how wide of the post a miss crosses it.
const SHOT_PAST_LINE: float = 1.0
const SHOT_MISS_WIDE: float = 1.0
## A manager carries this many shouts into a match.
const SHOUT_SLOTS: int = 3

## What changed a player's favour. Indexes favour_gained and favour_lost.
enum FavourSource {
	SHORT_PASS, QUICK_PASS, FINAL_THIRD, ASSIST, GOAL, GOAL_MOVE, LONG_BALL, LOST_BALL, FOUL, YELLOW, CLEAN_TACKLE,
	INTERCEPTION, DRIFT,
}
enum RestartKind { NONE, KICKOFF, THROW_IN, GOAL_KICK, CORNER, FREE_KICK }


## A shout in effect: fired by `team`, buffing `targets` (fixed when it fired) until tick `ends_tick`. Read-only.
class ActiveShout:
	var team: int
	var shout: ShoutData
	var targets: PackedInt32Array
	var ends_tick: int


var tick: int = 0
## True while play is stopped: through a goal's pause, and from a stoppage until its restart is taken. Nobody decides,
## tackles or contests the ball; the clock runs. Read-only.
var dead_ball: bool = false
## The restart play is waiting for while dead_ball (KICKOFF through a goal's pause), else NONE. Read-only.
var restart_kind: RestartKind = RestartKind.NONE
var score: Array[int] = [0, 0]
## Every player in the match, starters and bench. Index == id; built once and never reordered.
var players: Array[PlayerState] = []
var ball: BallState = BallState.new()
## The holder's options this tick, for the debug overlay. Read-only; {} when nobody holds the ball.
## Keys: holder, choice, pass_targets {id: score}, pass_aims {id: Vector2 aim, through-ball lead included},
## pass_to (the chosen pass's receiver, -1 unless choice is "pass"), plus shoot and dribble when they were options.
var last_decision: Dictionary = {}
## Favour actually applied this match (after clamping), indexed [team][FavourSource]: gains (positive) and losses
## (negative). Read-only.
var favour_gained: Array[PackedFloat64Array] = []
var favour_lost: Array[PackedFloat64Array] = []
## Favour that would have applied but didn't (lost ball while a Wretch), indexed like favour_lost. Read-only.
var favour_skipped: Array[PackedFloat64Array] = []
## The pitch's slope, from -pupil_count to +pupil_count; follows pupils on home - pupils on away with a lag of
## tilt_lag_seconds. Read-only; downhill_x() turns it into a direction.
var tilt: float = 0.0
## The midfielder who stands kickoff_support_distance behind the ball for the latest kickoff, until the next
## restart; -1 after any other restart (or if the team has no midfielder left). Read-only.
var kickoff_support_id: int = -1
## Shouts in effect, oldest first. Read-only.
var active_shouts: Array[ActiveShout] = []
## Hype actually earned this match (after the hype_max cap), indexed [team][half]. Read-only.
var hype_earned: Array[PackedFloat64Array] = [PackedFloat64Array([0.0, 0.0]), PackedFloat64Array([0.0, 0.0])]

var _balance: BalanceData
var _tackle_cooldown_ticks: int
var _quick_pass_ticks: int
var _favour_drift_ticks: int
var _wretch_drift_ticks: int
var _retarget_ticks: int
var _tilt_lag_ticks: int
var _goal_pause_ticks: int
var _restart_pause_ticks: int
var _set_piece_hold_ticks: int
var _max_stoppage_ticks: int
var _second_half: bool = false
var _finished: bool = false
var _half_start_tick: int = 0
## The current half's regulation end; it runs on past this while the ball is live (see _half_over()).
var _whistle_tick: int = SimTime.TICKS_PER_HALF
## Each team's manager, or null (no shouts, x1 hype).
var _managers: Array[ManagerData] = [null, null]
## Hype by team. A float so hype_gain_mult isn't lost to rounding on +1 events; hype() floors it.
var _hype: PackedFloat64Array = PackedFloat64Array([0.0, 0.0])
# Per shout slot, indexed team * SHOUT_SLOTS + slot: first tick it may fire again, and 1 once a once-per-half shout
# has fired this half.
var _shout_ready_tick: PackedInt32Array = PackedInt32Array([0, 0, 0, 0, 0, 0])
var _shout_spent: PackedByteArray = PackedByteArray([0, 0, 0, 0, 0, 0])
## Substitutions waiting for the next dead ball, per team: {"out": id, "in": id}, in queue order.
var _sub_queue: Array[Array] = [[], []]
var _subs_made: Array[int] = [0, 0]
## In-play windows used; the halftime window doesn't count.
var _windows_used: Array[int] = [0, 0]
## From HALFTIME until the second-half kickoff is taken: substitutions then use no window.
var _halftime_window: bool = false
## Pupils locked on each team; the rest are wandering.
var _pupils: Array[int] = [0, 0]
var _tilt_target: int = 0
## Tilt change per tick, set so the gap to a new target closes in tilt_lag_seconds.
var _tilt_rate: float = 0.0
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _events: Array[MatchEvent] = []
var _on_pitch_ids: Array[PackedInt32Array] = [PackedInt32Array(), PackedInt32Array()]
var _first_kickoff_team: int = 0
# The pending restart while dead_ball: who takes it, where, and when.
var _restart_team: int = -1
var _restart_spot: Vector2 = CENTRE
var _restart_taker: int = -1
## Tick the ball goes to _restart_spot (after a goal's pause); -1 once it's there.
var _place_tick: int = -1
## Tick play goes live; -1 until the taker reaches the ball.
var _live_tick: int = -1
## The taker of the restart just taken, and its kind, while he still has the ball; set-piece limits apply to him.
var _taker_id: int = -1
var _taker_kind: RestartKind = RestartKind.NONE
# The shot in flight, if any; its outcome was rolled at release.
var _shooter_id: int = -1
var _shot_goal: bool = false
var _shot_on_target: bool = false
var _possession_team: int = -1
## Runners of the possession team are running; set at run_trigger_x, cleared on loss of possession.
var _runs_on: bool = false
## Where the ball was last held; runs are measured from here so they don't chase a pass in flight.
var _run_anchor: Vector2 = CENTRE
var _held_since_tick: int = 0
var _dribbler_id: int = -1
var _chain: Array[int] = [0, 0]
var _last_complete_passer: int = -1
var _last_complete_receiver: int = -1
# The pass currently in flight, if any.
var _passer_id: int = -1
var _pass_receiver_id: int = -1
var _pass_origin: Vector2 = Vector2.ZERO
var _pass_ticks_held: int = 0
var _release_tick: int = -1


## Builds both 18-player squads (11 starters in a 4-4-2, 7 on the bench) and lines up the opening kickoff.
## `managers` gives each team (home, away) its shouts and hype_gain_mult; leave it empty for no shouts and x1 hype.
## The KICKOFF event comes back from the first step().
func _init(match_seed: int, balance: BalanceData, managers: Array[ManagerData] = []) -> void:
	_balance = balance
	for t in mini(managers.size(), 2):
		_managers[t] = managers[t]
	_tackle_cooldown_ticks = SimTime.seconds_to_ticks(balance.tackle_cooldown_seconds)
	_quick_pass_ticks = SimTime.seconds_to_ticks(balance.quick_pass_seconds)
	_favour_drift_ticks = SimTime.seconds_to_ticks(balance.favour_drift_seconds)
	_wretch_drift_ticks = SimTime.seconds_to_ticks(balance.wretch_drift_seconds)
	_retarget_ticks = maxi(1, SimTime.seconds_to_ticks(balance.pupil_retarget_seconds))
	_tilt_lag_ticks = maxi(1, SimTime.seconds_to_ticks(balance.tilt_lag_seconds))
	_goal_pause_ticks = SimTime.seconds_to_ticks(balance.goal_pause_seconds)
	_restart_pause_ticks = SimTime.seconds_to_ticks(balance.restart_pause_seconds)
	_set_piece_hold_ticks = SimTime.seconds_to_ticks(balance.set_piece_hold_seconds)
	_max_stoppage_ticks = SimTime.seconds_to_ticks(balance.max_stoppage_seconds)
	var zeros := PackedFloat64Array()
	zeros.resize(FavourSource.size())
	favour_gained = [zeros.duplicate(), zeros.duplicate()]
	favour_lost = [zeros.duplicate(), zeros.duplicate()]
	favour_skipped = [zeros.duplicate(), zeros.duplicate()]
	_rng.seed = match_seed
	for team in 2:
		for i in SQUAD_SIZE:
			var p := PlayerState.new(players.size(), team, balance)
			# A starter's own slot; a bench player's natural position, until he comes on in someone else's.
			var s := i if i < STARTERS else BENCH_ROLE_SLOTS[i - STARTERS]
			p.is_keeper = s == 0
			p.is_runner = s in FORWARD_SLOTS
			p.is_back_line = s in BACK_LINE_SLOTS
			p.is_midfield = s in MIDFIELD_SLOTS
			p.home_position = FORMATION_442[s]
			if i < STARTERS:
				p.on_pitch = true
				p.slot = i
			else:
				p.position = _bench_spot(team, i - STARTERS)
				p.target = p.position
			players.append(p)
	_rebuild_on_pitch()
	_kickoff(_first_kickoff_team)


## Advances exactly one tick and returns the events from it.
## While dead_ball nobody decides, tackles or contests the ball; players walk to their restart spots and the clock runs.
## A restart going live hands the taker the ball at the start of the tick, and he plays it that tick.
## Each half lasts TICKS_PER_HALF ticks, then runs on while the ball is live (see _half_over()).
func step() -> Array[MatchEvent]:
	assert(not is_finished(), "step() called after full time")
	last_decision = {}
	if not _second_half and _half_over(tick):
		_emit(MatchEvent.Kind.HALFTIME)
		_second_half = true  # before the kickoff, which places everyone for the new ends
		_half_start_tick = tick
		_whistle_tick = tick + SimTime.TICKS_PER_HALF
		_hype.fill(0.0)  # hype doesn't carry across halftime; running shouts and cooldowns do
		_shout_spent.fill(0)
		_halftime_window = true
		_kickoff(1 - _first_kickoff_team)
	_expire_shouts()
	if tick > 0:
		_drift_favour()
	if (tick - _half_start_tick) % _retarget_ticks == 0:  # each half's kickoff, then every retarget interval
		_retarget_pupils()
	tilt = move_toward(tilt, _tilt_target, _tilt_rate)
	if dead_ball:
		_update_restart()
	if not dead_ball:
		_decide()
	_move_players()
	if not dead_ball:
		_resolve_tackle()
	if not dead_ball:  # a foul stops play
		_update_ball()
	if dead_ball and _place_tick < 0 and _live_tick < 0 and players[_restart_taker].position == _restart_spot:
		_live_tick = tick + _restart_pause_ticks  # the taker is on the ball: play restarts restart_pause_seconds on
	if dead_ball and not _half_over(tick + 1):  # the stoppage that ends the first half leaves them for halftime
		_apply_substitutions()
	if _second_half and _half_over(tick + 1):
		_emit(MatchEvent.Kind.FULL_TIME)
		_finished = true
	tick += 1
	var out := _events
	_events = []
	return out


## True once the FULL_TIME event has been returned.
func is_finished() -> bool:
	return _finished


## The team in possession: whoever last gained the ball, kept while it's loose (a pass in flight, a rebound); at a
## stoppage, the restarting team. Read-only.
func possession_team() -> int:
	return _possession_team


## Completed passes in a row by `team` in its current possession; reset when the other team gains the ball and at
## every restart. Read-only.
func pass_chain(team: int) -> int:
	return _chain[team]


## Pupils locked on `team` right now. Read-only.
func pupils_on(team: int) -> int:
	return _pupils[team]


## `team`'s hype, 0 to hype_max. Read-only.
func hype(team: int) -> int:
	return floori(_hype[team])


## `team`'s loadout: its manager's shouts by slot, or none without a manager. Read-only.
func shouts(team: int) -> Array[ShoutData]:
	var none: Array[ShoutData] = []
	return _managers[team].shouts if _managers[team] else none


## True if `team`'s shout in `slot` exists, is off cooldown and, for a once-per-half shout, hasn't fired this half.
## Hype isn't considered (see can_fire_shout()).
func shout_ready(team: int, slot: int) -> bool:
	var list := shouts(team)
	if is_finished() or slot < 0 or slot >= mini(list.size(), SHOUT_SLOTS) or list[slot] == null:
		return false
	var i := team * SHOUT_SLOTS + slot
	return tick >= _shout_ready_tick[i] and not (list[slot].once_per_half and _shout_spent[i] == 1)


## True if fire_shout(team, slot) would fire: shout_ready() and `team` has the hype to pay for it.
func can_fire_shout(team: int, slot: int) -> bool:
	return shout_ready(team, slot) and hype(team) >= shouts(team)[slot].hype_cost


## Queues `in_id` (on `team`'s bench) to replace `out_id` (on its pitch). Everything queued goes on together at the
## end of the next dead-ball tick and uses one of sub_windows in-play windows, or none from HALFTIME until the
## second-half kickoff is taken. Returns false and changes nothing if either player isn't eligible (a sent-off or
## substituted player never comes back on), either is already queued, subs_per_match would be exceeded, or no window
## can come any more. The one way in for the view and AI, like fire_shout(); the SUBSTITUTION event comes when it applies.
func queue_substitution(team: int, out_id: int, in_id: int) -> bool:
	if is_finished() or out_id < 0 or out_id >= players.size() or in_id < 0 or in_id >= players.size():
		return false
	var p_out := players[out_id]
	var p_in := players[in_id]
	if p_out.team != team or not p_out.on_pitch:
		return false
	if p_in.team != team or p_in.on_pitch or p_in.is_sent_off or p_in.is_subbed_off:
		return false
	for q: Dictionary in _sub_queue[team]:
		if q["out"] == out_id or q["in"] == in_id:
			return false
	if _subs_made[team] + _sub_queue[team].size() >= _balance.subs_per_match:
		return false
	if _second_half and not _halftime_window and _windows_used[team] >= _balance.sub_windows:
		return false  # before halftime a queue with no window left waits for the free one
	_sub_queue[team].append({"out": out_id, "in": in_id})
	return true


## `team`'s queued substitutions, in queue order: [{"out": id, "in": id}, ...]. A copy; read-only.
func queued_substitutions(team: int) -> Array:
	return _sub_queue[team].duplicate(true)


## Takes `out_id`'s queued substitution off `team`'s queue. Returns false if he wasn't queued.
func cancel_substitution(team: int, out_id: int) -> bool:
	for i in _sub_queue[team].size():
		if _sub_queue[team][i]["out"] == out_id:
			_sub_queue[team].remove_at(i)
			return true
	return false


## Substitutions `team` has made this match. Read-only.
func subs_made(team: int) -> int:
	return _subs_made[team]


## In-play substitution windows `team` has used (the halftime window doesn't count). Read-only.
func windows_used(team: int) -> int:
	return _windows_used[team]


## True from HALFTIME until the second-half kickoff is taken: substitutions then use no window. Read-only.
func in_halftime_window() -> bool:
	return _halftime_window


## True from HALFTIME on. Read-only.
func is_second_half() -> bool:
	return _second_half


## Fires `team`'s shout in `slot`: pays its hype, starts its cooldown, and adds its deltas to its targets (picked now)
## from the coming tick for its duration. Returns false and changes nothing unless can_fire_shout(). Call it between
## steps, ball live or dead; the SHOUT_FIRED event comes back from the next step(). The one way in for the view and AI.
func fire_shout(team: int, slot: int) -> bool:
	if not can_fire_shout(team, slot):
		return false
	var s := shouts(team)[slot]
	var i := team * SHOUT_SLOTS + slot
	_hype[team] -= s.hype_cost
	_shout_ready_tick[i] = tick + SimTime.seconds_to_ticks(s.cooldown_seconds)
	if s.once_per_half:
		_shout_spent[i] = 1
	var active := ActiveShout.new()
	active.team = team
	active.shout = s
	active.targets = _shout_targets(team, s.target)
	active.ends_tick = tick + SimTime.seconds_to_ticks(s.duration_seconds)
	active_shouts.append(active)
	_refresh_shout_bonus()
	_emit(MatchEvent.Kind.SHOUT_FIRED, -1, {"team": team, "shout": s.id, "targets": active.targets})
	return true


## The slope along world x, -1..1: positive runs downhill toward x = 105, and 1 is full tilt. The pitch slopes down
## toward the goal of the team with fewer pupils. Read-only.
func downhill_x() -> float:
	# tilt > 0: home has more pupils, so it runs down to the goal away defends, which is the one home attacks.
	return attack_dir(0) * tilt / maxi(1, _balance.pupil_count)


## +1 if `team` attacks towards x = 105 this half, -1 if towards x = 0.
func attack_dir(team: int) -> float:
	var first_half := 1.0 if team == 0 else -1.0
	return -first_half if _second_half else first_half


## Whether the current half is over before tick `at`: its regulation time is up, no shot is in flight, and the ball is
## dead or stoppage has run max_stoppage_seconds.
func _half_over(at: int) -> bool:
	return at >= _whistle_tick and _shooter_id < 0 and (dead_ball or at >= _whistle_tick + _max_stoppage_ticks)


func _decide() -> void:
	_dribbler_id = -1
	if ball.holder_id < 0 or tick < players[ball.holder_id].controlling_until_tick:
		return  # nobody on the ball, or the holder is still taking his first touch
	var b := _balance
	var h := players[ball.holder_id]
	var goal_dist := h.position.distance_to(_goal_for(h.team))
	# Set pieces: a throw-in, corner or kickoff can only be passed, a free kick passed or shot.
	var set_piece := _set_piece_kind(h)
	var pass_only := set_piece in [RestartKind.THROW_IN, RestartKind.CORNER, RestartKind.KICKOFF]

	var shoot := -INF
	var quality := (1.0 - goal_dist / b.shoot_range) * _attr_ratio(h, PlayerState.Attr.FINISHING)
	if quality >= b.shot_min_quality and not pass_only:
		shoot = b.w_shoot * quality + _noise()
	var dribble := -INF
	if not h.is_keeper and not pass_only and set_piece != RestartKind.FREE_KICK:
		var space := _nearest_opponent_dist(h.team, h.position)
		dribble = b.w_dribble_space * clampf(space / b.dribble_space_norm, 0.0, 1.0) + _noise()

	var pass_targets := {}
	var pass_aims := {}
	var best_pass := -INF
	var pass_to := -1
	var pass_aim := Vector2.ZERO
	var pass_through := false
	var pass_range := b.pass_max_range * _attr_ratio(h, PlayerState.Attr.VISION)
	if set_piece == RestartKind.THROW_IN:
		pass_range = b.throw_range
	var h_x := _to_frame(h.team, h.position).x
	# Keeping the ball is only worth something when an opponent is close.
	var pressure := _pressure(h)
	for id: int in _on_pitch_ids[h.team]:
		var t := players[id]
		if id == h.id:
			continue
		# Runners get a through ball: aimed ahead of them, along their run.
		var lead := 0.0
		if t.role == PlayerState.Role.MAKING_RUN:
			lead = minf(b.through_ball_lead, t.position.distance_to(t.target))
		var aim := t.position + t.position.direction_to(t.target) * lead
		if h.position.distance_to(aim) > pass_range:
			continue
		var fwd := _to_frame(t.team, aim).x - h_x
		var progress := fwd / b.pass_max_range if fwd >= b.pass_min_progress else 0.0
		var open_receiver := clampf(_nearest_opponent_dist(h.team, aim) / b.openness_norm, 0.0, 1.0)
		var open_lane := clampf(_lane_clearance(h.team, _release_point(h, aim), aim) / b.lane_norm, 0.0, 1.0)
		var open := open_receiver * open_lane * _attr_ratio(h, PlayerState.Attr.PASSING)
		# Roughly P(complete) * (value of keeping the ball under pressure + ground gained).
		var s := open * (b.w_pass_retain * pressure + b.w_pass_progress * progress) + _noise()
		pass_targets[id] = s
		pass_aims[id] = aim
		if s > best_pass:
			best_pass = s
			pass_to = id
			pass_aim = aim
			pass_through = lead > 0.0

	var choice := "hold"
	var best := -INF
	if pass_to >= 0:
		choice = "pass"
		best = best_pass
	if shoot > best:
		choice = "shoot"
		best = shoot
	if dribble > best:
		choice = "dribble"
	last_decision = {
		"holder": h.id,
		"choice": choice,
		"pass_targets": pass_targets,
		"pass_aims": pass_aims,
		"pass_to": pass_to if choice == "pass" else -1,
	}
	if shoot > -INF:
		last_decision["shoot"] = shoot
	if dribble > -INF:
		last_decision["dribble"] = dribble

	match choice:
		"pass":
			_pass(h, players[pass_to], pass_aim, pass_through)
		"shoot":
			_shoot(h, goal_dist)
		"dribble":
			_dribbler_id = h.id


## Releases the ball from `h` toward `aim` (the receiver's feet, or ahead of a runner for a through ball), rotated
## about the passer by a pass error that grows with distance and pressure and shrinks with passing.
## Offside is judged here at release, so `aim` may lie beyond the line.
func _pass(h: PlayerState, t: PlayerState, aim: Vector2, through: bool) -> void:
	var b := _balance
	var dist := h.position.distance_to(aim)
	var err := _rng.randf_range(-1.0, 1.0) * b.pass_error_max \
			* (1.0 - h.attr(PlayerState.Attr.PASSING) / 100.0) \
			* clampf(dist / b.pass_max_range, b.pass_error_min_factor, 1.0)
	if _nearest_opponent_dist(h.team, h.position) <= b.tackle_range:
		err *= b.pressure_error_mult
	var actual := h.position + (aim - h.position).rotated(err)
	_emit(MatchEvent.Kind.PASS, h.id, {"to": t.id, "distance": dist, "through": through, "error": err})
	if dist >= b.long_ball_min:
		_add_favour(h, b.favour_long_ball, FavourSource.LONG_BALL)
	_passer_id = h.id
	_pass_receiver_id = t.id
	_pass_origin = h.position
	_pass_ticks_held = tick - _held_since_tick
	_release_tick = tick
	ball.holder_id = -1
	ball.last_touch_team = h.team
	ball.position = _release_point(h, actual)
	ball.velocity = h.position.direction_to(actual) * b.pass_speed
	ball.aim = actual
	ball.intended_aim = aim
	ball.in_flight = true


## Where a pass from `h` toward `aim` leaves the passer's control. Lanes and first-tick contests start here, so a
## presser beside or behind the passer doesn't block every pass.
func _release_point(h: PlayerState, aim: Vector2) -> Vector2:
	return h.position + h.position.direction_to(aim) * _balance.control_radius


## Rolls the outcome now and sends the ball on its way at shot_speed: into the net, to the keeper, or wide of the
## post. _end_shot() settles it on arrival.
func _shoot(h: PlayerState, dist: float) -> void:
	var b := _balance
	var on_target := _rng.randf() < b.shot_on_target_base * _attr_ratio(h, PlayerState.Attr.FINISHING)
	var goal := on_target and _rng.randf() < b.shot_beat_keeper_base * (1.0 - dist / b.shoot_range)
	_emit(MatchEvent.Kind.SHOT, h.id, {"goal": goal, "on_target": on_target, "distance": dist})
	if on_target:
		_add_hype(h.team, b.hype_shot_on_target)
	_shooter_id = h.id
	_shot_goal = goal
	_shot_on_target = on_target
	var aim := _keeper_of(1 - h.team).position
	if goal or not on_target:
		# Where it crosses the goal line (between the posts, or just wide on the shooter's side), then a metre on.
		var f := _to_frame(h.team, h.position)
		var y := clampf(f.y, CENTRE.y - GOAL_HALF_WIDTH, CENTRE.y + GOAL_HALF_WIDTH)
		if not on_target:
			y = CENTRE.y + (GOAL_HALF_WIDTH + SHOT_MISS_WIDE) * (1.0 if f.y >= CENTRE.y else -1.0)
		var cross := _to_frame(h.team, Vector2(PITCH_SIZE.x, y))
		aim = cross + h.position.direction_to(cross) * SHOT_PAST_LINE
	ball.holder_id = -1
	ball.last_touch_team = h.team
	ball.position = h.position
	ball.velocity = h.position.direction_to(aim) * b.shot_speed
	ball.aim = aim
	ball.intended_aim = aim
	ball.in_flight = true


## The shot in flight has arrived, or crossed a line: a goal, the keeper's ball, or (off target) a goal kick.
## `from` is where the ball was at the start of the tick.
func _end_shot(from: Vector2) -> void:
	var h := players[_shooter_id]
	_shooter_id = -1
	ball.in_flight = false
	if _shot_goal:
		var b := _balance
		var assist := _last_complete_passer if _last_complete_receiver == h.id else -1
		var chain := _chain[h.team]
		_emit(MatchEvent.Kind.GOAL, h.id, {"chain": chain, "assist_id": assist})
		score[h.team] += 1
		_add_favour(h, b.favour_goal, FavourSource.GOAL)
		if chain >= b.goal_move_passes:
			_add_favour(h, b.favour_goal_move, FavourSource.GOAL_MOVE)
		if assist >= 0:
			_add_favour(players[assist], b.favour_assist, FavourSource.ASSIST)
		var team := 1 - h.team
		_add_hype(h.team, b.hype_goal)
		_hype[team] = floorf(_hype[team] / 2.0)  # conceding halves it, rounded down
		_begin_restart(RestartKind.KICKOFF, team, CENTRE, _most_advanced(team), tick + _goal_pause_ticks)
	elif _shot_on_target:
		_give_ball(_keeper_of(1 - h.team))
		_add_hype(1 - h.team, _balance.hype_save)
	else:
		_ball_out(from)


func _move_players() -> void:
	var holder: PlayerState = players[ball.holder_id] if ball.holder_id >= 0 else null
	var press_id := -1
	var chase_ids: Array[int] = [-1, -1]
	if holder:
		press_id = _nearest(1 - holder.team, holder.position, false)
	elif not dead_ball:
		for t in 2:
			var receiver_chases := t == ball.last_touch_team and _pass_receiver_id >= 0
			chase_ids[t] = _pass_receiver_id if receiver_chases else _nearest(t, ball.position, false)
	if _possession_team >= 0 and _to_frame(_possession_team, ball.position).x >= _balance.run_trigger_x:
		_runs_on = true
	if ball.holder_id >= 0:
		_run_anchor = ball.position  # frozen while a pass is in flight
	var keep_off := _balance.throw_in_distance if restart_kind == RestartKind.THROW_IN else _balance.restart_distance
	for t in 2:
		for id: int in _on_pitch_ids[t]:
			var p := players[id]
			p.role = PlayerState.Role.SUPPORT
			if dead_ball and id == _restart_taker:
				p.target = _restart_spot
			elif dead_ball and restart_kind == RestartKind.KICKOFF:
				p.target = _kickoff_spot(p)  # walking back after a goal
			elif id == _dribbler_id:
				p.target = _goal_for(t)
			elif id == press_id:
				p.target = holder.position
				p.role = PlayerState.Role.PRESS
			elif id == ball.holder_id and (tick < p.controlling_until_tick or _set_piece_kind(p) != RestartKind.NONE):
				p.target = p.position  # first touch, or a restart taker yet to play it: holds the ball in place
			elif id == chase_ids[t]:
				# The intended receiver runs to where he expects the pass (its intended aim), so a misplaced pass
				# becomes a contest; once it has arrived or is loose, everyone goes for the ball. Clamped because a
				# misplaced pass near a touchline can be released just outside the pitch.
				var chase := ball.intended_aim if ball.in_flight and id == _pass_receiver_id else ball.position
				p.target = chase.clamp(Vector2.ZERO, PITCH_SIZE)
				if t != ball.last_touch_team:
					p.role = PlayerState.Role.PRESS
			else:
				var spot := _shape_spot(p)
				var max_x := PITCH_SIZE.x
				# The back line holds its height while the ball is further out. Once the ball reaches the line,
				# the plain shape spot takes over, and that is always goal-side of the ball.
				if p.is_back_line and t != _possession_team:
					var line := _balance.defensive_line_min
					if _to_frame(t, ball.position).x > line:
						spot.x = maxf(spot.x, line)
				if _runs_on and p.is_runner and t == _possession_team:
					# Run ahead of where the ball was last held, in its own lane, held at the offside line (or that
					# point, if it's already past the line).
					p.role = PlayerState.Role.MAKING_RUN
					var anchor_x := _to_frame(t, _run_anchor).x
					max_x = maxf(offside_x(t), anchor_x)
					spot.x = minf(anchor_x + _balance.run_depth, max_x)
				if t == _possession_team and not p.is_keeper and id != ball.holder_id:
					spot = _find_space(t, spot, max_x)
				p.target = _to_frame(t, spot)
			if dead_ball and t != _restart_team and not p.is_keeper:
				p.target = _keep_off(p.target, keep_off)
			var before := p.position
			p.position = p.position.move_toward(p.target, _move_speed(p))
			p.velocity = p.position - before


## `target` pushed straight away from the restart spot to `min_dist` off it, then clamped to the pitch, so a target
## pinned against a line can end up a little closer (and one exactly on the spot stays there).
func _keep_off(target: Vector2, min_dist: float) -> Vector2:
	var away := target - _restart_spot
	if away.length() >= min_dist:
		return target
	return (_restart_spot + away.normalized() * min_dist).clamp(Vector2.ZERO, PITCH_SIZE)


## `p`'s kickoff spot in world coordinates: his formation slot, kept in his own half; the kickoff's support player
## stands kickoff_support_distance behind the ball instead.
func _kickoff_spot(p: PlayerState) -> Vector2:
	if p.id == kickoff_support_id:
		return _to_frame(p.team, Vector2(CENTRE.x - _balance.kickoff_support_distance, CENTRE.y))
	var slot := p.home_position
	slot.x = minf(slot.x, CENTRE.x)
	return _to_frame(p.team, slot)


## `team`'s on-pitch midfielder whose slot is nearest the middle of the pitch (ties to the lower id), or -1.
func _kickoff_supporter(team: int) -> int:
	var best_id := -1
	var best_d := INF
	for id: int in _on_pitch_ids[team]:
		var p := players[id]
		var d := absf(p.home_position.y - CENTRE.y)
		if p.is_midfield and d < best_d:
			best_d = d
			best_id = id
	return best_id


## Formation slot shifted towards the ball, pushed up when the team has possession, in p's attack frame.
func _shape_spot(p: PlayerState) -> Vector2:
	var b := _balance
	var k := b.keeper_shift_factor if p.is_keeper else 1.0
	var ball_frame := _to_frame(p.team, ball.position)
	var slot := p.home_position
	slot.x += (ball_frame.x - CENTRE.x) * b.shift_x * k
	slot.y += (ball_frame.y - CENTRE.y) * b.shift_y * k
	if p.team == _possession_team and not p.is_keeper:
		slot.x += b.possession_push
	return slot.clamp(Vector2.ZERO, PITCH_SIZE)


## The probe point around `spot` (attack frame) farthest from any opponent, x capped at `max_x` and clamped to
## the pitch. Ties keep the earlier probe, so the spot itself wins ties.
func _find_space(team: int, spot: Vector2, max_x: float) -> Vector2:
	var best := spot
	var best_d := -1.0
	for offset: Vector2 in SPACE_PROBES:
		var c := spot + offset * _balance.space_probe
		c.x = minf(c.x, max_x)
		c = c.clamp(Vector2.ZERO, PITCH_SIZE)
		var d := _nearest_opponent_dist(team, _to_frame(team, c))
		if d > best_d:
			best_d = d
			best = c
	return best


## Attack-frame x (own goal at x = 0) of the offside line `team` attacks against: the opponents' second-last
## on-pitch player, keeper included. Read-only; uses current positions.
func offside_x(team: int) -> float:
	var last := -INF
	var second := -INF
	for id: int in _on_pitch_ids[1 - team]:
		var x := _to_frame(team, players[id].position).x
		if x > last:
			second = last
			last = x
		elif x > second:
			second = x
	return second


## Metres per tick for `p` this tick. The single place tilt will act on players.
func _move_speed(p: PlayerState) -> float:
	var b := _balance
	var speed := lerpf(b.player_speed_min, b.player_speed_max, p.attr(PlayerState.Attr.PACE) / 100.0)
	if p.id == ball.holder_id:
		speed *= lerpf(b.carry_speed_factor, b.dribble_speed_factor, _pressure(p))
	# Faster running downhill, slower uphill: the share of his movement along the slope, times its steepness.
	speed *= 1.0 + b.tilt_speed_mult * p.position.direction_to(p.target).x * downhill_x()
	return speed


func _resolve_tackle() -> void:
	# Runs after _decide(), so a holder who released the ball this tick is already gone. Keepers have it in hands.
	if ball.holder_id < 0 or players[ball.holder_id].is_keeper:
		return
	var h := players[ball.holder_id]
	# Nearest opponent in range who isn't still beaten. One holder, so at most one tackle per tick.
	var tk: PlayerState = null
	var best_d := _balance.tackle_range
	for id: int in _on_pitch_ids[1 - h.team]:
		var p := players[id]
		var d := p.position.distance_to(h.position)
		if tick >= p.tackle_ready_tick and d <= best_d:
			best_d = d
			tk = p
	if tk == null:
		return
	var resist := (h.attr(PlayerState.Attr.STRENGTH) + h.attr(PlayerState.Attr.PACE)) / 2.0
	var won := _rng.randf() < _balance.tackle_base_chance * tk.attr(PlayerState.Attr.TACKLING) / resist
	_emit(MatchEvent.Kind.TACKLE, tk.id, {"won": won})
	if won:
		_add_favour(h, _balance.favour_lost_ball, FavourSource.LOST_BALL)
		_add_favour(tk, _balance.favour_clean_tackle, FavourSource.CLEAN_TACKLE)
		_add_hype(tk.team, _balance.hype_won_ball)
		_give_ball(tk)
	else:
		tk.tackle_ready_tick = tick + _tackle_cooldown_ticks + 1
		if _rng.randf() < _balance.foul_chance / _attr_ratio(tk, PlayerState.Attr.DISCIPLINE):  # foul_chance at 50
			_foul(tk, h)
			_begin_restart(RestartKind.FREE_KICK, h.team, h.position, _nearest(h.team, h.position, false))


## `tk` fouled `h` with a failed tackle: a favour penalty, maybe a yellow, and a second yellow sends him off.
func _foul(tk: PlayerState, h: PlayerState) -> void:
	var b := _balance
	_emit(MatchEvent.Kind.FOUL, tk.id, {"victim": h.id})
	_add_favour(tk, b.favour_foul, FavourSource.FOUL)
	if _rng.randf() >= b.yellow_chance:
		return
	tk.yellow_cards += 1
	_emit(MatchEvent.Kind.CARD, tk.id, {"color": "yellow"})
	_add_favour(tk, b.favour_yellow, FavourSource.YELLOW)
	if tk.yellow_cards >= 2:
		_send_off(tk)


## Red card: `p` leaves the pitch for the rest of the match, parked by his bench, and his team plays on a player
## short. He fouled, so his team isn't in possession and he's not the holder, passer or receiver.
func _send_off(p: PlayerState) -> void:
	_lose_grace(p)  # before the red, so no event names him after it
	_emit(MatchEvent.Kind.CARD, p.id, {"color": "red"})
	p.on_pitch = false
	p.is_sent_off = true  # keeps his slot: his card stays, greyed, and nobody can replace him
	p.role = PlayerState.Role.SUPPORT
	# shortcut: a sent-off keeper isn't replaced (a substitute takes the slot he replaces, never the keeper's), and
	# _keeper_of() falls back to the first on-pitch player; let the manager put someone in goal when that's designed.
	p.position = _bench_spot(p.team, SQUAD_SIZE - STARTERS)  # just past the last bench player
	p.velocity = Vector2.ZERO
	p.target = p.position
	_rebuild_on_pitch()


## Moves the ball one tick: glued to the holder, flying uncontested as a shot, or rolling loose and contested.
## The single place tilt will act on the ball.
func _update_ball() -> void:
	if ball.holder_id >= 0:
		var h := players[ball.holder_id]
		ball.position = h.position
		ball.velocity = h.velocity
		return
	var from := ball.position
	var shot := _shooter_id >= 0
	if ball.in_flight:
		# A pass flies straight at pass_speed, then dies at its aim and rolls on as a loose ball.
		if from.distance_to(ball.aim) <= (_balance.shot_speed if shot else _balance.pass_speed):
			ball.position = ball.aim
			ball.velocity *= _balance.pass_arrive_factor
			ball.in_flight = false
		else:
			ball.position += ball.velocity
	else:
		ball.velocity.x += _balance.tilt_ball_accel * downhill_x()  # a loose ball rolls downhill
		ball.position += ball.velocity
		ball.velocity *= _balance.ball_friction

	if shot:
		# Nobody contests a shot. It ends at its aim, over a touchline, or over the goal line wide of the posts.
		var p := ball.position
		var past_goal_line := p.x < 0.0 or p.x > PITCH_SIZE.x
		if ball.in_flight and past_goal_line and absf(p.y - CENTRE.y) <= GOAL_HALF_WIDTH:
			ball.position = ball.aim  # in between the posts: the last metre at once, so a live ball is never in the net
			ball.in_flight = false
		if not ball.in_flight or p.y < 0.0 or p.y > PITCH_SIZE.y or past_goal_line:
			_end_shot(from)
		return

	var winner: PlayerState = null
	var best := -INF
	var release := tick == _release_tick
	for t in 2:
		for id: int in _on_pitch_ids[t]:
			if id == _passer_id and release:
				continue
			var p := players[id]
			# On the release tick, an opponent beside or behind the release point can't reach the ball (1b rule).
			if release and t != ball.last_touch_team and not _ahead_of_release(p.position, from, ball.position):
				continue
			var closest := Geometry2D.get_closest_point_to_segment(p.position, from, ball.position)
			if p.position.distance_to(closest) > _balance.control_radius:
				continue
			var roll := (p.attr(PlayerState.Attr.PACE) + p.attr(PlayerState.Attr.STRENGTH)) / 200.0 \
					* _rng.randf_range(_balance.contest_roll_min, _balance.contest_roll_max)
			if id == _pass_receiver_id:
				roll += _balance.receiver_bonus
			if roll > best:
				best = roll
				winner = p
	if winner:
		_win_loose_ball(winner)
	elif not Rect2(Vector2.ZERO, PITCH_SIZE).has_point(ball.position):
		_ball_out(from)


## The ball left the pitch on its way from `from` to where it is now: a throw-in, goal kick or corner, by the line it
## crossed first and who touched it last. `from` may itself be just off the pitch (a pass released on the line).
func _ball_out(from: Vector2) -> void:
	var to := ball.position
	var t := INF
	var axis := 0  # 0: a goal line, 1: a touchline
	for a in 2:
		var edge := clampf(to[a], 0.0, PITCH_SIZE[a])
		if edge != to[a] and (edge - from[a]) / (to[a] - from[a]) < t:
			t = (edge - from[a]) / (to[a] - from[a])
			axis = a
	var exit := from.lerp(to, clampf(t, 0.0, 1.0)).clamp(Vector2.ZERO, PITCH_SIZE)
	exit[axis] = clampf(to[axis], 0.0, PITCH_SIZE[axis])  # exactly on the line it crossed
	if axis == 1:
		var team := 1 - ball.last_touch_team
		_begin_restart(RestartKind.THROW_IN, team, exit, _nearest(team, exit, false))
		return
	var defender := 0 if _to_frame(0, exit).x < CENTRE.x else 1
	if ball.last_touch_team != defender:
		_goal_kick(defender)
		return
	# shortcut: a corner is a ground pass, no aerial duels; add crosses with heading.
	var flag := Vector2(exit.x, 0.0 if exit.y < CENTRE.y else PITCH_SIZE.y)
	_begin_restart(RestartKind.CORNER, 1 - defender, flag, _nearest(1 - defender, flag, false))


## Goal kick for `team`: from the edge of its six-yard box, taken by its keeper.
func _goal_kick(team: int) -> void:
	_begin_restart(RestartKind.GOAL_KICK, team, _to_frame(team, Vector2(SIX_YARD_DEPTH, CENTRE.y)), _keeper_of(team).id)


func _win_loose_ball(p: PlayerState) -> void:
	var kind := MatchEvent.Kind.LOOSE_BALL_WON
	var data := {}
	var passer := _passer_id
	if p.team != ball.last_touch_team:
		kind = MatchEvent.Kind.INTERCEPT
	elif passer >= 0 and p.id != passer:
		kind = MatchEvent.Kind.PASS_COMPLETE
		data = {
			"passer": passer,
			"receiver": p.id,
			"distance": _pass_origin.distance_to(p.position),
			"ticks_held": _pass_ticks_held,
		}
	_give_ball(p)
	p.controlling_until_tick += _balance.first_touch_ticks
	if kind == MatchEvent.Kind.PASS_COMPLETE:
		_chain[p.team] += 1
		_last_complete_passer = passer
		_last_complete_receiver = p.id
	_emit(kind, p.id, data)
	var b := _balance
	if kind == MatchEvent.Kind.INTERCEPT:
		if passer >= 0:
			_add_favour(players[passer], b.favour_lost_ball, FavourSource.LOST_BALL)
		_add_favour(p, b.favour_interception, FavourSource.INTERCEPTION)
		_add_hype(p.team, b.hype_won_ball)
	elif kind == MatchEvent.Kind.PASS_COMPLETE:
		var pp := players[passer]
		if data["distance"] <= b.short_pass_max:
			_add_favour(pp, b.favour_short_pass, FavourSource.SHORT_PASS)
		if data["ticks_held"] <= _quick_pass_ticks:
			_add_favour(pp, b.favour_quick_pass, FavourSource.QUICK_PASS)
		if _to_frame(p.team, p.position).x >= FINAL_THIRD_X:
			_add_favour(pp, b.favour_final_third, FavourSource.FINAL_THIRD)
			_add_hype(p.team, b.hype_final_third_pass)


## Puts the ball at `p`'s feet and ends any set-piece limits. A change of team resets the losing side's pass chain and
## the assist record.
func _give_ball(p: PlayerState) -> void:
	_set_possession(p.team)
	_taker_id = -1
	_taker_kind = RestartKind.NONE
	ball.holder_id = p.id
	ball.last_touch_team = p.team
	ball.position = p.position
	ball.velocity = p.velocity
	ball.in_flight = false
	_held_since_tick = tick
	p.controlling_until_tick = tick + 1  # no first touch: decides next tick (_win_loose_ball adds one)
	_passer_id = -1
	_pass_receiver_id = -1


## A change of team resets the losing side's pass chain, the assist record and runs.
func _set_possession(team: int) -> void:
	if team == _possession_team:
		return
	if _possession_team >= 0:
		_chain[_possession_team] = 0
	_last_complete_passer = -1
	_last_complete_receiver = -1
	_possession_team = team
	_runs_on = false


## Match start and halftime: everyone is placed on their kickoff spot at once, and `team` kicks off once the
## restart pause is over.
func _kickoff(team: int) -> void:
	var kicker := players[_most_advanced(team)]
	_begin_restart(RestartKind.KICKOFF, team, CENTRE, kicker.id)  # first, so the support player is known
	for t in 2:
		for id: int in _on_pitch_ids[t]:
			var p := players[id]
			p.position = _kickoff_spot(p)
			p.velocity = Vector2.ZERO
			p.target = p.position
	kicker.position = CENTRE
	kicker.target = CENTRE


## Stops play for a `kind` restart by `team` from `spot`, taken by `taker_id`. The ball goes to the spot at
## `place_tick` (after a goal it waits in the net until then); play goes live restart_pause_seconds after the taker
## reaches it. Every restart starts a new move: no pass chain, no assist.
func _begin_restart(kind: RestartKind, team: int, spot: Vector2, taker_id: int, place_tick: int = tick) -> void:
	dead_ball = true
	restart_kind = kind
	_restart_team = team
	_restart_spot = spot
	_restart_taker = taker_id
	_place_tick = place_tick
	_live_tick = -1
	_dribbler_id = -1
	_shooter_id = -1
	ball.holder_id = -1
	ball.in_flight = false
	ball.velocity = Vector2.ZERO
	_chain = [0, 0]
	_last_complete_passer = -1
	_last_complete_receiver = -1
	kickoff_support_id = _kickoff_supporter(team) if kind == RestartKind.KICKOFF else -1
	if kind == RestartKind.KICKOFF:
		_possession_team = -1  # so runs reset even if the same team kicks off
	_set_possession(team)
	if place_tick <= tick:
		_place_ball()


## The ball goes to the restart spot: KICKOFF, or RESTART {kind, team}, naming the taker.
func _place_ball() -> void:
	_place_tick = -1
	ball.position = _restart_spot
	if restart_kind == RestartKind.KICKOFF:
		_emit(MatchEvent.Kind.KICKOFF, _restart_taker)
	else:
		_emit(MatchEvent.Kind.RESTART, _restart_taker, {"kind": restart_kind, "team": _restart_team})


## Start of each dead-ball tick: place the ball once a goal's pause is over, and go live once the restart pause after
## the taker's arrival (noted at the end of step()) is over. Going live hands him the ball, and he plays it this tick.
func _update_restart() -> void:
	if tick < _place_tick:
		return  # still in the net
	if tick == _place_tick:
		_place_ball()
	if _live_tick < 0 or tick < _live_tick:
		return
	dead_ball = false
	_halftime_window = false  # the second-half kickoff is taken
	var kind := restart_kind
	restart_kind = RestartKind.NONE
	var taker := players[_restart_taker]
	_give_ball(taker)  # clears the taker fields, so they're set after it
	taker.controlling_until_tick = tick
	_taker_id = taker.id
	_taker_kind = kind


## The restart `h` is taking while its limits last; NONE if he isn't the taker or has held it set_piece_hold_seconds.
func _set_piece_kind(h: PlayerState) -> RestartKind:
	if h.id != _taker_id or tick - _held_since_tick >= _set_piece_hold_ticks:
		return RestartKind.NONE
	return _taker_kind


## End of a dead-ball tick: each team's queue goes on together, using one in-play window (none in the halftime window).
## With no window left the queue waits, which can only happen before halftime. A queued player sent off since can't be
## replaced, so his substitution is dropped.
func _apply_substitutions() -> void:
	for t in 2:
		if _sub_queue[t].is_empty() or not (_halftime_window or _windows_used[t] < _balance.sub_windows):
			continue
		var made := 0
		for q: Dictionary in _sub_queue[t]:
			if players[q["out"]].on_pitch:
				_substitute(players[q["out"]], players[q["in"]])
				made += 1
		_sub_queue[t].clear()
		_subs_made[t] += made
		if made > 0 and not _halftime_window:
			_windows_used[t] += 1


## `p_in` comes on where `p_out` stands, in his slot and position, at sub_entry_favour; `p_out` takes `p_in`'s bench
## spot for good. A pending restart or kickoff support role passes to `p_in`.
func _substitute(p_out: PlayerState, p_in: PlayerState) -> void:
	_lose_grace(p_out)
	var bench_spot := p_in.position
	p_in.on_pitch = true
	p_in.slot = p_out.slot
	p_in.home_position = p_out.home_position
	p_in.is_keeper = p_out.is_keeper
	p_in.is_runner = p_out.is_runner
	p_in.is_back_line = p_out.is_back_line
	p_in.is_midfield = p_out.is_midfield
	p_in.position = p_out.position
	p_in.target = p_out.target
	p_in.velocity = Vector2.ZERO
	p_in.role = PlayerState.Role.SUPPORT
	p_in.favour = _balance.sub_entry_favour
	p_out.on_pitch = false
	p_out.is_subbed_off = true
	p_out.slot = -1
	p_out.role = PlayerState.Role.SUPPORT
	p_out.position = bench_spot
	p_out.target = bench_spot
	p_out.velocity = Vector2.ZERO
	if _restart_taker == p_out.id:
		_restart_taker = p_in.id
	if kickoff_support_id == p_out.id:
		kickoff_support_id = p_in.id
	_rebuild_on_pitch()
	_emit(MatchEvent.Kind.SUBSTITUTION, -1, {"team": p_out.team, "out": p_out.id, "in": p_in.id})


## Adds `amount` hype to `team`, times its manager's hype_gain_mult and capped at hype_max, and tallies what applied.
func _add_hype(team: int, amount: int) -> void:
	var before := _hype[team]
	var mult := _managers[team].hype_gain_mult if _managers[team] else 1.0
	_hype[team] = minf(before + amount * mult, _balance.hype_max)
	hype_earned[team][int(_second_half)] += _hype[team] - before


## Start of each tick: shouts whose time is up end (SHOUT_ENDED, oldest first) and come off their targets.
func _expire_shouts() -> void:
	var kept: Array[ActiveShout] = []
	for a in active_shouts:
		if tick < a.ends_tick:
			kept.append(a)
		else:
			_emit(MatchEvent.Kind.SHOUT_ENDED, -1, {"team": a.team, "shout": a.shout.id, "targets": a.targets})
	if kept.size() < active_shouts.size():
		active_shouts = kept
		_refresh_shout_bonus()


## Sets every player's shout_bonus to the largest delta per attribute among the active shouts on him: shouts on the
## same attribute don't stack, different attributes do, and a lone negative delta still lands.
func _refresh_shout_bonus() -> void:
	var zeros := PackedInt32Array()
	zeros.resize(PlayerState.Attr.size())
	var taken := {}  # id * attribute count + attribute: a shout has set it
	for p in players:
		p.shout_bonus = zeros.duplicate()  # packed arrays are shared by reference: one each
	for a in active_shouts:
		for id: int in a.targets:
			var b := players[id].shout_bonus
			for attr: PlayerState.Attr in a.shout.attr_deltas:
				var d: int = a.shout.attr_deltas[attr]
				var key := id * PlayerState.Attr.size() + attr
				if not taken.has(key) or d > b[attr]:
					b[attr] = d
					taken[key] = true


## The on-pitch players of `team` a shout aimed at `target` lands on. ONE_PLAYER is the most-favoured one (ties to
## the lower id).
func _shout_targets(team: int, target: ShoutData.Target) -> PackedInt32Array:
	var ids := PackedInt32Array()
	var best := -1
	for id: int in _on_pitch_ids[team]:
		var p := players[id]
		match target:
			ShoutData.Target.ONE_PLAYER:
				if best < 0 or p.favour > players[best].favour:
					best = id
			ShoutData.Target.LINE_DEFENCE:
				if p.is_back_line:
					ids.append(id)
			ShoutData.Target.LINE_MIDFIELD:
				if p.is_midfield:
					ids.append(id)
			ShoutData.Target.TEAM:
				ids.append(id)
	if best >= 0:
		ids.append(best)
	return ids


## Changes `p`'s favour by `amount` (clamped to 0-100), tallies what actually changed under `source`, and turns him
## into a Wretch, or back, when he crosses a threshold.
func _add_favour(p: PlayerState, amount: float, source: FavourSource) -> void:
	if p.is_wretch and source == FavourSource.LOST_BALL:
		favour_skipped[p.team][source] += amount  # the Eye only watches whether a Wretch redeems
		return
	var before := p.favour
	p.favour = clampf(before + amount, 0.0, 100.0)
	var applied := p.favour - before
	if applied > 0.0:
		favour_gained[p.team][source] += applied
	else:
		favour_lost[p.team][source] += applied
	if not p.is_wretch and p.favour <= _balance.wretch_threshold:
		p.wretch_part = _rng.randi_range(PlayerState.WretchPart.HEAD, PlayerState.WretchPart.LEGS) \
				as PlayerState.WretchPart
		# TODO: seal his skills once skills exist.
		_emit(MatchEvent.Kind.WRETCHED, p.id, {"part": p.wretch_part})
		_lose_grace(p)
	elif p.is_wretch and p.favour >= _balance.redeem_threshold:
		p.wretch_part = PlayerState.WretchPart.NONE
		_emit(MatchEvent.Kind.REDEEMED, p.id)


## Called every tick: on-pitch players whose drift interval (wretch_drift_seconds for a Wretch, favour_drift_seconds
## otherwise) is up move favour_drift_amount back toward neutral.
func _drift_favour() -> void:
	for t in 2:
		for id: int in _on_pitch_ids[t]:
			var p := players[id]
			var every := _wretch_drift_ticks if p.is_wretch else _favour_drift_ticks
			if every <= 0 or tick % every != 0:
				continue
			var drifted := move_toward(p.favour, PlayerState.FAVOUR_NEUTRAL, _balance.favour_drift_amount)
			_add_favour(p, drifted - p.favour, FavourSource.DRIFT)


## Points the pupils at the pupil_count most-favoured eligible players: on the pitch, not a Wretch, above neutral
## favour. On a tie the player already Graced keeps his pupil, then an _rng roll decides, then id. Pupils with nobody
## eligible wander.
func _retarget_pupils() -> void:
	var candidates: Array[PlayerState] = []
	var roll := {}
	for t in 2:
		for id: int in _on_pitch_ids[t]:
			var p := players[id]
			if not p.is_wretch and p.favour > PlayerState.FAVOUR_NEUTRAL:
				candidates.append(p)
				roll[id] = _rng.randi()
	candidates.sort_custom(func(a: PlayerState, b: PlayerState) -> bool:
		if a.favour != b.favour:
			return a.favour > b.favour
		if a.is_graced != b.is_graced:
			return a.is_graced
		if roll[a.id] != roll[b.id]:
			return roll[a.id] < roll[b.id]
		return a.id < b.id)
	var chosen := {}
	for i in mini(_balance.pupil_count, candidates.size()):
		chosen[candidates[i].id] = true
	for t in 2:
		for id: int in _on_pitch_ids[t]:
			_set_graced(players[id], chosen.has(id))
	_update_split()


## Grace on or off, with a GRACED/UNGRACED event when it changes. Call _update_split() afterwards.
func _set_graced(p: PlayerState, on: bool) -> void:
	if p.is_graced == on:
		return
	p.is_graced = on
	_emit(MatchEvent.Kind.GRACED if on else MatchEvent.Kind.UNGRACED, p.id)


## A Graced player who becomes a Wretch or is sent off loses his pupil at once; it wanders until the next retarget.
func _lose_grace(p: PlayerState) -> void:
	if p.is_graced:
		_set_graced(p, false)
		_update_split()


## Recounts the pupils on each team and retargets the tilt when the difference changes.
func _update_split() -> void:
	var count: Array[int] = [0, 0]
	for t in 2:
		for id: int in _on_pitch_ids[t]:
			count[t] += int(players[id].is_graced)
	if count == _pupils:
		return
	_pupils = count
	_emit(MatchEvent.Kind.PUPILS_CHANGED, -1, {"home": count[0], "away": count[1]})
	var target := count[0] - count[1]
	if target != _tilt_target:
		_tilt_target = target
		_tilt_rate = absf(target - tilt) / _tilt_lag_ticks
		_emit(MatchEvent.Kind.TILT_CHANGED, -1, {"target": target})


## Off-pitch spot number `slot` along `team`'s bench, just outside the touchline.
func _bench_spot(team: int, slot: int) -> Vector2:
	var x := BENCH_X_START + slot * BENCH_X_STEP
	return Vector2(x if team == 0 else PITCH_SIZE.x - x, BENCH_Y)


func _rebuild_on_pitch() -> void:
	for t in 2:
		var ids := PackedInt32Array()
		for p in players:
			if p.team == t and p.on_pitch:
				ids.append(p.id)
		_on_pitch_ids[t] = ids


func _emit(kind: MatchEvent.Kind, player_id: int = -1, data: Dictionary = {}) -> void:
	_events.append(MatchEvent.new(kind, tick, player_id, data))


## Mirrors between world coordinates and `team`'s attack frame (own goal at x = 0). Self-inverse.
func _to_frame(team: int, v: Vector2) -> Vector2:
	return v if attack_dir(team) > 0.0 else Vector2(PITCH_SIZE.x - v.x, v.y)


func _goal_for(team: int) -> Vector2:
	return _to_frame(team, Vector2(PITCH_SIZE.x, CENTRE.y))


func _nearest(team: int, pos: Vector2, include_keeper: bool) -> int:
	var best_id := -1
	var best_d := INF
	for id: int in _on_pitch_ids[team]:
		var p := players[id]
		if p.is_keeper and not include_keeper:
			continue
		var d := p.position.distance_squared_to(pos)
		if d < best_d:
			best_d = d
			best_id = id
	return best_id


func _nearest_opponent_dist(team: int, pos: Vector2) -> float:
	var id := _nearest(1 - team, pos, true)
	return INF if id < 0 else players[id].position.distance_to(pos)


## How closely `p` is pressed: 1 with an opponent on him, 0 with nobody within pressure_radius.
func _pressure(p: PlayerState) -> float:
	return clampf(1.0 - _nearest_opponent_dist(p.team, p.position) / _balance.pressure_radius, 0.0, 1.0)


## Distance from the pass lane `from` (release point) -> `to` to the nearest opponent who can contest it. Opponents
## beside or behind the release point are ignored, matching the release-tick contest in _update_ball().
func _lane_clearance(team: int, from: Vector2, to: Vector2) -> float:
	var best := INF
	for id: int in _on_pitch_ids[1 - team]:
		var q := players[id].position
		if _ahead_of_release(q, from, to):
			best = minf(best, q.distance_to(Geometry2D.get_closest_point_to_segment(q, from, to)))
	return best


## True if `q` projects ahead of the release point `from` along the pass toward `to` (t > 0 on the segment).
func _ahead_of_release(q: Vector2, from: Vector2, to: Vector2) -> bool:
	return (q - from).dot(to - from) > 0.0


func _most_advanced(team: int) -> int:
	var best_id := -1
	var best_x := -INF
	for id: int in _on_pitch_ids[team]:
		if players[id].home_position.x > best_x:
			best_x = players[id].home_position.x
			best_id = id
	return best_id


func _keeper_of(team: int) -> PlayerState:
	for id: int in _on_pitch_ids[team]:
		if players[id].is_keeper:
			return players[id]
	return players[_on_pitch_ids[team][0]]


func _attr_ratio(p: PlayerState, a: PlayerState.Attr) -> float:
	return p.attr(a) / PlayerState.ATTR_AVERAGE


func _noise() -> float:
	return _rng.randf() * _balance.decision_noise
