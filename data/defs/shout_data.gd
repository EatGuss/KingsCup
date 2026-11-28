class_name ShoutData
extends Resource
## A manager's shout: attribute deltas for a set of the team's players, for a while, at a hype cost. Buff-only by
## design, though a delta may be negative as a drawback. MatchSim fires them; see MatchSim.fire_shout().

## ONE_PLAYER is the team's most-favoured player on the pitch; the lines are the back line and the midfield line;
## TEAM is everyone on the pitch, keeper included.
enum Target { ONE_PLAYER, LINE_DEFENCE, LINE_MIDFIELD, TEAM }

@export var id: String = ""
@export var display_name: String = ""
## A word or two for the in-match shout buttons ("BLOOD").
@export var short_name: String = ""
@export var hype_cost: int = 1
@export var target: Target = Target.TEAM
## Added to each target's attributes while the shout lasts. Shouts on the same attribute don't stack: the largest
## delta wins. A cluster in the design doc covers every jam attribute in it (Technique = PASSING and FINISHING).
@export var attr_deltas: Dictionary[PlayerState.Attr, int] = {}
## Real seconds at 1x; converted to ticks, so fast-forwarding doesn't shorten it.
@export var duration_seconds: float = 20.0
## Real seconds from firing until it can fire again. Unused when once_per_half.
@export var cooldown_seconds: float = 30.0
## A finisher: fires at most once per half.
@export var once_per_half: bool = false
