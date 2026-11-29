class_name BalanceData
extends Resource
## Global tunables. Defaults equal the starting values, so BalanceData.new() works without balance.tres.
## Distances in metres, speeds in metres per tick, chances 0-1.

@export_group("Movement")
@export var player_speed_min: float = 1.0
@export var player_speed_max: float = 2.0
## Speed multiplier for whoever has the ball at their feet: dribble_speed_factor when fully pressed,
## carry_speed_factor with nobody within pressure_radius, blended by pressure in between.
@export var dribble_speed_factor: float = 0.7
@export var carry_speed_factor: float = 0.9
## How far team shape follows the ball, along and across the pitch.
@export var shift_x: float = 0.5
@export var shift_y: float = 0.3
## Multiplier on shift_x/shift_y for keepers.
@export var keeper_shift_factor: float = 0.2
## How far the team in possession pushes up from its shifted slots.
@export var possession_push: float = 6.0
## How far ahead of the ball a forward runs (capped at the offside line).
@export var run_depth: float = 30.0
## Runs start once the ball reaches this attack-frame x, and last until possession is lost.
@export var run_trigger_x: float = 35.0
## Step size of the candidate points a player in possession checks when looking for space.
@export var space_probe: float = 5.0
## Metres from its own goal line that the back line won't drop below while the ball is further out.
# shortcut: becomes a per-formation dial (defensive line height, design doc Formations section) when formations
# move to data/formations/.
@export var defensive_line_min: float = 12.0

@export_group("Ball")
@export var pass_speed: float = 5.0
@export var shot_speed: float = 8.0
@export var pass_max_range: float = 35.0
## Max distance of a throw-in.
@export var throw_range: float = 20.0
## Max distance ahead of a running teammate that a through ball is aimed, along his run.
@export var through_ball_lead: float = 4.0
## Share of pass_speed a pass keeps when it reaches its aim and becomes a loose ball.
@export var pass_arrive_factor: float = 0.3
## Radians. Pass error = rand(-1, 1) * pass_error_max * (1 - passing/100) * clamp(distance/pass_max_range,
## pass_error_min_factor, 1), times pressure_error_mult if an opponent is within tackle_range of the passer.
@export var pass_error_max: float = 0.55
## Share of the distance term a short pass still gets, so even short passes can stray.
@export var pass_error_min_factor: float = 0.25
@export var pressure_error_mult: float = 2.0
## Ticks a player who gains control (pass received, interception, loose ball) holds it in place before deciding.
@export var first_touch_ticks: int = 1
## Velocity multiplier per tick for a loose ball.
@export var ball_friction: float = 0.85
## How close to the ball's path a player must be to contest it.
@export var control_radius: float = 1.5
@export var contest_roll_min: float = 0.5
@export var contest_roll_max: float = 1.0
## Added to the intended receiver's contest roll.
@export var receiver_bonus: float = 0.2

@export_group("Duels and shots")
@export var tackle_range: float = 2.0
@export var tackle_base_chance: float = 0.2
## Real seconds a beaten tackler must wait before trying again.
@export var tackle_cooldown_seconds: float = 1.0
## Chance a failed tackle is a foul.
@export var foul_chance: float = 0.25
## Chance a foul is a yellow card; a second yellow is a red.
@export var yellow_chance: float = 0.3
@export var shoot_range: float = 28.0
## Shot quality is (1 - distance/shoot_range) * finishing/50; below this, shooting isn't considered.
@export var shot_min_quality: float = 0.25
@export var shot_on_target_base: float = 0.5
@export var shot_beat_keeper_base: float = 0.7

@export_group("Restarts")
## Real seconds the ball stays in the net after a goal before it goes back to the centre.
@export var goal_pause_seconds: float = 3.0
## Real seconds between the taker reaching the ball and play restarting.
@export var restart_pause_seconds: float = 1.0
## How far from the ball the defending side's outfield players stand at a restart (throw_in_distance for a
## throw-in).
@export var restart_distance: float = 9.15
@export var throw_in_distance: float = 2.0
## Real seconds a restart taker with no legal option holds the ball before he may play on normally.
@export var set_piece_hold_seconds: float = 2.0
## How far behind the ball a central midfielder stands at a kickoff, so the taker has a short pass.
@export var kickoff_support_distance: float = 6.0
## Real seconds a half may run past its whistle while the ball is live, waiting for it to go dead.
@export var max_stoppage_seconds: float = 5.0

@export_group("Hype")
# Hype a team earns, times its manager's hype_gain_mult. It resets to 0 at halftime, and conceding halves it.
@export var hype_max: int = 10
## Won tackle or interception.
@export var hype_won_ball: int = 1
## Completed pass whose receiver is in the final third.
@export var hype_final_third_pass: int = 1
## Shot on target, at release; goals included.
@export var hype_shot_on_target: int = 2
## Shot saved by the keeper (the sim has no rebounds, so every save is clean).
@export var hype_save: int = 2
# shortcut: unused until skills exist; award it when a skill fires.
@export var hype_skill: int = 2
@export var hype_goal: int = 5

@export_group("Substitutions")
@export var subs_per_match: int = 5
## In-play windows a team may use; everything queued goes on together at the next dead ball and uses one. The halftime
## window is free.
@export var sub_windows: int = 3
## A substitute's favour when he comes on.
@export var sub_entry_favour: float = 50.0

