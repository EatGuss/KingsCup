class_name PlayerState
extends RefCounted
## One player's state for a whole match. Written only by MatchSim; views read it.

enum Attr { PACE, STRENGTH, PASSING, VISION, FINISHING, TACKLING, STAMINA, DISCIPLINE }
## What an on-pitch player is doing this tick. SUPPORT: holding shape, carrying or receiving the ball.
## PRESS: going after the opponents' ball. MAKING_RUN: running beyond the defence.
enum Role { SUPPORT, PRESS, MAKING_RUN }
## The body part the Eye twisted when he became a Wretch; NONE when he isn't one.
enum WretchPart { NONE, HEAD, TORSO, ARMS, LEGS }

const ATTR_AVERAGE: float = 50.0
# shortcut: two of the jam's seven attributes per part; expand when the full attribute list arrives.
## Attributes scaled by wretch_part_mult for each WretchPart, indexed by WretchPart.
const WRETCH_PART_ATTRS: Array[Array] = [
	[],
	[Attr.VISION, Attr.PASSING],
	[Attr.STAMINA, Attr.STRENGTH],
	[Attr.STRENGTH, Attr.TACKLING],
	[Attr.PACE, Attr.FINISHING],
]
## Favour every player starts a match at, and drifts back toward.
const FAVOUR_NEUTRAL: float = 50.0

var id: int
var team: int
var is_keeper: bool = false
## Makes forward runs when the team attacks.
var is_runner: bool = false
## Part of the back line, which holds at defensive_line_min when defending.
var is_back_line: bool = false
## Part of the midfield line.
var is_midfield: bool = false
## The flags above describe the slot he plays in; a bench player carries his natural position's until he comes on
## and takes the leaving player's.
var on_pitch: bool = false
## Formation slot (0-10) he holds on the pitch, kept after a red card; -1 on the bench or once substituted off.
var slot: int = -1
var is_sent_off: bool = false
## Substituted off: he never comes back on.
var is_subbed_off: bool = false
## Set each tick for on-pitch players.
var role: Role = Role.SUPPORT
var position: Vector2 = Vector2.ZERO
var velocity: Vector2 = Vector2.ZERO
## Where the player was steering this tick. Written each tick for on-pitch players.
var target: Vector2 = Vector2.ZERO
## Formation slot in the team's attack frame (own goal line at x = 0).
var home_position: Vector2 = Vector2.ZERO
## First tick this player may attempt a tackle again after being beaten.
var tackle_ready_tick: int = 0
## First tick this player may decide again after gaining the ball; he's controlling it (first touch) while
## tick < this. Read-only for views and the overlay.
var controlling_until_tick: int = 0
## The Eye's opinion of him, 0-100.
var favour: float = FAVOUR_NEUTRAL
## Twisted by the Eye (his favour fell to wretch_threshold): one body part's attributes are scaled down until he's
## redeemed. Read-only for views.
var wretch_part: WretchPart = WretchPart.NONE
var is_wretch: bool:
	get:
		return wretch_part != WretchPart.NONE
## Watched by one of the Eye's pupils: his highest base attribute gets grace_bonus. Read-only for views.
var is_graced: bool = false
var yellow_cards: int = 0
## Base attribute values (1-100), indexed by Attr. Read them through attr().
var base_attrs: PackedInt32Array = PackedInt32Array()
## The strongest active shout delta on each attribute (0 with none; negative for a drawback), indexed by Attr.
## Written by MatchSim when a shout on him starts or ends. Read-only for views.
var shout_bonus: PackedInt32Array = PackedInt32Array()

var _balance: BalanceData


func _init(p_id: int, p_team: int, balance: BalanceData) -> void:
	id = p_id
	team = p_team
	_balance = balance
	# shortcut: identical average players; take stats from data/species/ once species exist.
	base_attrs.resize(Attr.size())
	base_attrs.fill(int(ATTR_AVERAGE))
	shout_bonus.resize(Attr.size())


## Current value of attribute `a`. The single place Wretch, Grace and shout modifiers apply.
## A Wretch can't be Graced, so at most one of those two applies; a shout adds on top of either.
func attr(a: Attr) -> int:
	var value := base_attrs[a]
	if a in WRETCH_PART_ATTRS[wretch_part]:
		value = roundi(value * _balance.wretch_part_mult)
	if is_graced and a == best_base_attr():
		value += _balance.grace_bonus
	return clampi(value + shout_bonus[a], 1, 100)


## His highest base attribute, the one Grace raises; ties go to the earlier Attr.
func best_base_attr() -> Attr:
	var best := 0
	for a in Attr.size():
		if base_attrs[a] > base_attrs[best]:
			best = a
	return best as Attr
