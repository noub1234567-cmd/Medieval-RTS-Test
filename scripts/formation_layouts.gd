extends RefCounted

# Formation Layouts — the single source of truth for the soldier position distribution
# of the tactic formations, implementing the 16-tactic field deployment guide.
# Convention shared by every drawing in the guide: the TOP of the drawing is the enemy
# direction ("forward"), and rows are perpendicular lines spread across that direction.
#
# This module only computes destinations. Movement, formation discipline
# (unit.gd formation_hold) and tactic modifiers stay with the callers in game.gd.

const SLOT_SPACING := 38.0
const ROW_DEPTH := 42.0

const RANGED_IDS: Array = ["archer", "crossbowman"]
const MELEE_INFANTRY_IDS: Array = ["light_infantry", "heavy_infantry", "spearman"]
const CAVALRY_IDS: Array = ["light_cavalry", "heavy_cavalry"]


# ---------------------------------------------------------------- shared helpers

static func unit_id(unit: Variant) -> String:
	if unit == null or not is_instance_valid(unit):
		return ""
	var data: Variant = unit.get("soldier_data")
	if data == null:
		return ""
	return str(data.get("unit_id"))


static func centroid(units: Array) -> Vector2:
	var center := Vector2.ZERO
	var count := 0
	for unit in units:
		if not is_instance_valid(unit):
			continue
		center += unit.position
		count += 1
	return center / float(maxi(1, count))


static func lateral(forward: Vector2) -> Vector2:
	var direction := forward.normalized()
	if direction.length() < 0.1:
		direction = Vector2.RIGHT
	return Vector2(-direction.y, direction.x)


# Direction from a point toward the nearest living enemy soldier (buildings ignored:
# formations face the troops pressing them). Falls back to the given direction.
static func forward_toward_enemies(from: Vector2, enemies: Array, fallback: Vector2 = Vector2.RIGHT) -> Vector2:
	var best := INF
	var best_pos := Vector2.ZERO
	var found := false
	for enemy in enemies:
		if not is_instance_valid(enemy) or int(enemy.get("health")) <= 0:
			continue
		var distance: float = enemy.position.distance_to(from)
		if distance < best:
			best = distance
			best_pos = enemy.position
			found = true
	if not found:
		return fallback
	var direction: Vector2 = (best_pos - from).normalized()
	return direction if direction.length() >= 0.1 else fallback


# One row of `count` slots, centered on `anchor + forward * toward_enemy` and spread
# along the lateral axis. `toward_enemy > 0` places the row in front of the anchor.
static func row_slots(anchor: Vector2, forward: Vector2, count: int, toward_enemy: float, spacing: float = SLOT_SPACING) -> Array[Vector2]:
	var slots: Array[Vector2] = []
	if count <= 0:
		return slots
	var side := lateral(forward)
	var center := anchor + forward.normalized() * toward_enemy
	for index in range(count):
		var side_offset := (float(index) - float(count - 1) / 2.0) * spacing
		slots.append(center + side * side_offset)
	return slots


# Assign row slots to concrete units: units keep a stable left-to-right order
# (sorted by their current lateral projection) so the line does not cross itself.
static func spread_row(units: Array, anchor: Vector2, forward: Vector2, toward_enemy: float, spacing: float = SLOT_SPACING) -> Dictionary:
	var slots: Dictionary = {}
	var ordered: Array = []
	for unit in units:
		if is_instance_valid(unit):
			ordered.append(unit)
	if ordered.is_empty():
		return slots
	var side := lateral(forward)
	ordered.sort_custom(func(a, b):
		return float(a.position.dot(side)) < float(b.position.dot(side)))
	var positions := row_slots(anchor, forward, ordered.size(), toward_enemy, spacing)
	for index in range(ordered.size()):
		slots[ordered[index]] = positions[index]
	return slots


static func merge_slots(target: Dictionary, addition: Dictionary) -> void:
	for unit in addition:
		target[unit] = addition[unit]


# Split a unit list into [first_row, second_row] for double-rank layouts.
static func split_ranks(units: Array) -> Array:
	var ordered: Array = []
	for unit in units:
		if is_instance_valid(unit):
			ordered.append(unit)
	var first: Array = []
	var second: Array = []
	for index in range(ordered.size()):
		if index % 2 == 0:
			first.append(ordered[index])
		else:
			second.append(ordered[index])
	return [first, second]


