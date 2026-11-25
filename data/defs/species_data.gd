class_name SpeciesData
extends Resource
## A player species, from the design doc's species tables. Weights shape a player (1.0 is the human baseline), caps
## bound him whatever his quality. game/squad_gen.gd maps the doc's clusters onto the jam's attributes.

@export var id: String = ""
@export var display_name: String = ""
## Cluster weights: pace, strength, technique, vision, composure, stamina, discipline.
@export var weights: Dictionary[String, float] = {}
## Hard ceilings, by cluster or by the doc's full attribute name (e.g. "strength": 40, "jumping_reach": 25).
@export var caps: Dictionary[String, int] = {}
## Within-cluster overrides by the doc's full attribute name (e.g. "agility": 1.6). Recorded for the full attribute list;
## none of them names a jam attribute yet.
@export var overrides: Dictionary[String, float] = {}
## The lines he can play, from the doc's natural positions: "G", "D", "M", "F".
@export var lines: Array[String] = []
## First names drawn for generated players; no two players in a season share one.
@export var names: Array[String] = []
