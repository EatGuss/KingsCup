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
	OUT,
	FOUL,  ## player_id fouled data["victim"]
	CARD,  ## data["color"] is "yellow" or "red"; a second yellow emits a yellow, then a red
	WRETCHED,  ## favour fell to wretch_threshold
	REDEEMED,  ## a Wretch's favour climbed back to redeem_threshold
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
