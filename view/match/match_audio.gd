class_name MatchAudio
extends Node
## The match's sound, played from the event list MatchView hands over each tick, as the banners are; nothing in sim/
## knows it exists. The short one-shots share a pool of POOL_SIZE players, reused round-robin (the oldest goes first);
## the goal roar and the long whistle each have a player of their own, so the pool can't cut them off; the crowd loops on
## its own player from the kick-off at tick 0 to full time, so it's never on under a menu. M (toggle_mute) mutes the
## master bus, menus included.

const POOL_SIZE: int = 8
## A sound doesn't restart within this much real time of its last start, so 4x and the burst after a frame hitch don't
## machine-gun it.
const MIN_GAP_SECONDS: float = 0.06
## Each sound's file and its volume in dB, first pass.
const SOUNDS: Dictionary = {
	"kick": ["res://assets/audio/sfx_kick.wav", -8.0],
	"tackle": ["res://assets/audio/sfx_tackle.wav", -4.0],
	"whistle": ["res://assets/audio/sfx_whistle.wav", -3.0],
	"whistle_long": ["res://assets/audio/sfx_whistle_long.wav", -3.0],
	"shout": ["res://assets/audio/sfx_shout.wav", -2.0],
	"wretch": ["res://assets/audio/sfx_wretch.wav", 0.0],
	"goal": ["res://assets/audio/sfx_goal.ogg", 0.0],
}
## The sounds with a player of their own, outside the pool.
const DEDICATED: Array[String] = ["goal", "whistle_long"]
const CROWD_PATH: String = "res://assets/audio/amb_crowd.ogg"
const CROWD_DB: float = -10.0
## The sound for each kind of event. A KICKOFF whistles only at tick 0; the other restarts are silent.
const EVENT_SOUNDS: Dictionary = {
	MatchEvent.Kind.PASS: "kick",
	MatchEvent.Kind.SHOT: "kick",
	MatchEvent.Kind.TACKLE: "tackle",
	MatchEvent.Kind.FOUL: "whistle",
	MatchEvent.Kind.HALFTIME: "whistle_long",
	MatchEvent.Kind.FULL_TIME: "whistle_long",
	MatchEvent.Kind.GOAL: "goal",
	MatchEvent.Kind.SHOUT_FIRED: "shout",
	MatchEvent.Kind.WRETCHED: "wretch",
}
const MASTER_BUS: int = 0

## Sound name -> how many times it has started. Read-only; the smoke tests check it.
var played: Dictionary = {}
## The crowd loop's player. Read-only.
var crowd: AudioStreamPlayer

var _streams: Dictionary = {}
var _pool: Array[AudioStreamPlayer] = []
var _next: int = 0
## Dedicated sound name -> its player.
var _own: Dictionary = {}
## Real seconds since this node started, and each sound's last start on that clock.
var _clock: float = 0.0
var _last_start: Dictionary = {}


func _ready() -> void:
	for sound: String in SOUNDS:
		_streams[sound] = load(SOUNDS[sound][0])
	for i in POOL_SIZE:
		_pool.append(_add_player())
	for sound in DEDICATED:
		_own[sound] = _add_player(_streams[sound], SOUNDS[sound][1])
	crowd = _add_player(load(CROWD_PATH), CROWD_DB)


func _process(delta: float) -> void:
	_clock += delta  # real time, whatever the match speed


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_mute"):
		AudioServer.set_bus_mute(MASTER_BUS, not AudioServer.is_bus_mute(MASTER_BUS))


## Plays the sounds for one tick's `events`, and starts the crowd at the kick-off at tick 0 and stops it at full time.
func play_events(events: Array[MatchEvent]) -> void:
	for e in events:
		if e.kind == MatchEvent.Kind.KICKOFF and e.tick == 0:
			_play("whistle_long")
			crowd.play()
		elif EVENT_SOUNDS.has(e.kind):
			_play(EVENT_SOUNDS[e.kind])
		if e.kind == MatchEvent.Kind.FULL_TIME:
			crowd.stop()


func _play(sound: String) -> void:
	if _clock - _last_start.get(sound, -INF) < MIN_GAP_SECONDS:
		return
	_last_start[sound] = _clock
	var player: AudioStreamPlayer = _own.get(sound)
	if player == null:
		player = _pool[_next]
		_next = (_next + 1) % POOL_SIZE
		player.stream = _streams[sound]
		player.volume_db = SOUNDS[sound][1]
	player.play()
	played[sound] = played.get(sound, 0) + 1


func _add_player(stream: AudioStream = null, volume_db: float = 0.0) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.stream = stream
	player.volume_db = volume_db
	add_child(player)
	return player