@export_group("Season")
# First-pass numbers, to tune. Both meters run 0-100 and change after each of your matches.
@export var meter_start: float = 50.0
## Citizens: by result, plus citizens_upset_win for beating a higher-tier club and citizens_upset_loss for losing to a
## lower-tier one.
@export var citizens_win: float = 6.0
@export var citizens_draw: float = 1.0
@export var citizens_loss: float = -5.0
@export var citizens_upset_win: float = 3.0
@export var citizens_upset_loss: float = -3.0
## The Eye: (your side's share of the pupils over the match - 0.5) times this, so +-20 at the extremes.
@export var eye_pupil_mult: float = 40.0
## Added to the Eye after each of your matches, on top of the pupil term. Panoptes is hard to please: an even share of
## the pupils still sinks the Eye, so doing nothing isn't safe.
@export var eye_drift: float = -1.5
## The Citizens at or below sack_threshold: sacked. The Eye at or below it, or both at or below smite_threshold: Panoptes
## smites you.
@export var sack_threshold: float = 15.0
@export var smite_threshold: float = 25.0

@export_group("Squads")
## A generated player's quality: squad_quality_base + (club tier - squad_tier_neutral) * squad_quality_step. 4.5 is the
## mean tier, so the league stays centred on the base.
@export var squad_quality_base: float = 50.0
@export var squad_quality_step: float = 4.0
@export var squad_tier_neutral: float = 4.5
## Each attribute is quality x its species weight, plus or minus up to this.
@export var squad_attr_spread: int = 6
## Chance a slot goes to the club's species lean, when that species can play the slot's line.
@export var squad_lean_share: float = 0.6

@export_group("Decisions")
## Max random bonus added to each option's score.
@export var decision_noise: float = 0.15
## Pass score = openness * (w_pass_retain * pressure + w_pass_progress * forward progress).
@export var w_pass_retain: float = 0.4
@export var w_pass_progress: float = 3.0
## Holder pressure = clamp(1 - nearest opponent distance / pressure_radius, 0, 1); an unpressed holder gets no
## retention bonus for passing.
@export var pressure_radius: float = 5.0
## Metres. Forward progress below this counts as 0 in the pass score, so token forward passes don't beat a carry.
@export var pass_min_progress: float = 5.0
@export var w_dribble_space: float = 0.6
@export var w_shoot: float = 1.0
## Distance at which a receiver counts as fully open.
@export var openness_norm: float = 10.0
## Distance from the pass lane at which it counts as fully clear.
@export var lane_norm: float = 5.0
## Distance to the nearest opponent at which a dribbler has full space.
@export var dribble_space_norm: float = 10.0

@export_group("Favour")
# Favour points (0-100 scale) added to the player responsible. Penalties are negative.
## Completed pass of at most short_pass_max metres, to the passer.
@export var favour_short_pass: float = 1.0
@export var short_pass_max: float = 20.0
## Extra on any completed pass released within quick_pass_seconds of receiving, to the passer.
@export var favour_quick_pass: float = 1.0
@export var quick_pass_seconds: float = 1.0
## Completed pass whose receiver is in the final third, to the passer.
@export var favour_final_third: float = 2.0
@export var favour_assist: float = 5.0
@export var favour_goal: float = 6.0
## Extra to the scorer when the move had at least goal_move_passes completed passes.
@export var favour_goal_move: float = 4.0
@export var goal_move_passes: int = 5
## Any pass of at least long_ball_min metres, to the passer.
@export var favour_long_ball: float = -2.0
@export var long_ball_min: float = 30.0
## Pass intercepted (to the passer) or ball tackled away (to the holder). Doesn't apply to Wretches.
@export var favour_lost_ball: float = -4.0
@export var favour_foul: float = -10.0
@export var favour_yellow: float = -15.0
## Won tackle (to the tackler; a won tackle is never a foul) and interception (to the interceptor).
@export var favour_clean_tackle: float = 2.0
@export var favour_interception: float = 1.0
## Every favour_drift_seconds (wretch_drift_seconds for a Wretch), each on-pitch player's favour moves this much
## toward 50.
@export var favour_drift_amount: float = 1.0
@export var favour_drift_seconds: float = 30.0
@export var wretch_drift_seconds: float = 5.0
## At or below this favour a player becomes a Wretch; at or above redeem_threshold a Wretch returns to normal.
@export var wretch_threshold: float = 15.0
@export var redeem_threshold: float = 30.0
## A Wretch's twisted body part scales its attributes (PlayerState.WRETCH_PART_ATTRS) by this.
@export var wretch_part_mult: float = 0.5

@export_group("Eye")
## Pupils lock onto the most-favoured eligible players (above 50 favour, not a Wretch) and Grace them.
@export var pupil_count: int = 5
@export var pupil_retarget_seconds: float = 10.0
## Added to a Graced player's highest base attribute.
@export var grace_bonus: int = 6
## Real seconds the tilt takes to reach a new target (pupils on home - pupils on away).
@export var tilt_lag_seconds: float = 2.5
## Metres per tick squared on a loose ball at full tilt, toward the downhill goal.
@export var tilt_ball_accel: float = 0.3
## Speed multiplier at full tilt for a player running straight downhill (+) or uphill (-).
@export var tilt_speed_mult: float = 0.5
