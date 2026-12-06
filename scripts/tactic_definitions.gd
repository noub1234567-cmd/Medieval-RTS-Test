class_name TacticDefinitions
extends RefCounted

# Source-of-truth data for the 16 tactics in the revised design reference.
# This registry describes requirements and rewards only. Trigger detection,
# battlefield state changes, UI, and General mastery are implemented separately.

const TACTICS: Dictionary = {
	"shielded_advance": {
		"number": 1,
		"name": "Shielded Advance",
		"type": "offensive",
		"required_groups": [
			{"any_unit_ids": ["large_shield_bearer"], "minimum_total": 2},
			{"any_unit_ids": ["archer", "crossbowman"], "minimum_total": 2}
		],
		"trigger": "shield_wall_active_archers_behind_shields_advancing_toward_target",
		"duration": 10.0,
		"immediate_effects": [
			{"scope": "archers_behind_shields", "effect": "projectile_damage_taken_multiplier", "value": 0.35},
			{"scope": "participating_ranged_units", "effect": "attack_speed_percent", "value": 0.15}
		],
		"general_id": "ironclad_vanguard",
		"general_bonus": [
			{"scope": "general_owned_large_shield_bearers", "effect": "max_health_percent", "value": 0.15, "permanent": true},
			{"scope": "general_owned_large_shield_bearers_while_shield_raised", "effect": "move_speed_percent", "value": 0.10, "permanent": true}
		]
	},
	"pincer_flank": {
		"number": 2,
		"name": "Pincer Flank",
		"type": "offensive",
		"required_groups": [
			{"group_id": "infantry_center", "any_role_ids": ["light_infantry", "heavy_infantry", "spearman"], "minimum_total": 2},
			{"group_id": "left_cavalry_wing", "shared_pool_id": "pincer_cavalry", "any_role_ids": ["light_cavalry", "heavy_cavalry"], "minimum_total": 2},
			{"group_id": "right_cavalry_wing", "shared_pool_id": "pincer_cavalry", "any_role_ids": ["light_cavalry", "heavy_cavalry"], "minimum_total": 2}
		],
		"trigger": "at_least_two_center_infantry_units_engage_one_enemy_then_at_least_two_cavalry_from_each_wing_hit_that_same_enemy_from_flank_or_rear_within_4_seconds",
		"trigger_window": 4.0,
		"duration": 8.0,
		"immediate_effects": [
			{"scope": "cavalry_first_attack", "effect": "first_attack_damage_percent", "value": 0.35},
			{"scope": "surrounded_enemy_units", "effect": "armor_reduction_percent", "value": 0.15}
		],
		"general_id": "fox_of_war",
		"general_bonus": [
			{"scope": "general_army_flank_or_rear_attacks", "effect": "attack_damage_percent", "value": 0.12, "permanent": true}
		]
	},
	"volley_focus": {
		"number": 3,
		"name": "Volley Focus",
		"type": "offensive",
		"required_groups": [
			{"any_unit_ids": ["archer", "crossbowman"], "minimum_total": 6}
		],
		"trigger": "ranged_units_form_close_line_and_fire_at_same_target_or_area_without_moving",
		"duration": 8.0,
		"immediate_effects": [
			{"scope": "participating_ranged_units", "effect": "attack_range_percent", "value": 0.10},
			{"scope": "participating_ranged_units_vs_unarmored", "effect": "attack_damage_percent", "value": 0.25}
		],
		"general_id": "shadow_archer",
		"general_bonus": [
			{"scope": "general_owned_archers_and_crossbowmen", "effect": "armor_piercing_percent", "value": 0.15, "permanent": true}
		]
	},
	"breach_and_storm": {
		"number": 4,
		"name": "Breach & Storm",
		"type": "offensive",
		"required_groups": [
			{"any_unit_ids": ["battering_ram", "catapult"]},
			{"any_unit_ids": ["heavy_infantry"]}
		],
		"trigger": "siege_unit_destroys_enemy_gate_or_wall_segment_with_infantry_nearby_ready_to_advance",
		"duration": 8.0,
		"immediate_effects": [
			{"scope": "participating_infantry", "effect": "move_speed_percent", "value": 0.25},
			{"scope": "participating_infantry_vs_internal_buildings", "effect": "building_damage_percent", "value": 0.20}
		],
		"general_id": "siege_architect",
		"general_bonus": [
			{"scope": "general_owned_siege_and_escorting_infantry", "effect": "building_damage_percent", "value": 0.20, "permanent": true}
		]
	},
	"deep_raid": {
		"number": 5,
		"name": "Deep Raid",
		"type": "offensive",
		"required_groups": [
			{"any_unit_ids": ["light_cavalry"], "minimum_total": 3}
		],
		"trigger": "light_cavalry_attacks_isolated_enemy_targets_away_from_main_enemy_army",
		"duration": 10.0,
		"immediate_effects": [
			{"scope": "participating_light_cavalry", "effect": "move_speed_percent", "value": 0.20}
		],
		"general_id": "storm_marshal",
		"general_bonus": [
			{"scope": "general_owned_cavalry", "effect": "move_speed_percent", "value": 0.12, "permanent": true},
			{"scope": "general_owned_cavalry_vs_tower_arrows", "effect": "tower_arrow_evasion_percent", "value": 0.10, "permanent": true}
		]
	},
	"heavy_lancers_charge": {
		"number": 6,
		"name": "Heavy Lancers Charge",
		"type": "offensive",
		"required_groups": [
			{"any_unit_ids": ["heavy_cavalry"]}
		],
		"trigger": "heavy_cavalry_moves_continuously_in_straight_line_and_collides_with_enemy",
		"duration": 6.0,
		"secondary_effect_duration": 3.0,
		"immediate_effects": [
			{"scope": "first_collision", "effect": "collision_damage_percent", "value": 0.40},
			{"scope": "collided_enemy_units", "effect": "move_speed_reduction_percent", "value": 0.20, "duration": 3.0}
		],
		"general_id": "storm_marshal",
		"general_bonus": [
			{"scope": "general_owned_cavalry_vs_unarmored_infantry_and_archers", "effect": "attack_damage_percent", "value": 0.15, "permanent": true}
		]
	},
	"unbreakable_phalanx": {
		"number": 7,
		"name": "Unbreakable Phalanx",
		"type": "defensive",
		"required_groups": [
			{"any_unit_ids": ["spearman"]},
			{"any_unit_ids": ["large_shield_bearer"]}
		],
		"trigger": "anti_cavalry_brace_command_activated_before_enemy_cavalry_arrives",
		"duration": 10.0,
		"immediate_effects": [
			{"scope": "enemy_cavalry_charge", "effect": "charge_bonus_cancelled", "value": true},
			{"scope": "participating_spearmen_vs_cavalry", "effect": "attack_damage_percent", "value": 0.50}
		],
		"general_id": "phalanx_warden",
		"general_bonus": [
			{"scope": "general_owned_spearmen_vs_cavalry", "effect": "attack_damage_percent", "value": 0.20, "permanent": true},
			{"scope": "general_owned_spearmen", "effect": "armor_percent", "value": 0.10, "permanent": true}
		]
	},
	"tower_support_defense": {
		"number": 8,
		"name": "Tower Support Defense",
		"type": "defensive",
		"required_groups": [
			{"any_unit_ids": ["spearman"]},
			{"any_unit_ids": ["archer", "heavy_infantry"]}
		],
		"trigger": "defensive_engagement_with_enemy_army_inside_friendly_guard_tower_attack_range",
		"duration": 10.0,
		"immediate_effects": [
			{"scope": "defending_units_in_tower_coverage", "effect": "damage_reduction", "value": 0.15},
			{"scope": "defending_units_in_tower_coverage", "effect": "attack_speed_percent", "value": 0.10}
		],
		"general_id": "phalanx_warden",
		"general_bonus": [
			{"scope": "general_owned_military_units_near_friendly_defensive_building", "effect": "damage_reduction", "value": 0.15, "permanent": true}
		]
	},
	"last_stand_at_the_gate": {
		"number": 9,
		"name": "Last Stand at the Gate",
		"type": "defensive",
		"required_groups": [
			{"any_unit_ids": ["heavy_infantry"]},
			{"any_unit_ids": ["large_shield_bearer"]}
		],
		"trigger": "defensive_combat_at_gate_below_40_percent_health_or_base_entrance_to_stop_enemy_breach",
		"duration": 10.0,
		"immediate_effects": [
			{"scope": "defending_infantry", "effect": "attack_speed_percent", "value": 0.30},
			{"scope": "defending_infantry_and_shield_bearers", "effect": "damage_reduction", "value": 0.20}
		],
		"general_id": "citadel_defender",
		"general_bonus": [
			{"scope": "general_and_owned_infantry_and_shield_bearers", "effect": "armor_percent", "value": 0.20, "permanent": true}
		]
	},
	"citadel_last_bastion": {
		"number": 10,
		"name": "Citadel Last Bastion",
		"type": "defensive",
		"required_groups": [
			{"any_unit_ids": ["spearman"]},
			{"any_unit_ids": ["archer"]},
			{"any_unit_ids": ["heavy_infantry"]}
		],
		"trigger": "military_units_engage_enemy_army_inside_castle_keep_perimeter_to_defend_direct_attack_on_center",
		"duration": 12.0,
		"immediate_effects": [
			{"scope": "participating_archers", "effect": "attack_speed_percent", "value": 0.25},
			{"scope": "participating_infantry_and_spearmen", "effect": "temporary_shield_points_percent", "value": 0.20}
		],
		"general_id": "citadel_defender",
		"general_bonus": [
			{"scope": "general_owned_military_units_inside_main_base", "effect": "attack_damage_percent", "value": 0.15, "permanent": true},
			{"scope": "general_owned_military_units_inside_main_base", "effect": "defense_percent", "value": 0.15, "permanent": true}
		]
	},
	"ambush_cover": {
		"number": 11,
		"name": "Ambush Cover",
		"type": "defensive_tactical",
		"required_groups": [
			{"any_unit_ids": ["archer"]},
			{"any_unit_ids": ["light_infantry", "heavy_infantry"]}
		],
		"trigger": "units_remain_stationary_near_forest_edge_or_high_ground_for_5_seconds_then_ambush_approaching_enemy",
		"trigger_window": 5.0,
		"duration": 6.0,
		"immediate_effects": [
			{"scope": "first_strike_from_hidden_units", "effect": "critical_damage_percent", "value": 0.45},
			{"scope": "ambushing_units", "effect": "revealed_to_enemy_at_attack_moment_only", "value": true}
		],
		"general_id": "shadow_archer",
		"general_bonus": [
			{"scope": "general_owned_units_ambush_setup", "effect": "ambush_setup_time_seconds", "value": 2.0, "permanent": true},
			{"scope": "general_owned_units", "effect": "critical_damage_percent", "value": 0.10, "permanent": true}
		]
	},
	"bait_and_flank_hammer": {
		"number": 12,
		"name": "Bait & Flank Hammer",
		"type": "mixed",
		"required_groups": [
			{"any_unit_ids": ["large_shield_bearer"]},
			{"any_unit_ids": ["light_infantry", "heavy_infantry", "spearman"]},
			{"any_unit_ids": ["light_cavalry"]}
		],
		"trigger": "shield_bearers_make_short_tactical_retreat_to_draw_enemy_then_light_cavalry_attacks_flank_within_5_seconds",
		"trigger_window": 5.0,
		"duration": 8.0,
		"immediate_effects": [
			{"scope": "participating_infantry_and_shield_bearers", "effect": "attack_damage_percent", "value": 0.20},
			{"scope": "participating_light_cavalry", "effect": "move_speed_percent", "value": 0.25}
		],
		"general_id": "fox_of_war",
		"general_bonus": [
			{"scope": "general_commanded_battalion", "effect": "automatic_formation_cooldown_reduction_percent", "value": 0.20, "permanent": true}
		]
	},
	"vanguard_perimeter_hold": {
		"number": 13,
		"name": "Vanguard Perimeter Hold",
		"type": "mixed",
		"required_groups": [
			{"any_unit_ids": ["large_shield_bearer"]},
			{"any_unit_ids": ["spearman"]},
			{"any_unit_ids": ["archer"]}
		],
		"trigger": "hold_strategic_mid_map_point_in_defensive_formation_under_combat_for_12_seconds",
		"trigger_window": 12.0,
		"duration": 10.0,
		"immediate_effects": [
			{"scope": "all_battalion_units_in_area", "effect": "damage_reduction", "value": 0.20},
			{"scope": "all_battalion_units_in_area", "effect": "gradual_health_regeneration", "value": "slow"}
		],
		"general_id": "ironclad_vanguard",
		"general_bonus": [
			{"scope": "general_commanded_battalion_while_holding_or_fighting_at_contested_points", "effect": "damage_reduction", "value": 0.15, "permanent": true}
		]
	},
	"fighting_retreat": {
		"number": 14,
		"name": "Fighting Retreat",
		"type": "mixed",
		"required_groups": [
			{"any_unit_ids": ["archer"]},
			{"any_unit_ids": ["large_shield_bearer"]}
		],
		"trigger": "ordered_retreat_during_combat_with_archers_retreating_first_and_shield_bearers_covering_rear",
		"duration": 8.0,
		"immediate_effects": [
			{"scope": "participating_archers", "effect": "retreat_move_speed_percent", "value": 0.30},
			{"scope": "rear_guard_shield_bearers", "effect": "armor_percent", "value": 0.35}
		],
		"general_id": "grand_strategist",
		"general_bonus": [
			{"scope": "general_commanded_battalion_out_of_combat", "effect": "health_regeneration_rate_percent", "value": 0.50, "permanent": true}
		]
	},
	"siege_escort": {
		"number": 15,
		"name": "Siege Escort",
		"type": "mixed",
		"required_groups": [
			{"any_unit_ids": ["battering_ram", "catapult"]},
			{"any_unit_ids": ["spearman"]},
			{"any_unit_ids": ["large_shield_bearer"]}
		],
		"trigger": "siege_formation_command_active_with_shield_bearers_and_spearmen_around_siege_unit_advancing_toward_enemy_target",
		"duration": 10.0,
		"immediate_effects": [
			{"scope": "participating_siege_unit", "effect": "move_speed_percent", "value": 0.15},
			{"scope": "participating_siege_unit_vs_infantry_and_cavalry", "effect": "damage_reduction", "value": 0.25}
		],
		"general_id": "siege_architect",
		"general_bonus": [
			{"scope": "general_owned_siege_units", "effect": "max_health_percent", "value": 0.25, "permanent": true},
			{"scope": "general_owned_siege_units", "effect": "armor_percent", "value": 0.25, "permanent": true}
		]
	},
	"double_front_pressure": {
		"number": 16,
		"name": "Double-Front Pressure",
		"type": "mixed",
		"required_groups": [
			{"any_unit_ids": ["light_infantry", "heavy_infantry", "spearman", "archer", "crossbowman"]},
			{"any_unit_ids": ["light_cavalry", "heavy_cavalry"]}
		],
		"trigger": "two_separate_friendly_military_groups_engage_at_two_distant_map_positions_simultaneously",
		"duration": 10.0,
		"immediate_effects": [
			{"scope": "both_participating_groups", "effect": "move_speed_percent", "value": 0.15},
			{"scope": "both_participating_groups", "effect": "attack_speed_percent", "value": 0.15}
		],
		"general_id": "grand_strategist",
		"general_bonus": [
			{"scope": "general_and_all_general_owned_military_units", "effect": "move_speed_percent", "value": 0.10, "permanent": true},
			{"scope": "general_and_all_general_owned_military_units", "effect": "attack_speed_percent", "value": 0.10, "permanent": true}
		]
	}
}


static func get_all() -> Dictionary:
	return TACTICS.duplicate(true)


static func get_definition(tactic_id: String) -> Dictionary:
	if not TACTICS.has(tactic_id):
		return {}
	return TACTICS[tactic_id].duplicate(true)


static func get_ids_in_order() -> Array[String]:
	var ids: Array[String] = []
	for tactic_id in TACTICS:
		ids.append(str(tactic_id))
	ids.sort_custom(func(a: String, b: String) -> bool:
		return int(TACTICS[a]["number"]) < int(TACTICS[b]["number"])
	)
	return ids


static func get_count() -> int:
	return TACTICS.size()
