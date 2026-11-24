class_name ManagerData
extends Resource
## A manager race: how fast his team earns hype, and the three shouts he carries into a match.

@export var id: String = ""
@export var display_name: String = ""
## Multiplies all hype his team earns. From the design doc's Motivation stat: +-5% per point around a neutral 6.
@export var hype_gain_mult: float = 1.0
## Loadout slots 0-2, fired with MatchSim.fire_shout(team, slot).
@export var shouts: Array[ShoutData] = []