# ------------------------------------------------------------ tactic layouts

# PDF tactic 7 — Unbreakable Phalanx: spearmen form the front rank facing the enemy,
# large shield bearers hold the second rank behind them.
static func phalanx_layout(spearmen: Array, shields: Array, enemies: Array) -> Dictionary:
	var slots: Dictionary = {}
	var members: Array = spearmen + shields
	if members.is_empty():
		return slots
	var anchor := centroid(members)
	var forward := forward_toward_enemies(anchor, enemies)
	merge_slots(slots, spread_row(spearmen, anchor, forward, ROW_DEPTH * 0.5))
	merge_slots(slots, spread_row(shields, anchor, forward, -ROW_DEPTH * 0.5))
	return slots


# PDF tactic 13 — Vanguard Perimeter Hold: three defensive ranks — shield bearers in
# front, spearmen in the middle, archers in the rear.
static func vanguard_layout(shields: Array, spearmen: Array, archers: Array, enemies: Array) -> Dictionary:
	var slots: Dictionary = {}
	var members: Array = shields + spearmen + archers
	if members.is_empty():
		return slots
	var anchor := centroid(members)
	var forward := forward_toward_enemies(anchor, enemies)
	merge_slots(slots, spread_row(shields, anchor, forward, ROW_DEPTH))
	merge_slots(slots, spread_row(spearmen, anchor, forward, 0.0))
	merge_slots(slots, spread_row(archers, anchor, forward, -ROW_DEPTH))
	return slots


# PDF tactic 8 — Tower Support Defense: spearmen and heavy infantry hold the line
# toward the enemy in front of the tower, archers split on both sides of the tower.
static func tower_support_layout(front_units: Array, archers: Array, enemies: Array, tower_pos: Vector2) -> Dictionary:
	var slots: Dictionary = {}
	var members: Array = front_units + archers
	if members.is_empty():
		return slots
	var forward := forward_toward_enemies(tower_pos, enemies)
	merge_slots(slots, spread_row(front_units, tower_pos, forward, ROW_DEPTH * 0.5))
	var archers_list: Array = []
	for unit in archers:
		if is_instance_valid(unit):
			archers_list.append(unit)
	var side := lateral(forward)
	for index in range(archers_list.size()):
		# Alternate left/right of the tower so the archers flank it like in the drawing.
		var side_sign := 1.0 if index % 2 == 0 else -1.0
		var rank := int(index / 2.0)
		var offset: Vector2 = side * side_sign * (SLOT_SPACING * 1.5 + float(rank) * SLOT_SPACING * 0.9)
		offset -= forward.normalized() * (ROW_DEPTH * 0.25)
		slots[archers_list[index]] = tower_pos + offset
	return slots


# PDF tactic 9 — Last Stand at the Gate: shield bearers lock the gate line itself,
# heavy infantry hold the second rank behind them.
static func last_stand_layout(shields: Array, infantry: Array, enemies: Array, gate_pos: Vector2) -> Dictionary:
	var slots: Dictionary = {}
	var members: Array = shields + infantry
	if members.is_empty():
		return slots
	var forward := forward_toward_enemies(gate_pos, enemies)
	merge_slots(slots, spread_row(shields, gate_pos, forward, ROW_DEPTH * 0.25))
	merge_slots(slots, spread_row(infantry, gate_pos, forward, -ROW_DEPTH))
	return slots


# PDF tactic 10 — Citadel Last Bastion: infantry and spearmen hold the front line
# toward the enemy, archers split on both sides of the keep.
static func citadel_layout(front_units: Array, archers: Array, enemies: Array, keep_pos: Vector2) -> Dictionary:
	var slots: Dictionary = {}
	var members: Array = front_units + archers
	if members.is_empty():
		return slots
	var forward := forward_toward_enemies(keep_pos, enemies)
	merge_slots(slots, spread_row(front_units, keep_pos, forward, ROW_DEPTH * 0.5))
	var side := lateral(forward)
	var archers_list: Array = []
	for unit in archers:
		if is_instance_valid(unit):
			archers_list.append(unit)
	for index in range(archers_list.size()):
		var side_sign := 1.0 if index % 2 == 0 else -1.0
		var rank := int(index / 2.0)
		var offset: Vector2 = side * side_sign * (SLOT_SPACING * 1.8 + float(rank) * SLOT_SPACING * 0.9)
		offset -= forward.normalized() * (ROW_DEPTH * 0.25)
		slots[archers_list[index]] = keep_pos + offset
	return slots


