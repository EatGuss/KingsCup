class_name BallState
extends RefCounted
## The ball. Written only by MatchSim; views read it.

var position: Vector2 = Vector2.ZERO
var velocity: Vector2 = Vector2.ZERO
## Id of the player in control, or -1 while the ball is loose.
var holder_id: int = -1
var last_touch_team: int = -1
## Where the current pass is going. Read-only for views and the debug overlay.
var aim: Vector2 = Vector2.ZERO
## True while a pass flies straight to `aim`; it becomes an ordinary loose ball on arrival. Read-only for views.
var in_flight: bool = false
