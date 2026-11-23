class_name PlayerState
extends RefCounted
## One player's state for a whole match. Written only by MatchSim; views read it.

enum Attr { PACE, STRENGTH, PASSING, VISION, FINISHING, TACKLING, STAMINA }
## What an on-pitch player is doing this tick. SUPPORT: holding shape, carrying or receiving the ball.
## PRESS: going after the opponents' ball. MAKING_RUN: running beyond the defence.
enum Role { SUPPORT, PRESS, MAKING_RUN }

const ATTR_AVERAGE: float = 50.0
## Favour every player starts a match at, and drifts back toward.
const FAVOUR_NEUTRAL: float = 50.0

var id: int
var team: int
var is_keeper: bool = false
## Makes forward runs when the team attacks.
var is_runner: bool = false
## Part of the back line, which holds at defensive_line_min when defending.
var is_back_line: bool = false
var on_pitch: bool = false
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
## Twisted by the Eye: his favour fell to wretch_threshold, and attr() is scaled down until he's redeemed.
var is_wretch: bool = false
var yellow_cards: int = 0
## Base attribute values (1-100), indexed by Attr. Read them through attr().
var base_attrs: PackedInt32Array = PackedInt32Array()

var _wretch_attr_mult: float


func _init(p_id: int, p_team: int, wretch_attr_mult: float) -> void:
	id = p_id
	team = p_team
	_wretch_attr_mult = wretch_attr_mult
	# shortcut: identical average players; take stats from data/species/ once species exist.
	base_attrs.resize(Attr.size())
	base_attrs.fill(int(ATTR_AVERAGE))


## Current value of attribute `a`. The single place Wretch, Grace and shout modifiers will apply.
func attr(a: Attr) -> int:
	return roundi(base_attrs[a] * _wretch_attr_mult) if is_wretch else base_attrs[a]
