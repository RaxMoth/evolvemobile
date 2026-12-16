class_name CombatTemperament
extends Resource

## A fighter's character in a fight (README "Fight Identity"): how brave it
## is, its rhythm, where it stands, how fast it reads a warning and whom it
## goes for. One .tres per hero and per monster, read by the CombatInstinct
## node of its scene. Every rule is off at its default, so a temperament only
## names what makes its fighter different.

## Where a fighter stands between two swings.
## OWN_SIDE: the side its scene gives it (HeroBase.fight_side_deg).
## GUARD: between the enemy and the ally it goes for.
## SHELTER: with the guardian between itself and the enemy.
enum Station { OWN_SIDE, GUARD, SHELTER }

## One or two words for the F3 overlay ("Hit and run").
@export var trait_name: String = ""

@export_group("Station")
@export var station: Station = Station.OWN_SIDE
## Comes up to hang_back_distance and lets the guardian go in first, for at
## most this many seconds of an approach (0 = walks straight in).
@export var hang_back_time: float = 0.0
@export var hang_back_distance: float = 220.0

@export_group("Hit and Run")
## After this many strikes at an enemy fighter it steps out of reach and comes
## back in (0 = stays in).
@export var strikes_per_dive: int = 0
@export var dive_time: float = 1.6
@export var dive_distance: float = 190.0

@export_group("Courage")
## Breaks off below this share of its HP (0 = never). The pre-round aggression
## dial scales it for the heroes (MatchConfig.caution).
@export_range(0.0, 1.0) var break_hp_pct: float = 0.0
## Comes back once it has recovered to this share, or after break_time.
@export_range(0.0, 1.0) var return_hp_pct: float = 0.6
@export var break_time: float = 6.0
## Seconds after a return before its HP sends it out again.
@export var break_rest: float = 14.0
## Below this share of its HP it stays in and fights to the end (0 = off).
@export_range(0.0, 1.0) var frenzy_hp_pct: float = 0.0
## Breaks off when it lost this share of its maximum HP within shock_window
## seconds, however much is left (0 = off).
@export_range(0.0, 1.0) var shock_pct: float = 0.0
@export var shock_window: float = 3.0
## Runs for shelter when an enemy that goes for it comes this close (0 = never).
@export var panic_distance: float = 0.0
@export var panic_time: float = 1.5

## Hurt allies run to this fighter (the healer).
@export var tends_the_hurt: bool = false

@export_group("Flight")
## A fight it did not look for (MonsterBase.wants_to_flee: heroes catch a
## farming or resting monster, or turn up in numbers at an ambush): it bolts
## for this many seconds (0 = it stands and fights) ...
@export var flight_time: float = 0.0
@export var flight_speed_mult: float = 1.6
## ... and has to stand for this long before it can bolt again.
@export var flight_rest: float = 9.0

@export_group("Breath")
## Share of its maximum HP a second it recovers while it is out of the fight
## and nothing has hit it for breath_delay seconds.
@export var breath_pct_per_sec: float = 0.0
@export var breath_delay: float = 1.5

@export_group("Senses")
## Seconds it stands in an announced attack (AbilityBase.is_in_danger) before
## it gets out of the way (-1 = it never does).
@export var reaction_time: float = -1.0
## How much faster than its walk it dodges and runs.
@export var dodge_speed_mult: float = 2.0
@export var run_speed_mult: float = 1.25

@export_group("Prey")
## Score a target loses once it has withdrawn out of reach: how soon this
## fighter lets a runner go (0 = it follows).
@export var let_go: float = 0.0
## Score for a hero with nobody within prey_alone_radius, and for how much of
## its HP it is missing (the monster's choice of prey).
@export var prey_alone: float = 0.0
@export var prey_alone_radius: float = 200.0
@export var prey_hurt: float = 0.0


## True when this fighter watches for announced attacks at all.
func dodges() -> bool:
	return reaction_time >= 0.0
