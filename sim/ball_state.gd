class_name BallState
extends RefCounted
## The ball. Written only by MatchSim; views read it.

var position: Vector2 = Vector2.ZERO
var velocity: Vector2 = Vector2.ZERO
## Id of the player in control, or -1 while the ball is loose.
var holder_id: int = -1
var last_touch_team: int = -1