# PDF tactic 11 — Ambush Cover: the infantry ambush line waits at the front
# (forest edge side of the enemy), the archer line stands behind them.
static func ambush_layout(infantry: Array, archers: Array, enemies: Array, anchor: Vector2) -> Dictionary:
	var slots: Dictionary = {}
	var members: Array = infantry + archers
	if members.is_empty():
		return slots
	var forward := forward_toward_enemies(anchor, enemies)
	merge_slots(slots, spread_row(infantry, anchor, forward, ROW_DEPTH * 0.5))
	merge_slots(slots, spread_row(archers, anchor, forward, -ROW_DEPTH * 0.5))
	return slots


# PDF tactic 12 — Bait & Flank Hammer: the light cavalry hold a reserve position on
# the flank, one rank behind the bait line and shifted sideways, ready to strike.
static func bait_reserve_slot(cavalry: Array, bait_center: Vector2, forward: Vector2) -> Dictionary:
	var slots: Dictionary = {}
	var riders: Array = []
	for unit in cavalry:
		if is_instance_valid(unit):
			riders.append(unit)
	if riders.is_empty():
		return slots
	var side := lateral(forward)
	var flank_sign := -1.0  # the drawing holds the reserve on the left flank
	var riders_ordered: Array = riders.duplicate()
	riders_ordered.sort_custom(func(a, b):
		return float(a.position.dot(side)) < float(b.position.dot(side)))
	for index in range(riders_ordered.size()):
		var offset: Vector2 = side * flank_sign * (SLOT_SPACING * 1.8)
		offset -= forward.normalized() * (ROW_DEPTH * 1.5 + float(index) * SLOT_SPACING * 0.9)
		slots[riders_ordered[index]] = bait_center + offset
	return slots


# PDF tactic 4 — Breach & Storm: the siege engines press the breach point while the
# heavy infantry rank up behind them, ready to rush the gap.
static func breach_storm_layout(siege_units: Array, infantry: Array, breach_pos: Vector2) -> Dictionary:
	var slots: Dictionary = {}
	var foot: Array = []
	for unit in infantry:
		if is_instance_valid(unit):
			foot.append(unit)
	if foot.is_empty():
		return slots
	var forward := Vector2.RIGHT
	if not siege_units.is_empty():
		# The infantry face the breach, standing behind their siege engines.
		forward = (breach_pos - centroid(foot)).normalized()
		if forward.length() < 0.1:
			forward = Vector2.RIGHT
	else:
		forward = (breach_pos - centroid(foot)).normalized()
		if forward.length() < 0.1:
			forward = Vector2.RIGHT
	var rank_size := maxi(1, ceili(float(foot.size()) / 2.0))
	var first: Array = foot.slice(0, rank_size)
	var second: Array = foot.slice(rank_size, foot.size())
	merge_slots(slots, spread_row(first, breach_pos, forward, -ROW_DEPTH * 0.75))
	merge_slots(slots, spread_row(second, breach_pos, forward, -ROW_DEPTH * 1.6))
	return slots


# PDF tactic 14 — Fighting Retreat: the shield bearers form the covering line facing
# the enemy (rear guard), the archers line up at the retreat point behind them.
static func fighting_retreat_layout(archers: Array, shields: Array, archer_point: Vector2, forward: Vector2) -> Dictionary:
	var slots: Dictionary = {}
	if archers.is_empty() and shields.is_empty():
		return slots
	merge_slots(slots, spread_row(shields, centroid(shields), forward, 0.0))
	merge_slots(slots, spread_row(archers, archer_point, forward, 0.0))
	return slots


