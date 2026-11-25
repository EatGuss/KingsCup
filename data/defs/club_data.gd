class_name ClubData
extends Resource
## A club in Miravalle's league.

@export var id: String = ""
@export var display_name: String = ""
## Shown in the menus and the table; in a match the sides keep the home and away colours.
@export var colour: Color = Color.WHITE
## 1 (weakest) to 8 (strongest).
@export var tier: int = 4
## The species most of the squad is drawn from (a data/species id).
# shortcut: recorded only until species and generated squads exist.
@export var species_lean: String = "human"
## The manager when the club isn't yours; your chosen race replaces it.
@export var manager: ManagerData
