class_name SquadGen
extends RefCounted
## Generates every club's 18-man squad for a season from its species lean, each slot's line, and a quality from its
## tier; and puts a squad onto a MatchSim's players. No nodes; all randomness from the RNG it's given.

const SPECIES_IDS: Array[String] = ["human", "goblin", "dwarf", "orc", "elf", "centaur", "treefolk", "troll"]
## The design doc's cluster for each jam attribute (PlayerState.Attr order). Tackling counts as a duel, so Strength.
const ATTR_CLUSTERS: Array[String] = [
	"pace", "strength", "technique", "vision", "technique", "strength", "stamina", "discipline",
]


## One generated player.
class Player:
	var name: String
	var species: SpeciesData
	## "G", "D", "M" or "F": the line of the slot he was generated for.
	var line: String
	## Base attributes, PlayerState.Attr order.
	var attrs: PackedInt32Array

	## His average attribute, for lists.
	func rating() -> int:
		var total := 0
		for a in attrs:
			total += a
		return roundi(float(total) / attrs.size())


## The eight species, from data/species, by id.
static func load_species() -> Dictionary:
	var by_id := {}
	for id in SPECIES_IDS:
		by_id[id] = load("res://data/species/%s.tres" % id) as SpeciesData
	return by_id


## G, D, M or F for squad index `i` (0-17): the starters' formation slots, then the bench's roles.
static func line_of(i: int) -> String:
	var s := i if i < MatchSim.STARTERS else MatchSim.BENCH_ROLE_SLOTS[i - MatchSim.STARTERS]
	if s == 0:
		return "G"
	if s in MatchSim.BACK_LINE_SLOTS:
		return "D"
	if s in MatchSim.MIDFIELD_SLOTS:
		return "M"
	return "F"


## Squads for `clubs`, in club order, each 18 Players in squad order (starters by formation slot, then the bench).
## Names are unique across all of them.
static func generate(clubs: Array[ClubData], species: Dictionary, balance: BalanceData,
		rng: RandomNumberGenerator) -> Array[Array]:
	var name_pools := {}  # species id -> its names, shuffled, drawn from the back
	for id: String in SPECIES_IDS:
		var pool: Array[String] = (species[id] as SpeciesData).names.duplicate()
		_shuffle(pool, rng)
		name_pools[id] = pool
	var used := {}
	var squads: Array[Array] = []
	for club in clubs:
		var quality := balance.squad_quality_base + (club.tier - balance.squad_tier_neutral) * balance.squad_quality_step
		var squad: Array = []
		for i in MatchSim.SQUAD_SIZE:
			var p := Player.new()
			p.line = line_of(i)
			p.species = _pick_species(club, p.line, species, balance, rng)
			p.name = _pick_name(p.species, name_pools, used)
			p.attrs = _roll_attrs(p.species, quality, balance, rng)
			squad.append(p)
		squads.append(squad)
	return squads


## Puts `home` and `away` (squads from generate()) onto `sim`'s players. Call before the first step: MatchSim's
## constructor reads no attributes and draws no random numbers, so this is as if it had built them so.
# shortcut: MatchSim has no squad input yet.
static func apply(sim: MatchSim, home: Array, away: Array) -> void:
	for p in sim.players:
		var squad := home if p.team == 0 else away
		p.base_attrs = (squad[p.id % MatchSim.SQUAD_SIZE] as Player).attrs.duplicate()


## The club's lean if it can play `line` and the lean roll says so, else any species that can, evenly.
static func _pick_species(club: ClubData, line: String, species: Dictionary, balance: BalanceData,
		rng: RandomNumberGenerator) -> SpeciesData:
	var lean := species[club.species_lean] as SpeciesData
	var roll := rng.randf()  # drawn for every slot, so one club's choices don't shift the rolls of the next
	if line in lean.lines and roll < balance.squad_lean_share:
		return lean
	var fits: Array[SpeciesData] = []
	for id: String in SPECIES_IDS:
		if line in (species[id] as SpeciesData).lines:
			fits.append(species[id])
	return fits[rng.randi_range(0, fits.size() - 1)]


## The next unused name for `s`; once its list runs dry, a numbered one ("Grusk II").
static func _pick_name(s: SpeciesData, pools: Dictionary, used: Dictionary) -> String:
	var pool: Array[String] = pools[s.id]
	var name := ""
	if not pool.is_empty():
		name = pool.pop_back()
	else:
		var k := 0
		name = "%s %s" % [s.names[0], _roman(2)]
		while used.has(name):
			k += 1
			name = "%s %s" % [s.names[k % s.names.size()], _roman(2 + k / s.names.size())]
	used[name] = true
	return name


## Each jam attribute: quality x the species' weight for its cluster, plus or minus squad_attr_spread, within 1-100
## and the species' cap on that cluster.
static func _roll_attrs(s: SpeciesData, quality: float, balance: BalanceData, rng: RandomNumberGenerator) -> PackedInt32Array:
	var attrs := PackedInt32Array()
	for a in PlayerState.Attr.size():
		var cluster := ATTR_CLUSTERS[a]
		var weight: float = s.weights.get(cluster, 1.0)
		var cap: int = s.caps.get(cluster, 100)
		var value := roundi(quality * weight) + rng.randi_range(-balance.squad_attr_spread, balance.squad_attr_spread)
		attrs.append(clampi(value, 1, mini(100, cap)))
	return attrs


static func _shuffle(list: Array[String], rng: RandomNumberGenerator) -> void:
	for i in range(list.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var swap := list[i]
		list[i] = list[j]
		list[j] = swap


static func _roman(n: int) -> String:
	return ["", "I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X"][mini(n, 10)]