# PDF tactic 15 — Siege Escort: shield bearers form the front rank toward the target,
# spearmen flank the siege engine on both sides. Offsets are relative to the engine.
static func siege_escort_slots(shields: Array, spearmen: Array, forward: Vector2, ring: float = 95.0) -> Dictionary:
	var slots: Dictionary = {}
	var direction := forward.normalized()
	if direction.length() < 0.1:
		direction = Vector2.RIGHT
	var side := lateral(direction)
	var shields_list: Array = []
	for unit in shields:
		if is_instance_valid(unit):
			shields_list.append(unit)
	var spearmen_list: Array = []
	for unit in spearmen:
		if is_instance_valid(unit):
			spearmen_list.append(unit)
	shields_list.sort_custom(func(a, b):
		return float(a.position.dot(side)) < float(b.position.dot(side)))
	spearmen_list.sort_custom(func(a, b):
		return float(a.position.dot(side)) < float(b.position.dot(side)))
	for index in range(shields_list.size()):
		var side_offset := (float(index) - float(shields_list.size() - 1) / 2.0) * SLOT_SPACING
		slots[shields_list[index]] = direction * ring * 0.85 + side * side_offset
	for index in range(spearmen_list.size()):
		var side_sign := 1.0 if index % 2 == 0 else -1.0
		var rank := int(index / 2.0)
		var offset: Vector2 = side * side_sign * (ring * 0.9 + float(rank) * SLOT_SPACING * 0.7)
		offset -= direction * (ring * 0.2)
		slots[spearmen_list[index]] = offset
	return slots


# PDF tactic 16 — Double-Front Pressure: each front keeps its own internal shape —
# infantry fronts rank up (melee toward the enemy, ranged behind), cavalry fronts
# ride abreast.
static func double_front_layout(front_units: Array, enemies: Array) -> Dictionary:
	var slots: Dictionary = {}
	if front_units.is_empty():
		return slots
	var melee: Array = []
	var ranged: Array = []
	var cavalry: Array = []
	for unit in front_units:
		if not is_instance_valid(unit):
			continue
		var id := unit_id(unit)
		if CAVALRY_IDS.has(id):
			cavalry.append(unit)
		elif RANGED_IDS.has(id):
			ranged.append(unit)
		elif MELEE_INFANTRY_IDS.has(id):
			melee.append(unit)
	var anchor := centroid(front_units)
	var forward := forward_toward_enemies(anchor, enemies)
	if not cavalry.is_empty() and melee.is_empty() and ranged.is_empty():
		merge_slots(slots, spread_row(cavalry, anchor, forward, 0.0))
		return slots
	merge_slots(slots, spread_row(melee, anchor, forward, ROW_DEPTH * 0.5))
	merge_slots(slots, spread_row(ranged, anchor, forward, -ROW_DEPTH * 0.5))
	merge_slots(slots, spread_row(cavalry, anchor + lateral(forward) * SLOT_SPACING * 2.2, forward, ROW_DEPTH))
	return slots


# ------------------------------------------------- cavalry move-order ranks
# PDF tactic 5 — Deep Raid: light cavalry ride in one abreast row.
# PDF tactic 6 — Heavy Lancers Charge: heavy cavalry ride in two ranks.
# Applies only to a pure cavalry selection (2+ riders of one kind); anything else
# keeps the default move distribution.

static func cavalry_move_rows(selected_units: Array, target: Vector2) -> Dictionary:
	var riders: Array = []
	var light := 0
	var heavy := 0
	for unit in selected_units:
		if not is_instance_valid(unit) or int(unit.get("team")) != 0 or int(unit.get("health")) <= 0:
			return {}
		var id := unit_id(unit)
		if not CAVALRY_IDS.has(id):
			return {}
		riders.append(unit)
		if id == "light_cavalry":
			light += 1
		else:
			heavy += 1
	if riders.size() < 2 or (light > 0 and heavy > 0):
		return {}
	var anchor := centroid(riders)
	var forward := (target - anchor).normalized()
	if forward.length() < 0.1:
		forward = Vector2.RIGHT
	var slots: Dictionary = {}
	if light > 0:
		# Deep Raid drawing: the wing rides side by side.
		merge_slots(slots, spread_row(riders, target, forward, 0.0))
	else:
		# Heavy Lancers drawing: a leading rank and a second rank right behind it.
		var ranks := split_ranks(riders)
		var first: Array = ranks[0]
		var second: Array = ranks[1]
		merge_slots(slots, spread_row(first, target, forward, 0.0))
		if not second.is_empty():
			merge_slots(slots, spread_row(second, target, forward, -ROW_DEPTH))
	return slots

