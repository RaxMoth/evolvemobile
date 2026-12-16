extends Node

## CombatEvents - Typed StringName constants for state chart events.
## Use these instead of raw strings when calling state_chart.send_event(),
## so the addon's debug-build event-name validation catches typos at runtime
## and the editor can autocomplete.
##
## Add new event names HERE first, then add the matching transition in the
## state chart scene. The addon validates that every send_event() target
## exists as a transition in the chart.

# --- AI / combat lifecycle events ---
const ENEMY_ENTERED := &"enemy_entered"
const ENEMY_EXITED  := &"enemy_exited"
const ENEMY_FIGHT   := &"enemy_fight"
const TARGET_LOST   := &"target_lost"
const RE_APPROACH   := &"re_approach"
## CombatInstinct: leave the fight (Approach and Fight -> Withdraw) and come
## back into it (Withdraw -> Approach). Events of their own: an enemy that
## enters the detection area must not pull a withdrawing fighter back in.
const BREAK_OFF        := &"break_off"
const RETURN_TO_FIGHT  := &"return_to_fight"
const SELF_DEAD     := &"self_dead"
## Vampiric Rebirth: the lethal hit sends a monster into its chart's
## Scattered state instead of Dead (MonsterBase._try_rebirth).
const SELF_SCATTERED := &"self_scattered"
## Pooling: Dead -> Idle when a parked mob is respawned (see MobBase.on_spawned).
const RESET         := &"reset"
