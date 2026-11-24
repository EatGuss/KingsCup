class_name SimTime
extends RefCounted
## Tick constants and conversion from real seconds (how data stores durations) to sim ticks.

const TICK_RATE: int = 4
## Regulation length; each half can run on for stoppage (max_stoppage_seconds), so a match is a little longer.
const TICKS_PER_MATCH: int = 960
const TICKS_PER_HALF: int = 480
const MATCH_SECONDS_PER_TICK: float = 5.625


## Converts real seconds at 1x speed to whole ticks, rounding to the nearest tick.
static func seconds_to_ticks(seconds: float) -> int:
	return roundi(seconds * TICK_RATE)
