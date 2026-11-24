class_name MatchEvent
extends RefCounted
## Something that happened during a tick. The sim's only way of talking to the view, feed and sounds.

enum Kind {
	KICKOFF,
	PASS,
	PASS_COMPLETE,
	TACKLE,
	INTERCEPT,
	LOOSE_BALL_WON,
	SHOT,
	GOAL,
	RESTART,  ## the ball is placed for a data["kind"] (MatchSim.RestartKind, never KICKOFF) to data["team"]; player_id takes it
	FOUL,  ## player_id fouled data["victim"]
	CARD,  ## data["color"] is "yellow" or "red"; a second yellow emits a yellow, then a red
	WRETCHED,  ## favour fell to wretch_threshold; data["part"] is the PlayerState.WretchPart twisted
	REDEEMED,  ## a Wretch's favour climbed back to redeem_threshold
	GRACED,  ## a pupil locked onto player_id
	UNGRACED,  ## player_id's pupil left him
	PUPILS_CHANGED,  ## data["home"], data["away"]: pupils locked on each team; the rest are wandering
	TILT_CHANGED,  ## data["target"]: pupils on home - pupils on away, which the tilt now moves toward
	SHOUT_FIRED,  ## data["team"] fired the shout with id data["shout"] on the players in data["targets"]
	SHOUT_ENDED,  ## that shout ran out; same data
	SUBSTITUTION,  ## data["in"] came on for data["out"] (data["team"]), at a dead ball; the last events of its tick
	HALFTIME,
	FULL_TIME,
}

var kind: Kind
var tick: int
## The player the event is about, or -1.
var player_id: int
var data: Dictionary


func _init(p_kind: Kind, p_tick: int, p_player_id: int = -1, p_data: Dictionary = {}) -> void:
	kind = p_kind
	tick = p_tick
	player_id = p_player_id
	data = p_data
