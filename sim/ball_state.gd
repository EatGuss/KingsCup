class_name BallState
extends RefCounted
## The ball. Written only by MatchSim; views read it.

var position: Vector2 = Vector2.ZERO
var velocity: Vector2 = Vector2.ZERO
## Id of the player in control, or -1 while the ball is loose.
var holder_id: int = -1
var last_touch_team: int = -1
## Where the current pass or shot is actually going (a pass's aim rotated by the pass error). Read-only for views.
var aim: Vector2 = Vector2.ZERO
## Where the passer meant the current pass to go; the intended receiver runs here. Equals `aim` for a shot.
## Read-only for views.
var intended_aim: Vector2 = Vector2.ZERO
## True while a pass or shot flies straight to `aim`; a pass becomes an ordinary loose ball on arrival. Read-only for
## views.
var in_flight: bool = false