# ------------------------------------------------- defend zone square layout
# The Defend Position army command: every surviving defender gets one slot of a
# neat, evenly spaced, square-like block centered on the defensive zone.
#
# Shape rule: cols = ceil(sqrt(n)) keeps the block as square as possible, so the
# layout adapts to casualties without any caller-side tuning:
#   16 units -> 4x4, 12 -> 4x3, 8 -> 3+3+2, 4 -> 2x2, 1 -> a single center slot.
# Partial trailing rows are centered so the block stays symmetric, the spacing
# shrinks automatically when a huge army would poke outside the square zone,
# and the assignment order (sorted by position, then x) is fully deterministic:
# no RNG, so the deterministic bot-vs-bot fingerprint can never drift.
static func square_defense_slots(units: Array, center: Vector2, half: float) -> Dictionary:
	var slots: Dictionary = {}
	var list: Array = []
	for unit in units:
		if is_instance_valid(unit):
			list.append(unit)
	if list.is_empty():
		return slots
	var count := list.size()
	var cols := maxi(1, ceili(sqrt(float(count))))
	var rows := maxi(1, ceili(float(count) / float(cols)))
	var margin := 30.0
	var spacing := SLOT_SPACING
	if cols > 1:
		spacing = minf(spacing, 2.0 * maxf(1.0, half - margin) / float(cols - 1))
	if rows > 1:
		spacing = minf(spacing, 2.0 * maxf(1.0, half - margin) / float(rows - 1))
	list.sort_custom(func(a, b):
		if abs(float(a.position.y) - float(b.position.y)) > 0.001:
			return float(a.position.y) < float(b.position.y)
		return float(a.position.x) < float(b.position.x))
	var index := 0
	for row in range(rows):
		var filled := mini(cols, count - index)
		var y := center.y + (float(row) - float(rows - 1) / 2.0) * spacing
		for col in range(filled):
			var x := center.x + (float(col) - float(filled - 1) / 2.0) * spacing
			slots[list[index]] = Vector2(x, y)
			index += 1
		if index >= count:
			break
	return slots


# ------------------------------------------------- protect building guard ring
# The Protect Building army command: the guards are distributed around the
# protected building's FOUR SIDES (north, south, east, west), standing on a
# square ring just outside the footprint but well inside the defensive zone.
#
# Distribution rule (deterministic, no RNG):
#   8 units -> 2 per side, 4 units -> 1 per side, fewer than 4 -> spread over
#   the available sides in a fixed north/south/east/west order (1 unit holds
#   the north face, 2 add the south face, 3 add the east face). Casualties
#   simply recompute this with the survivor count, so no empty permanent
#   positions and no overlap can appear.
# The perpendicular spacing shrinks automatically when a huge guard force
# would poke outside the zone, exactly like square_defense_slots does. The
# assignment order (sorted by position, then x) is fully deterministic, so
# the bot-vs-bot fingerprint can never drift.
static func building_guard_slots(units: Array, center: Vector2, half: float, building_half: float) -> Dictionary:
	var slots: Dictionary = {}
	var list: Array = []
	for unit in units:
		if is_instance_valid(unit):
			list.append(unit)
	if list.is_empty():
		return slots
	var count := list.size()
	var per_side := maxi(1, ceili(float(count) / 4.0))
	# Ring rule (mirrored by game.gd protect_zone_half_for): push the ring
	# out far enough that corner-adjacent slots of PERPENDICULAR sides keep
	# a >=30 px gap: the closest cross-side pair is (ring - spread)*sqrt(2)
	# apart, so ring >= spread + 44 guarantees ~62 px even at full spacing.
	var base_spread := float(per_side - 1) * SLOT_SPACING * 0.5
	var ring := maxf(building_half + 40.0, base_spread + 44.0)
	var spacing := SLOT_SPACING
	if per_side > 1:
		# Both the slot line and its endpoints must stay inside the
		# zone: half-extent available for the row = half - inset - ring.
		spacing = minf(spacing, 2.0 * maxf(1.0, half - 26.0 - ring) / float(per_side - 1))
	list.sort_custom(func(a, b):
		if abs(float(a.position.y) - float(b.position.y)) > 0.001:
			return float(a.position.y) < float(b.position.y)
		return float(a.position.x) < float(b.position.x))
	var side_directions: Array = [Vector2(0, -1), Vector2(0, 1), Vector2(1, 0), Vector2(-1, 0)]
	var side_laterals: Array = [Vector2(1, 0), Vector2(1, 0), Vector2(0, 1), Vector2(0, 1)]
	var index := 0
	for side in range(4):
		var assigned := mini(per_side, count - index)
		for k in range(assigned):
			var offset := (float(k) - float(assigned - 1) / 2.0) * spacing
			slots[list[index]] = center + side_directions[side] * ring + side_laterals[side] * offset
			index += 1
		if index >= count:
			break
	return slots
