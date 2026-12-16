# Restored baseline: pre-placement-toggle behavior.
extends Node2D

const LandmarkScript := preload("res://scripts/landmark.gd")
const GRID := Vector2i(120, 120)
# E2 (phase 17): the battlefield grew to three times each axis (nine times the
# area). Every system that places things by grid cell (bases, walls, traps,
# deposits, formations) keeps its original coordinates - they all stay valid -
# while the NEW outer ring carries the extra deposits, terrain features and
# landmarks. Camera, minimap and fog all read GRID dynamically, so they scale
# on their own.
const LEGACY_MAP_GRID := Vector2i(40, 40)
const TILE_W := 64.0
const TILE_H := 32.0
const UnitScene := preload("res://scenes/unit.tscn")
# E1 (phase 18): unit.gd assigns deterministic gameplay identity from a
# static spawn counter (obstacle-slide parity, scatter angles). The counter
# must restart with every match, or the second match created in one process
# runs with shifted identities and silently diverges from the first.
const UnitGdScript := preload("res://scripts/unit.gd")
# Multiplayer foundation: static hook-path config (see scripts/net/).
const NetGlobalsScript := preload("res://scripts/net/net_globals.gd")
# E9 (phase 20): live battle-flow interface - the army-balance bar and the
# wing-collapse / volley-status alert layer on top of AlertCenter.
const PowerBarScript := preload("res://scripts/power_bar.gd")
const BattleFlowScript := preload("res://scripts/battle_flow_monitor.gd")
var battle_flow:Variant=null
var power_bar:Control=null
var power_bar_clock:=0.0
const EnemyAIScript := preload("res://scripts/enemy_ai.gd")
const FogScript := preload("res://scripts/fog_of_war.gd")
const MinimapScript := preload("res://scripts/minimap.gd")
const OverlayScene := preload("res://scenes/selection_overlay.tscn")
const BuildingScript := preload("res://scripts/building.gd")
const TerrainChunkScript := preload("res://scripts/terrain_chunk.gd")
const GeneralManagerScript := preload("res://scripts/general_manager.gd")
const TacticManagerScript := preload("res://scripts/tactic_manager.gd")
const GeneralLeadershipScript := preload("res://scripts/general_leadership.gd")
const BreachStormScript := preload("res://scripts/breach_storm.gd")
const DeepRaidScript := preload("res://scripts/deep_raid.gd")
const HeavyLancersScript := preload("res://scripts/heavy_lancers.gd")
const PhalanxScript := preload("res://scripts/unbreakable_phalanx.gd")
const TowerSupportScript := preload("res://scripts/tower_support.gd")
const LastStandScript := preload("res://scripts/last_stand.gd")
const CitadelBastionScript := preload("res://scripts/citadel_bastion.gd")
const AmbushCoverScript := preload("res://scripts/ambush_cover.gd")
const BaitFlankScript := preload("res://scripts/bait_flank_hammer.gd")
const VanguardHoldScript := preload("res://scripts/vanguard_perimeter_hold.gd")
const FightingRetreatScript := preload("res://scripts/fighting_retreat.gd")
const EnemyOrdersScript := preload("res://scripts/enemy_orders.gd")
const SiegeEscortScript := preload("res://scripts/siege_escort.gd")
const DoubleFrontScript := preload("res://scripts/double_front_pressure.gd")
const TacticDefinitionsScript := preload("res://scripts/tactic_definitions.gd")
const ShieldedAdvanceFormationScript := preload("res://scripts/shielded_advance_formation.gd")
const PincerFlankFormationScript := preload("res://scripts/pincer_flank_formation.gd")
const PincerFlankMonitorScript := preload("res://scripts/pincer_flank_monitor.gd")
const PincerAttackAreaScript := preload("res://scripts/pincer_attack_area.gd")
const PincerAttackAreaOverlayScript := preload("res://scripts/pincer_attack_area_overlay.gd")
const VolleyFocusFormationScript := preload("res://scripts/volley_focus_formation.gd")
const VolleyFocusOverlayScript := preload("res://scripts/volley_focus_area_overlay.gd")
const DefendZoneOverlayScript := preload("res://scripts/defend_zone_overlay.gd")
const PatrolRouteOverlayScript := preload("res://scripts/patrol_route_overlay.gd")
const UnitScript := preload("res://scripts/unit.gd")
const ProjectileScript := preload("res://scripts/projectile.gd")
const TacticRequirementValidatorScript := preload("res://scripts/tactic_requirement_validator.gd")
const FormationLayoutsScript := preload("res://scripts/formation_layouts.gd")
const GENERAL_DATA_PATHS: Array[String] = [
        "res://resources/generals/ironclad_vanguard.tres",
        "res://resources/generals/storm_marshal.tres",
        "res://resources/generals/shadow_archer.tres",
        "res://resources/generals/siege_architect.tres",
        "res://resources/generals/phalanx_warden.tres",
        "res://resources/generals/fox_of_war.tres",
        "res://resources/generals/grand_strategist.tres",
        "res://resources/generals/citadel_defender.tres"
]
const TERRAIN_CHUNK_SIZE := 8

var units: Array[Node2D] = []
var general_manager = GeneralManagerScript.new()
# The AI owns its own general pool so both sides can recruit the same 8 generals.
var enemy_general_manager = GeneralManagerScript.new()
var tactic_manager = TacticManagerScript.new()
# Phase 14: the general <-> tactic link made real. tactic_manager notifies this
# manager on every successful start; the owning general (recruited + alive)
# then LEADS the formation and his general_bonus applies until the tactic ends
# or he falls. Linked data: TacticDefinitions.general_id (authority) cross-
# checked against every GeneralData.tactic_ids at startup.
var general_leadership = GeneralLeadershipScript.new()
var breach_storm = BreachStormScript.new()
var deep_raid = DeepRaidScript.new()
var heavy_lancers = HeavyLancersScript.new()
var enemy_lancers = make_enemy_lancers()
var phalanx_button:Button=null
var phalanx_units:Array=[]
var tower_support = TowerSupportScript.new()
var tower_support_timer:=0.0
var last_stand = LastStandScript.new()
var last_stand_timer:=0.0
var citadel_bastion = CitadelBastionScript.new()
var citadel_bastion_timer:=0.0
var deep_raid_check_timer:=0.0
var ambush_cover = AmbushCoverScript.new()
var ambush_check_timer:=0.0
var ambush_first_strike:Dictionary={}
var bait_flank = BaitFlankScript.new()
var pending_bait_flank:Dictionary={}
var vanguard_hold = VanguardHoldScript.new()
var vanguard_hold_progress:=0.0
var vanguard_regen_timer:=0.0
var vanguard_hold_units:Array=[]
var fighting_retreat_shields:Array=[]
var siege_escort = SiegeEscortScript.new()
var siege_escort_unit:Node2D=null
var siege_escort_slots:Dictionary={}
var siege_escort_last_pos:=Vector2.ZERO
var siege_escort_follow_timer:=0.0
var double_front_pressure = DoubleFrontScript.new()
var double_front_check_timer:=0.0
var fighting_retreat_button:Button=null
var siege_escort_button:Button=null
var pathfinding_queue:Array[Node2D]=[]
var pathfinding_budget:=2
var selected: Array[Node2D] = []
var selected_building:Node2D=null
var shield_wall_button:Button=null
var shielded_advance_button:Button=null
var add_selection_mode_button:Button=null
var add_selection_mode:=false
var shielded_advance_target_mode:=false
var _pending_shielded_advance_by_team:Dictionary={}
var pending_shielded_advance:Dictionary:
        get:
                if not _pending_shielded_advance_by_team.has(_tactical_team):
                        _pending_shielded_advance_by_team[_tactical_team]={}
                return _pending_shielded_advance_by_team[_tactical_team]
        set(value):
                _pending_shielded_advance_by_team[_tactical_team]=value
var next_formation_group_id:=1
# tactic_id -> units arranged into a tactic formation; discipline is released when the tactic ends.
var arranged_tactic_units:Dictionary={}
# M4: unit -> {"slot": Vector2, "group": int}. Filled by unit.move_to_formation
# (every formation path goes through it: tactic arranging, pincer, shielded
# advance, enemy orders) so the periodic maintenance can re-issue slot marches
# for soldiers that were dragged out of their rank and never restored.
var formation_slot_book:Dictionary={}
var formation_maintenance_timer:=0.0
# --- FIX 3 / FIX 4: per-team tactical and wall-batch state ----------------
# The legacy single-copy tactical states below become team-keyed VIEWS over
# per-team storage: `_tactical_team` selects which team's state the legacy
# names expose. Outside the scopes listed here it stays pinned to
# `local_player_team`, so offline PvE behavior is byte-identical:
#  * every command ISSUE runs under the acting team's context (the local
#    player's team, or the validated remote team inside
#    mp_begin_command_context / mp_run_wall_op),
#  * every per-frame processor loops the teams that hold state and sets the
#    context per iteration,
#  * every unit-driven detach/notify/release derives the context from the
#    unit's own team,
#  * HUD refresh / overlay functions pin the context to the LOCAL player's
#    team, so one team's command can never repaint the other team's HUD.
var _tactical_team:int=0

func _set_tactical_team(team:int)->void:
        _tactical_team=team if team in [0,1] else 0

# Team-aware read for unit-side logic: a marching patroller must follow ITS
# OWN team's shared march progress, never whichever team the frame context
# currently points at.
func patrol_state_for_unit(unit_team:int)->Dictionary:
        var state:Variant=_active_patrol_by_team.get(unit_team,{})
        return state if state is Dictionary else {}

# Save/Load reset: wall batches are per-team state, so a world reset clears
# BOTH teams' batches and every per-team batch counter.
func clear_wall_batches()->void:
        for team in [0,1]:
                _wall_batch_by_team[team]=_new_node2d_array()
                _wall_batch_workers_by_team[team]=_new_node2d_array()
                _wall_batch_index_by_team[team]=0
                _wall_batch_stall_by_team[team]={}
                _wall_batch_released_by_team[team]={}
                _wall_batch_wait_by_team[team]=false

func _new_node2d_array()->Array[Node2D]:
        var arr:Array[Node2D]=[]
        return arr

var shielded_advance_enabled:=false
var _active_shielded_formation_by_team:Dictionary={}
var active_shielded_formation:Dictionary:
        get:
                if not _active_shielded_formation_by_team.has(_tactical_team):
                        _active_shielded_formation_by_team[_tactical_team]={}
                return _active_shielded_formation_by_team[_tactical_team]
        set(value):
                _active_shielded_formation_by_team[_tactical_team]=value
var active_shield_units:Array[Node2D]=[]
var pincer_flank_button:Button=null
var pincer_attack_area_button:Button=null
var pincer_area_target_mode:=false
var pincer_area_center:=Vector2.ZERO
var pincer_area_visible:=false
var pincer_area_overlay:Node2D=null
var pincer_area_targets:Array[Node2D]=[]
var pincer_area_target_index:=0
var volley_focus_button:Button=null
var volley_focus_target_mode:=false
var volley_focus_center:=Vector2.ZERO
var volley_focus_visible:=false
var volley_focus_overlay:Node2D=null
var _pending_volley_focus_by_team:Dictionary={}
var pending_volley_focus:Dictionary:
        get:
                if not _pending_volley_focus_by_team.has(_tactical_team):
                        _pending_volley_focus_by_team[_tactical_team]={}
                return _pending_volley_focus_by_team[_tactical_team]
        set(value):
                _pending_volley_focus_by_team[_tactical_team]=value
const VOLLEY_FOCUS_RADIUS:=220.0
const PINCER_AREA_RADIUS:=220.0
const VOLLEY_FOCUS_MIN_UNITS:=6
const VOLLEY_FOCUS_RING_MARGIN:=42.0
# Volley Focus sustains fire: after the first synchronized volley the formation
# keeps shooting every enemy within weapon range until the range is clear. It
# dissolves early only when fewer than 6 soldiers remain (the formation
# minimum). The idle window releases the formation once nothing is shootable,
# and the hard cap is a safety net against pathological immortal targets.
const VOLLEY_SUSTAIN_IDLE_SECONDS:=4.0
const VOLLEY_SUSTAIN_MAX_SECONDS:=90.0
const VOLLEY_SUSTAIN_EFFECT_REFRESH:=7.0
# Defend Position (player army command): a visible square zone on the ground;
# the selected soldiers form a balanced square block inside it, engage enemies
# that enter the zone automatically, fight only within its boundary and
# reorganize into a fresh square after every fight. Reuses the shared
# formation math (FormationLayoutsScript), the move_to_formation discipline
# and the existing formation maintenance - no duplicate movement or combat
# system, and the bot-vs-bot paths stay untouched (participants are player
# units only, guarded by defend_zone_managed).
const DEFEND_ZONE_HALF:=220.0
const DEFEND_REGROUP_IDLE_SECONDS:=2.5
const DEFEND_ZONE_ENGAGE_EXCLUDED:= ["medic","siege_tower","battering_ram","scout"]
# Protect Building: the square sits on the selected friendly building. The
# half-extent adapts to the building's footprint plus enough fighting room,
# and grows with the guard count so the four-side ring always fits.
const PROTECT_ZONE_MARGIN:=90.0
const PROTECT_ZONE_RING_GAP:=40.0
const PROTECT_ZONE_MAX_HALF:=320.0
var defend_zone_button:Button=null
var defend_zone_target_mode:=false
var defend_zone_center:=Vector2.ZERO
var defend_zone_visible:=false
var defend_zone_overlay:Node2D=null
var _active_defend_zone_by_team:Dictionary={}
var active_defend_zone:Dictionary:
        get:
                if not _active_defend_zone_by_team.has(_tactical_team):
                        _active_defend_zone_by_team[_tactical_team]={}
                return _active_defend_zone_by_team[_tactical_team]
        set(value):
                _active_defend_zone_by_team[_tactical_team]=value
# Protect Building state (mirrors the defend-zone state machine; a unit can
# only ever serve ONE zone command at a time - issue flows detach it from the
# other command's roster first).
var protect_building_button:Button=null
var protect_target_mode:=false
var protect_zone_visible:=false
var protect_zone_overlay:Node2D=null
var _active_protect_zone_by_team:Dictionary={}
var active_protect_zone:Dictionary:
        get:
                if not _active_protect_zone_by_team.has(_tactical_team):
                        _active_protect_zone_by_team[_tactical_team]={}
                return _active_protect_zone_by_team[_tactical_team]
        set(value):
                _active_protect_zone_by_team[_tactical_team]=value
# Cached square geometry of the active protect command (center = the
# building's position, half = footprint-adaptive half-extent).
var protect_zone_center:=Vector2.ZERO
var protect_zone_half:=0.0
var protect_zone_building_half:=0.0
# Patrol Command state: two route points, an overlay drawing both endpoint
# pins and the dashed connecting line, and the roster of soldiers cycling
# between them. Each participant carries its own route state on the unit
# (unit.gd patrol_step / patrol_enforce); the game side owns the HUD flow,
# the roster lifecycle and the manual-order cancellation notify - the same
# split the zone commands above use.
const PATROL_MIN_POINT_DISTANCE:=60.0
# Seconds the marching file holds together at a route pin before turning
# onto the return arc - the same one-beat rhythm the straight route used to
# take at each waypoint swap, now spent turning the formation around.
const PATROL_PIN_HOLD:=1.0
var patrol_button:Button=null
var patrol_target_mode:=false
var patrol_point_a:=Vector2.ZERO
var patrol_point_a_set:=false
var patrol_route_overlay:Node2D=null
var _active_patrol_by_team:Dictionary={}
var active_patrol:Dictionary:
        get:
                if not _active_patrol_by_team.has(_tactical_team):
                        _active_patrol_by_team[_tactical_team]={}
                return _active_patrol_by_team[_tactical_team]
        set(value):
                _active_patrol_by_team[_tactical_team]=value
var _pending_pincer_flank_by_team:Dictionary={}
var pending_pincer_flank:Dictionary:
        get:
                if not _pending_pincer_flank_by_team.has(_tactical_team):
                        _pending_pincer_flank_by_team[_tactical_team]={}
                return _pending_pincer_flank_by_team[_tactical_team]
        set(value):
                _pending_pincer_flank_by_team[_tactical_team]=value
var _active_pincer_flank_by_team:Dictionary={}
var active_pincer_flank:Dictionary:
        get:
                if not _active_pincer_flank_by_team.has(_tactical_team):
                        _active_pincer_flank_by_team[_tactical_team]={}
                return _active_pincer_flank_by_team[_tactical_team]
        set(value):
                _active_pincer_flank_by_team[_tactical_team]=value
# FINAL VERIFICATION (Area E): the pincer flank state used to keep the
# monitor and the tactic group id as SHARED single-instance variables while
# pending/active formation state was already per-team. With two teams (host
# UI + remote commands) a team-0 completion overwrote team-1 tracking and
# vice versa. Both now follow the same per-team storage pattern.
var _pincer_flank_monitor_by_team:Dictionary={}
var pincer_flank_monitor:
        get:
                if not _pincer_flank_monitor_by_team.has(_tactical_team):
                        _pincer_flank_monitor_by_team[_tactical_team]=PincerFlankMonitorScript.new()
                return _pincer_flank_monitor_by_team[_tactical_team]
var _pincer_tactic_group_id_by_team:Dictionary={}
var pincer_tactic_group_id:int:
        get:
                return int(_pincer_tactic_group_id_by_team.get(_tactical_team,-1))
        set(value):
                _pincer_tactic_group_id_by_team[_tactical_team]=value
var _pincer_tactic_group_units_by_team:Dictionary={}
var pincer_tactic_group_units:Array:
        get:
                if not _pincer_tactic_group_units_by_team.has(_tactical_team):
                        _pincer_tactic_group_units_by_team[_tactical_team]=[]
                return _pincer_tactic_group_units_by_team[_tactical_team]
        set(value):
                _pincer_tactic_group_units_by_team[_tactical_team]=value
const PINCER_CAVALRY_DELAY:=1.0
var siege_tower_load_button:Button=null
var siege_tower_unload_button:Button=null
var active_siege_tower:Node2D=null
var siege_tower_unload_mode:=false
const SIEGE_TOWER_CAPACITY:=6
const SIEGE_TOWER_MAX_UNLOAD_DISTANCE:=260.0

# ---- Phase 13 systems (A1..D5). Each subsystem is its own script file; this
# block only holds the integration state. ----
const AudioMgrScript := preload("res://scripts/audio_manager.gd")
const AlertCenterScript := preload("res://scripts/alert_center.gd")
const SaveSystemScript := preload("res://scripts/save_system.gd")
const I18NScript := preload("res://scripts/i18n.gd")
const FormationOverlayScript := preload("res://scripts/formation_overlay.gd")
# A5: one alert hub for under-attack / wave / construction / upgrade events.
var alert_center = AlertCenterScript.new()
# A2: procedural audio (no asset files, dummy driver in headless).
var audio = AudioMgrScript.new()
# A4/D5: save, load, decision log and replay support.
var save_system = SaveSystemScript.new()
# C2: formation slot/name overlay node.
var formation_overlay:Node2D=null
# A1: match lifecycle. headless tests set match_end_enabled=false implicitly
# through their own flows; a destroyed Town Center freezes the simulation and
# raises the result screen only when enabled.
var match_over:=false
var match_result:=""
var match_end_enabled:=true
var result_panel:PanelContainer=null
# Simulation clock (drives audio throttle, alerts, day/night, general cooldowns).
var sim_time:=0.0
# B4/B7: the match seed; 0 means the classic layout with the balanced AI.
var match_seed:=0
var enemy_archetype:="balanced"
# A1: match statistics for the result screen.
var stat_recruits:=0
var stat_enemy_recruits:=0
var stat_buildings_built:=0
var stat_enemy_buildings_built:=0
var stat_losses:=0
var stat_enemy_losses:=0
var stat_waves:=0
# D5: decision log (waves, tactics, generals, archetype) for replay diagnosis.
var decision_log:Array=[]
# D3: per-frame unit caches - one scan per frame shared by every consumer.
var frame_living_enemies:Array=[]
var frame_generals_team0:Array=[]
var frame_generals_team1:Array=[]
# D2: projectile pool.
var projectile_pool:Array=[]
const PROJECTILE_POOL_CAP:=48
# B1: general rally ability cooldowns (instance_id -> remaining seconds).
const RALLY_COOLDOWN:=30.0
const RALLY_RADIUS:=220.0
const RALLY_DURATION:=6.0
const GENERAL_AURA_RADIUS:=160.0
const GENERAL_AURA_MULT:=1.12
const GENERAL_MASTERY_MULT:=1.08
const GENERAL_RALLY_DAMAGE_MULT:=1.25
const GENERAL_RALLY_SPEED_MULT:=1.15
var rally_cooldowns:Dictionary={}
# B6: day/night cycle.
var daynight_enabled:=false
var daynight_time:=0.0
const DAY_LENGTH:=240.0
const NIGHT_VISION_FACTOR:=0.75
var daynight_tint:CanvasModulate=null
var daynight_phase_alerted:=""
# C1: control groups (Ctrl+1..9 store, tap recall) + double-click tracking.
var control_groups:Dictionary={}
var last_tap_time:=-10.0
var last_tap_unit:Node2D=null
# A3: interactive start menu / settings state (headless tests skip the menu).
var start_menu_panel:PanelContainer=null
var settings_panel:PanelContainer=null
var start_difficulty_option:OptionButton=null
var start_seed_edit:LineEdit=null
var start_daynight_check:CheckBox=null
var speed_button:Button=null
var current_speed_index:=1
const SPEED_STEPS:=[0.5,1.0,1.5,2.0]
var master_volume:float=1.0
var lang_button:Button=null
# B2: technology overview panel.
var tech_panel:PanelContainer=null
var tech_button:Button=null
# C3: selection info panel.
var selection_panel:PanelContainer=null
var selection_info_label:Label=null
var rally_button:Button=null
var idle_unit_menu:VBoxContainer=null
var lang_upgrade_button:Button=null

func register_shield_unit(unit:Node2D,active:bool)->void:
        if active:
                if not active_shield_units.has(unit):active_shield_units.append(unit)
        else:
                active_shield_units.erase(unit)
var drag_start := Vector2.ZERO
var dragging := false
var camera_offset := Vector2(0, -640)
var zoom_level := 1.0
var drag_current := Vector2.ZERO
var touch_pending := false
var ignore_emulated_mouse_for_touch:=false
var touch_start_screen := Vector2.ZERO
var touch_pan := false
var touch_unit_start := false
var box_add_mode := false
# Drag-select toggle (HUD button): decides what a drag that STARTS on
# empty map ground does. ON  -> draw the selection rectangle and pick the
# player units inside it (mouse AND touch). OFF (default) -> pan the
# camera, exactly the touch gesture that already exists today. A drag
# starting ON one of the player's units always box-selects in both
# states, and every targeting mode / HUD zone / placement flow keeps
# owning its gestures, so the existing selection system is untouched.
var drag_select_enabled := false
var drag_select_button: Button = null
var box_preview_units: Array[Node2D] = []
var touch_dragging_preview:=false
var preview_initialized:=false
var selected_frame:Node2D=null
var preview_confirm_button:Button=null
var preview_cancel_button:Button=null
const TOUCH_DRAG_THRESHOLD:=15.0
var hud_collapsed := false
var market_panel:PanelContainer
var market_sell_option:OptionButton
var market_buy_option:OptionButton
var market_amount_spin:SpinBox
var market_preview_label:Label
var market_window_open:=false
var motivation_panel:PanelContainer
var archery_panel:PanelContainer
var building_action_panel:PanelContainer
var motivation_status_label:Label
var motivation_activate_button:Button
var motivation_upgrade_button:Button
var motivation_time_remaining:=0.0
var motivation_production_multiplier:=1.0
# Legacy team-0 motivation vars kept for save/debug compatibility; the live
# per-team state lives in motivation_time_by_team / motivation_multiplier_by_team.
var motivation_time_by_team:Dictionary={0:0.0,1:0.0}
var motivation_multiplier_by_team:Dictionary={0:1.0,1:1.0}
const MOTIVATION_DURATION_L1:=180.0
const MOTIVATION_DURATION_L2:=240.0
const MARKET_PRICES:Dictionary={"food":1.0,"wood":1.0,"stone":1.5,"gold":2.0}
const MARKET_MIN_AMOUNT:=10

var hud: CanvasLayer
var status_label: Label
var help_label: Label
var resources := {"wood": 500, "food": 500, "gold": 500, "stone": 500}
var buildings: Array[Node2D] = []
var building_upgrade_levels:Dictionary={}
# PvP prep: team 1's inherited building level tracker (mirrors the legacy
# team-0 building_upgrade_levels map; route both through
# team_building_upgrade_levels()). Save format keeps both.
var enemy_building_upgrade_levels:Dictionary={}
var blacksmith_upgrades:Dictionary={"barracks_attack":0,"barracks_defense":0,"archery_attack":0,"archery_defense":0,"stable_attack":0,"stable_defense":0}
var blacksmith_path:String=""
var enemy_blacksmith_upgrades:Dictionary={"barracks_attack":0,"barracks_defense":0,"archery_attack":0,"archery_defense":0,"stable_attack":0,"stable_defense":0}
var enemy_blacksmith_path:String=""
var placing_building := false
var pending_building := ""
var building_ghost: Node2D
var wall_preview_mode:=false
var wall_preview_start_cell:Vector2i
var wall_preview_end_cell:Vector2i
var wall_preview_start_pos:=Vector2.ZERO
var wall_preview_end_pos:=Vector2.ZERO
var wall_preview_start_snapped:=false
var wall_preview_end_snapped:=false
const WALL_HALF_LENGTH:=33.0
const WALL_HEALTH_L1:=200
const WALL_HEALTH_L2:=300
const WALL_LEVEL_TWO_COLOR:=Color(0.36,0.52,0.78)
const WALL_SNAP_RADIUS:=34.0
const WALL_CONNECTION_TOLERANCE:=12.0
var wall_preview_has_start:=false
var wall_preview_nodes:Array[Node2D]=[]
var wall_preview_confirm_button:Button=null
# FIX 4: wall construction batches are per-team. The batch, its worker
# roster, its index and all stall tracking are keyed by the OWNING team;
# worker assignment only ever picks workers of the batch's own team (never
# an opposing idle worker), and one team's wall command can never clear or
# replace the other team's batch.
var _wall_batch_by_team:Dictionary={}
var wall_build_batch:Array[Node2D]:
        get:
                if not _wall_batch_by_team.has(_tactical_team):
                        _wall_batch_by_team[_tactical_team]=_new_node2d_array()
                return _wall_batch_by_team[_tactical_team]
        set(value):
                _wall_batch_by_team[_tactical_team]=value
var _wall_batch_workers_by_team:Dictionary={}
var wall_batch_workers:Array[Node2D]:
        get:
                if not _wall_batch_workers_by_team.has(_tactical_team):
                        _wall_batch_workers_by_team[_tactical_team]=_new_node2d_array()
                return _wall_batch_workers_by_team[_tactical_team]
        set(value):
                _wall_batch_workers_by_team[_tactical_team]=value
var _wall_batch_index_by_team:Dictionary={}
var wall_batch_index:int:
        get:return int(_wall_batch_index_by_team.get(_tactical_team,0))
        set(value):
                _wall_batch_index_by_team[_tactical_team]=value
var _wall_batch_stall_by_team:Dictionary={}
var wall_batch_stall_tracking:Dictionary:
        get:
                if not _wall_batch_stall_by_team.has(_tactical_team):
                        _wall_batch_stall_by_team[_tactical_team]={}
                return _wall_batch_stall_by_team[_tactical_team]
        set(value):
                _wall_batch_stall_by_team[_tactical_team]=value
var _wall_batch_released_by_team:Dictionary={}
var wall_batch_released_until:Dictionary:
        get:
                if not _wall_batch_released_by_team.has(_tactical_team):
                        _wall_batch_released_by_team[_tactical_team]={}
                return _wall_batch_released_by_team[_tactical_team]
        set(value):
                _wall_batch_released_by_team[_tactical_team]=value
var _wall_batch_wait_by_team:Dictionary={}
var wall_batch_wait_notified:bool:
        get:return bool(_wall_batch_wait_by_team.get(_tactical_team,false))
        set(value):
                _wall_batch_wait_by_team[_tactical_team]=value
const WALL_BATCH_STALL_TIMEOUT:=4.0
var wall_junction_overlays:Array[Node2D]=[]
const WALL_JUNCTION_DISTANCE:=18.0
const WALL_JUNCTION_RADIUS:=16.0
var placement_cursor_world := Vector2.ZERO
var placement_cursor_valid := false
var construction_sites: Array[Node2D] = []
var population := 8
var population_cap := 8
var income_timer := 0.0
var watchtower_alert_cooldown := 0.0
var enemy_resources := {"wood": 500, "food": 500, "gold": 500, "stone": 500}

# E3 (phase 18): economy ledger. When economy_audit_active is set (only the
# delta-audit test flips it on), every resource mutation reports its net flow
# through these two helpers. The audit identity is exact integer arithmetic:
# stock_end - stock_start == ledger net for every (team, resource) pair. Any
# mutation site that skips the ledger breaks the identity and the audit fails,
# which is exactly how missed sites are meant to be discovered.
var economy_audit_active := false
var economy_ledger := {}

func economy_ledger_spend(team_id:int, resource:String, amount:int) -> void:
        if not economy_audit_active: return
        var ledger_key := "%d|%s" % [team_id, resource]
        economy_ledger[ledger_key] = int(economy_ledger.get(ledger_key, 0)) - int(amount)

func economy_ledger_gain(team_id:int, resource:String, amount:int) -> void:
        if not economy_audit_active: return
        var ledger_key := "%d|%s" % [team_id, resource]
        economy_ledger[ledger_key] = int(economy_ledger.get(ledger_key, 0)) + int(amount)
var enemy_storage_capacity := 4000
var enemy_worker_training_remaining := 0.0
var enemy_buildings: Array[Node2D] = []
var enemy_population := 4
var enemy_population_cap := 8
var enemy_ai_timer := 0.0
var enemy_attack_timer := 0.0
var enemy_attack_cooldown := 35.0
var enemy_attack_level := 0
var enemy_attack_group: Array[Node2D] = []
var enemy_attack_active := false
# M10: the pre-wave muster used to await a real-time SceneTreeTimer, which kept
# ticking while the game was paused and scaled with time_scale - the wave then
# launched while the world was frozen. The muster is now a simulation-time
# countdown driven from _process like every other game timer.
var enemy_muster_pending := false
var enemy_muster_timer := 0.0
# The building the current enemy wave is marching on; siege towers unload infantry beside it.
var enemy_wave_target: Node2D = null
# M10: the wave's siege tower, kept across the muster countdown for launch_enemy_wave.
var enemy_wave_tower: Node2D = null
var enemy_tower_order_cooldown := 0.0
var enemy_enabled := true
var enemy_difficulty:="Normal"
var player_auto_attack:=true

# ============================================================
# PvP PREPARATION: team identity vs controller type vs local perspective.
# Team identity stays the integer gameplay key (0 / 1). The controller layer is
# separate state: which team an AI script drives (team_controllers) and which
# team the ONE local human controls (local_player_team - the single screen,
# camera, selection and HUD follow it). Defaults reproduce classic PvE exactly:
# Team 0 = local human, Team 1 = AI. No networking is introduced here; this is
# the foundation that later lets a human drive either team through the SAME
# gameplay systems (no duplicated per-team systems were created for this).
# ============================================================
const TEAM_CONTROLLER_HUMAN:="human"
const TEAM_CONTROLLER_AI:="ai"
var team_controllers:Dictionary={0:TEAM_CONTROLLER_HUMAN,1:TEAM_CONTROLLER_AI}
var local_player_team:int=0
# Auto-attack flag per team. Team 0 keeps the legacy player_auto_attack var in
# sync; team 1 gets its own flag so a human-controlled team 1 can toggle too.
var team_auto_attack:Dictionary={1:true}
# The team that initiated the current building placement (placement HUD is a
# local-human flow; recorded so place_building pays from the right stock).
var pending_building_team:int=0
# Per-team worker-training channel used by the local-human paths. Team 0 keeps
# the legacy worker_training_remaining semantics; team 1 only uses its entry
# when a human controls it (the AI driver keeps its own separate channel).
var team_worker_training_remaining:Dictionary={0:0.0,1:0.0}
var team_worker_training_center:Dictionary={0:null,1:null}

# ============================================================
# Multiplayer foundation (host-authoritative LAN). All state below is inert
# for the offline game: mp stays null, mp_client_world stays false, and the
# classic PvE paths above are untouched. See scripts/net/net_session.gd for
# the session layer and docs/multiplayer_foundation.md for the design.
# ============================================================
var mp:Node=null
# The session node this game will attach to (kept even while the session has
# no active role, so a Join click after boot re-attaches correctly).
var mp_session_node:Node=null
# True when THIS instance renders a host-replicated world (client side).
var mp_client_world:=false
# The local human's team while a session runs (host=0, client=1).
var mp_session_team:int=0
# Tests attach to a non-autoload session node under a custom tree path.
var mp_session_path_override:=""
# Remote-command execution context: while a validated client request runs on
# the host, the shared gameplay flows see the client's team and validated
# unit set instead of the host player's selection. Swapped synchronously.
var mp_saved_local_team:int=0
var mp_saved_selected:Array=[]
var mp_saved_selected_building:Node2D=null
var mp_saved_rally_building:Node2D=null
var mp_saved_tactical_team:int=0
var mp_saved_input_state:Dictionary={}
var mp_last_command_result:Dictionary={}
# Client-side replica registry: net_id -> node.
var mp_net_nodes:Dictionary={}
var mp_client_economy_clock:=0.0

func controller_of(team:int)->String:
        return str(team_controllers.get(team,TEAM_CONTROLLER_AI))

func is_team_human(team:int)->bool:
        return controller_of(team)==TEAM_CONTROLLER_HUMAN

func is_team_ai(team:int)->bool:
        return controller_of(team)==TEAM_CONTROLLER_AI

# Attaches/detaches an AI controller for a team. For team 1 this drives the
# legacy enemy_enabled flag (the AI driver) WITHOUT the freeze semantics that
# toggle_enemy uses for tests: a human-controlled team 1 keeps acting (its
# units use the same idle auto-attack and orders the local UI issues).
func set_team_controller(team:int,controller:String)->void:
        if team not in [0,1] or controller not in [TEAM_CONTROLLER_HUMAN,TEAM_CONTROLLER_AI]:return
        team_controllers[team]=controller
        if team==1:
                enemy_enabled=is_team_ai(1)
                for u in units:
                        if is_instance_valid(u) and u.team==1:
                                u.acquire_timer=0.0
        clear_selection()
        update_status()

# Switches the local perspective (the single camera/selection/HUD/fog view).
func set_local_player_team(team:int)->void:
        if team not in [0,1] or team==local_player_team:return
        local_player_team=team
        _set_tactical_team(team)
        clear_selection()
        _update_tactic_own_teams()
        if fog!=null and fog.has_method("set_perspective"):
                fog.set_perspective(team)
        if minimap!=null:minimap.queue_redraw()
        update_status()
        if is_instance_valid(help_label):
                help_label.text="Local control switched to Team %d" % team

func other_team(team:int)->int:
        return 1-team

func hostile_team_of(team:int)->int:
        return 1-team

# ---- Team state accessors: route shared/team-parameterized code through
# these instead of hardcoding team 0 or team 1. They expose the EXISTING
# per-team state (no duplicated systems): resources stay the resources /
# enemy_resources dictionaries (mutable references), populations stay the
# population / enemy_population ints via helper mutators. ----
func team_resources(team:int)->Dictionary:
        return resources if team==0 else enemy_resources

func team_population(team:int)->int:
        return population if team==0 else enemy_population

func team_population_cap(team:int)->int:
        return population_cap if team==0 else enemy_population_cap

func team_add_population(team:int,amount:int)->void:
        if team==0:population=max(0,population+amount)
        else:enemy_population=max(0,enemy_population+amount)

func team_add_population_cap(team:int,amount:int)->void:
        if team==0:population_cap=max(8,population_cap+amount)
        else:enemy_population_cap=max(8,enemy_population_cap+amount)

func team_storage_capacity(team:int)->int:
        return storage_capacity if team==0 else enemy_storage_capacity

func team_auto_attack_enabled(team:int)->bool:
        return player_auto_attack if team==0 else bool(team_auto_attack.get(team,true))

func team_general_manager(team:int)->GeneralManagerScript:
        return general_manager if team==0 else enemy_general_manager

func team_building_upgrade_levels(team:int)->Dictionary:
        return building_upgrade_levels if team==0 else enemy_building_upgrade_levels

# Living soldiers of the hostile team (team-relative mirror of living_enemy_units()).
func living_hostile_soldiers(team:int)->Array:
        var hostile:=hostile_team_of(team)
        var result:Array=[]
        for unit in units:
                if is_instance_valid(unit) and unit.team==hostile and unit.health>0 and unit.soldier_data!=null:
                        result.append(unit)
        return result

# Team-relative count of living units of the hostile team (update_status chip).
func hostile_count(team:int)->int:
        var hostile:=hostile_team_of(team)
        var count:=0
        for u in units:
                if is_instance_valid(u) and u.team==hostile:count+=1
        return count
var hold_button:Button=null
var rally_setting_building:Node2D=null
var fog:Node2D=null
var minimap:Control=null
var fog_button:Button
var auto_attack_button:Button
var enemy_difficulty_button:Button
var enemy_toggle_button: Button
var cancel_build_button: Button
var demolish_building_button: Button
var upgrade_town_center_button: Button
var upgrade_building_button: Button
var recall_workers_button: Button
var recruit_worker_button: Button
var worker_training_remaining:=0.0
const WORKER_TRAINING_TIME:=10.0
# Recall state belongs to the selected Town Center, never to the shared HUD.
var workers_recalled:bool:
        get:return is_instance_valid(selected_building) and bool(selected_building.get_meta("workers_recalled",false))
var healing_center_recalled:Dictionary={}
var pause_toggle_button: Button
var game_paused := false
var enemy_attack_losses := 0
var tree_positions: Array[Vector2] = []
# E2 (phase 17): neutral capturable landmarks (Shrines/Ruins) on the expanded
# battlefield. See scripts/landmark.gd for the capture rules.
var landmarks: Array = []
# E8 (phase 19): spatial buckets that keep large battles affordable. The unit
# bucket is rebuilt every frame (O(n)) so unit-vs-unit steering and the tree
# collision loop touch only true neighbors instead of scanning every unit and
# every tree. Neighbor sets are identical to the old full scans; only the
# summation order changes.
var unit_bucket:Dictionary={}
var tree_bucket:Dictionary={}
var tree_bucket_count:int=-1
var building_bucket:Dictionary={}
const SPATIAL_BUCKET_SIZE := 30.0
const TREE_BUCKET_SIZE := 128.0
var resource_nodes: Array[Node2D] = []
var storage_points: Array[Node2D] = []
var storage_capacity := 4000
const ResourceNodeScript := preload("res://scripts/resource_node.gd")
var building_cost := {"Farm": {"wood": 80, "gold": 30}, "House": {"wood": 100, "gold": 50}, "Generals Hall": {"wood": 220, "gold": 120, "stone": 100}, "University": {"wood": 250, "gold": 150, "stone": 150}, "Barracks": {"wood": 150, "gold": 80}, "Guard Tower": {"wood": 120, "gold": 60}, "Watchtower": {"wood": 100, "gold": 50}, "Wall": {"wood": 25, "gold": 5}, "Warehouse": {"wood": 180, "gold": 70}, "Lumber Mill": {"wood": 150, "gold": 50}, "Quarry": {"wood": 150, "gold": 50}, "Gold Mine": {"wood": 150, "gold": 50}, "Mill": {"wood": 150, "gold": 50}, "Market": {"wood": 120, "gold": 60}, "Motivation Center": {"wood": 150, "gold": 50}, "Archery Range": {"wood": 160, "gold": 90}, "Stable": {"wood": 180, "gold": 100}, "Siege Workshop": {"wood": 220, "gold": 100, "stone": 100}, "Blacksmith": {"wood": 180, "gold": 100, "stone": 80}, "Healing Center": {"wood": 180, "gold": 100, "stone": 80}, "Keep": {"wood": 300, "stone": 200, "gold": 150}, "Trench": {"wood": 20, "gold": 5}, "Bridge": {"wood": 40, "gold": 10}, "Spike Trap": {"wood": 30, "gold": 15}, "Pit Trap": {"wood": 40, "gold": 10}, "Archer Tower": {"wood": 130, "gold": 70}, "Cannon Tower": {"wood": 200, "gold": 140, "stone": 140}, "Beacon Tower": {"wood": 120, "gold": 60, "stone": 40}}

func _ready() -> void:
        UnitGdScript.spawn_counter=0
        mp_setup_session()
        battle_flow=BattleFlowScript.new()
        register_general_definitions()
        setup_general_leadership()
        var overlay := OverlayScene.instantiate()
        overlay.name = "SelectionOverlay"
        add_child(overlay)
        build_terrain()
        add_map_details()
        # The client world's entities (resources, landmarks, storage, units,
        # enemy base) arrive through replication instead of local creation.
        if not mp_client_world:
                create_resource_nodes()
                spawn_landmarks()
                create_player_storage()
        _update_tactic_own_teams()
        if not mp_client_world:
                for i in range(8):
                        var u: Node2D = UnitScene.instantiate()
                        add_child(u)
                        u.set_team(0)
                        u.position = grid_to_screen(Vector2i(12+i%4, 12+i/4))
                        units.append(u)
                for i in range(4):
                        var e: Node2D = UnitScene.instantiate()
                        add_child(e)
                        e.set_team(1)
                        e.position = grid_to_screen(Vector2i(25+i%2, 25+i/2))
                        units.append(e)
                create_enemy_base()
        pincer_area_overlay=Node2D.new()
        pincer_area_overlay.name="PincerAttackAreaOverlay"
        pincer_area_overlay.set_script(PincerAttackAreaOverlayScript)
        pincer_area_overlay.z_index=100
        add_child(pincer_area_overlay)
        volley_focus_overlay=Node2D.new()
        volley_focus_overlay.name="VolleyFocusAreaOverlay"
        volley_focus_overlay.set_script(VolleyFocusOverlayScript)
        volley_focus_overlay.z_index=200
        add_child(volley_focus_overlay)
        defend_zone_overlay=Node2D.new()
        defend_zone_overlay.name="DefendZoneOverlay"
        defend_zone_overlay.set_script(DefendZoneOverlayScript)
        defend_zone_overlay.z_index=90
        add_child(defend_zone_overlay)
        # Protect Building reuses the SAME overlay class with a golden guard
        # palette, so the two zone commands read differently at a glance.
        protect_zone_overlay=Node2D.new()
        protect_zone_overlay.name="ProtectZoneOverlay"
        protect_zone_overlay.set_script(DefendZoneOverlayScript)
        protect_zone_overlay.z_index=91
        protect_zone_overlay.call("set_palette",Color(1.0,0.78,0.25,0.10),Color(1.0,0.78,0.25,0.95),Color(1.0,0.9,0.55,1.0),Color(1.0,0.95,0.75,1.0))
        add_child(protect_zone_overlay)
        patrol_route_overlay=Node2D.new()
        patrol_route_overlay.name="PatrolRouteOverlay"
        patrol_route_overlay.set_script(PatrolRouteOverlayScript)
        patrol_route_overlay.z_index=88
        add_child(patrol_route_overlay)
        fog=FogScript.new()
        fog.name="FogOfWar"
        add_child(fog)
        fog.setup(self,GRID,TILE_W,TILE_H)
        if mp_client_world:
                # Client fog: compute only its own team's pair from replicated
                # entities; the hostile pair would be meaningless partial data.
                fog.compute_team=1
                fog.perspective_team=1
        create_hud()
        build_phase13_ui()
        update_view()
        update_status()
        # Multiplayer client: tell the host this replica world is ready so the
        # authoritative match can start and replicate its initial state.
        if mp_client_world and mp!=null:
                mp.call("notify_client_world_ready")


func register_general_definitions()->void:
        for path in GENERAL_DATA_PATHS:
                var data:Resource=load(path)
                if data==null:
                        push_error("Failed to load general definition: "+path)
                        continue
                if not general_manager.register_general(data):
                        push_error("Failed to register player general definition: "+path)
                if not enemy_general_manager.register_general(data):
                        push_error("Failed to register enemy general definition: "+path)

# Phase 14: wire the leadership system. The tactic->general link comes from
# TacticDefinitions (authority); every GeneralData.tactic_ids is cross-checked
# against it so the .tres files can never silently drift again.
func setup_general_leadership()->void:
        general_leadership.tactic_manager=tactic_manager
        general_leadership.units_provider=func()->Array: return units
        general_leadership.buildings_provider=func()->Array:
                var all:Array=[]
                all.append_array(buildings)
                all.append_array(enemy_buildings)
                return all
        general_leadership.general_unit_provider=leadership_general_unit
        general_leadership.activation_listener=on_general_leadership_activated
        tactic_manager.leadership_hook=general_leadership
        var link_problems:=GeneralLeadershipScript.validate_links(_registered_general_definitions())
        for problem in link_problems:
                push_error("General/tactic link broken: "+problem)

# The leadership provider: a general leads only when he is recruited in HIS
# team's pool AND alive on the battlefield (not merely registered).
func leadership_general_unit(team_id:int,general_id:String)->Node2D:
        var manager:Variant=general_manager if team_id==0 else enemy_general_manager
        if not manager.is_recruited(general_id):return null
        for u in units:
                if is_instance_valid(u) and u.team==team_id and u.health>0 and u.is_general \
                                and u.general_data!=null and str(u.general_data.general_id)==general_id:
                        return u
        return null

func _registered_general_definitions()->Array:
        var definitions:Array=[]
        for general_id in general_manager.get_registered_general_ids():
                var data:Resource=general_manager.get_general(str(general_id))
                if data!=null:definitions.append(data)
        return definitions

# Leadership activation feedback: a player-facing alert for team 0, a replay
# decision-log entry for both teams (D5 pattern).
func on_general_leadership_activated(general_id:String,tactic_id:String,team_id:int,general_node:Node)->void:
        var data:Resource=(general_manager if team_id==0 else enemy_general_manager).get_general(general_id)
        var display_name:String=str(data.display_name) if data!=null else general_id
        decision_log.append({"t":snappedf(sim_time,0.1),"type":"general_leadership","general":general_id,"tactic":tactic_id,"team":team_id})
        if team_id==0 and is_instance_valid(general_node):
                alert_center.push(I18NScript.tf("alert_general_leads",[display_name,GeneralLeadershipScript.tactic_display_name(tactic_id)]),general_node.position,Color(1.0,0.86,0.25),"",0.0,sim_time)

# Projectile hook: tower-arrow evasion fraction for the defender's team (0 when
# no relevant leadership -> full damage).
func leadership_tower_arrow_multiplier(target_unit:Node)->float:
        return general_leadership.tower_arrow_damage_multiplier(target_unit)

func build_terrain() -> void:
        # Terrain is drawn in chunks so off-screen parts are skipped by the renderer.
        for chunk_y in range(0,GRID.y,TERRAIN_CHUNK_SIZE):
                for chunk_x in range(0,GRID.x,TERRAIN_CHUNK_SIZE):
                        var chunk_centers:=PackedVector2Array()
                        var chunk_colors:=PackedColorArray()
                        for y in range(chunk_y,mini(chunk_y+TERRAIN_CHUNK_SIZE,GRID.y)):
                                for x in range(chunk_x,mini(chunk_x+TERRAIN_CHUNK_SIZE,GRID.x)):
                                        chunk_centers.append(grid_to_screen(Vector2i(x,y)))
                                        chunk_colors.append(tile_color(x,y))
                        var chunk:=Node2D.new()
                        chunk.set_script(TerrainChunkScript)
                        chunk.name="TerrainChunk_%d_%d" % [chunk_x,chunk_y]
                        chunk.z_index=-10
                        chunk.tile_width=TILE_W
                        chunk.tile_height=TILE_H
                        chunk.centers=chunk_centers
                        chunk.colors=chunk_colors
                        add_child(chunk)

func add_map_details() -> void:
        # Small decorative woodland patches, avoiding the starting armies.
        for p in [Vector2i(6,7),Vector2i(7,7),Vector2i(6,8),Vector2i(33,10),Vector2i(34,10),Vector2i(33,11),Vector2i(8,30),Vector2i(9,30),Vector2i(8,31)]:
                var tree := Polygon2D.new()
                tree.polygon = PackedVector2Array([Vector2(0,-22),Vector2(12,-6),Vector2(8,7),Vector2(0,12),Vector2(-8,7),Vector2(-12,-6)])
                tree.position = grid_to_screen(p)+Vector2(0,-10)
                tree_positions.append(grid_to_screen(p))
                tree.color = Color(0.12,0.32,0.16)
                tree.z_index = 1
                add_child(tree)
        # E2 (phase 17): forest tiles across the expanded map get matching tree
        # decorations. The roll is deterministic (same cells every run) and the
        # total is capped so the 120x120 map never grows thousands of polygons.
        var forest_tree_count:=0
        for y in range(0,GRID.y,2):
                for x in range(0,GRID.x,2):
                        if forest_tree_count>=380:break
                        if terrain_kind_for_cell(x,y)!="forest":continue
                        if EnemyAIScript.fnv1a("tree|%d|%d"%[x,y])%100>=40:continue
                        var forest_tree := Polygon2D.new()
                        forest_tree.polygon = PackedVector2Array([Vector2(0,-22),Vector2(12,-6),Vector2(8,7),Vector2(0,12),Vector2(-8,7),Vector2(-12,-6)])
                        forest_tree.position = grid_to_screen(Vector2i(x,y))+Vector2(0,-10)
                        tree_positions.append(grid_to_screen(Vector2i(x,y)))
                        forest_tree.color = Color(0.10,0.28,0.13)
                        forest_tree.z_index = 1
                        add_child(forest_tree)
                        forest_tree_count+=1
        build_tree_index()

# E8 (phase 19): one-time bucket index over the decorative woodland so the
# unit push-out loop never walks hundreds of trees per soldier per frame.
func build_tree_index()->void:
        tree_bucket.clear()
        tree_bucket_count=tree_positions.size()
        for tree_pos in tree_positions:
                var key:=Vector2i(int(floor(tree_pos.x/TREE_BUCKET_SIZE)),int(floor(tree_pos.y/TREE_BUCKET_SIZE)))
                if not tree_bucket.has(key):tree_bucket[key]=[]
                tree_bucket[key].append(tree_pos)

func create_player_storage() -> void:
        var depot:=Node2D.new()
        depot.set_script(BuildingScript)
        depot.team=0
        depot.max_health=1000
        depot.health=1000
        depot.name="Town Center"
        depot.building_type="Town Center"
        depot.town_center_level=1
        depot.position=grid_to_screen(Vector2i(11,11))
        var shape:=Polygon2D.new()
        shape.name="Polygon2D"
        shape.polygon=PackedVector2Array([Vector2(0,-38),Vector2(34,-14),Vector2(34,18),Vector2(0,40),Vector2(-34,18),Vector2(-34,-14)])
        shape.color=Color(0.68,0.55,0.28)
        depot.add_child(shape)
        var label:=Label.new()
        label.name="TownCenterNameLabel"
        label.text="Town Center"
        label.position=Vector2(-40,-54)
        label.scale=Vector2(0.8,0.8)
        depot.add_child(label)
        add_child(depot)
        buildings.append(depot)
        storage_points.append(depot)

func team_buildings(team:int)->Array:
        return buildings if team==0 else enemy_buildings

func get_nearest_storage(pos:Vector2,resource_type:String="",team:int=0)->Node2D:
        var specialized_type={"wood":"Lumber Mill","food":"Mill","gold":"Gold Mine","stone":"Quarry"}.get(resource_type,"")
        var nearest_specialized:Node2D=null
        var best_specialized_distance:=INF
        if specialized_type!="":
                for building in team_buildings(team):
                        if not is_instance_valid(building) or building.health<=0 or building.team!=team or not building.is_complete:
                                continue
                        if building.building_type!=specialized_type:
                                continue
                        var distance:=pos.distance_to(building.position)
                        if distance<best_specialized_distance:
                                best_specialized_distance=distance
                                nearest_specialized=building
        if nearest_specialized!=null:
                return nearest_specialized
        var town_center:Node2D=null
        var best_town_center_distance:=INF
        for building in team_buildings(team):
                if not is_instance_valid(building) or building.health<=0 or building.team!=team or building.building_type!="Town Center":
                        continue
                var distance:=pos.distance_to(building.position)
                if distance<best_town_center_distance:
                        best_town_center_distance=distance
                        town_center=building
        return town_center

func get_nearest_resource_node(pos:Vector2,resource_type:String)->Node2D:
        var nearest:Node2D=null
        var best=INF
        for node in resource_nodes:
                if is_instance_valid(node) and node.amount>0 and node.resource_type==resource_type:
                        var d=pos.distance_to(node.position)
                        if d<best:best=d;nearest=node
        return nearest

func reduce_resources_to_capacity(team:int=0)->void:
        var stock:Dictionary=team_resources(team)
        var total_resources:=0
        for amount in stock.values():
                total_resources+=int(amount)
        var excess=max(0,total_resources-team_storage_capacity(team))
        var removal_per_resource=int(floor(float(excess)/4.0))
        for resource_type in ["wood","food","gold","stone"]:
                var removed=min(removal_per_resource,int(stock.get(resource_type,0)))
                stock[resource_type]=int(stock[resource_type])-removed;economy_ledger_spend(team,resource_type,int(removed))

func deliver_resource(resource_type:String, quantity:int, team:int=0)->int:
        if team==1:
                var enemy_total:=0
                for amount in enemy_resources.values():
                        enemy_total+=int(amount)
                var enemy_room:int=maxi(0,enemy_storage_capacity-enemy_total)
                var enemy_delivered:int=mini(enemy_room,maxi(0,quantity))
                enemy_resources[resource_type]=int(enemy_resources.get(resource_type,0))+enemy_delivered;economy_ledger_gain(1,resource_type,int(enemy_delivered))
                return enemy_delivered
        var total_resources:=0
        for amount in resources.values():
                total_resources+=int(amount)
        var room=max(0,storage_capacity-total_resources)
        var delivered=min(room,max(0,quantity))
        resources[resource_type]=resources.get(resource_type,0)+delivered;economy_ledger_gain(0,resource_type,int(delivered))
        update_status()
        return delivered

func create_resource_nodes() -> void:
        spawn_resource_nodes(resource_deposits_for_seed(match_seed))

# B7 (phase 13): four deposit layouts picked deterministically from the match
# seed (FNV-1a, no RNG stream consumption). Seed 0 keeps the classic layout so
# every existing test trajectory is untouched; other seeds vary where the
# economy flows while both teams keep symmetric opportunity.
static func resource_deposits_for_seed(seed_value:int)->Array:
        var classic:Array=[
                {"type":"wood","cell":Vector2i(9,14),"amount":5000},{"type":"wood","cell":Vector2i(16,7),"amount":5000},{"type":"wood","cell":Vector2i(21,17),"amount":5000},{"type":"wood","cell":Vector2i(35,21),"amount":5000},
                {"type":"food","cell":Vector2i(5,20),"amount":5000},{"type":"food","cell":Vector2i(18,31),"amount":5000},{"type":"food","cell":Vector2i(32,7),"amount":5000},
                {"type":"gold","cell":Vector2i(19,9),"amount":5000},{"type":"gold","cell":Vector2i(7,25),"amount":5000},{"type":"gold","cell":Vector2i(34,33),"amount":5000},
                {"type":"stone","cell":Vector2i(14,27),"amount":5000},{"type":"stone","cell":Vector2i(23,5),"amount":5000},{"type":"stone","cell":Vector2i(37,15),"amount":5000}]
        if seed_value<=0:return classic+expanded_map_deposits()
        var template:=EnemyAIScript.fnv1a(str(seed_value))%4
        if template==0:return classic+expanded_map_deposits()
        if template==1:
                # Center-rich: the gold and stone move toward the contested middle.
                return [
                {"type":"wood","cell":Vector2i(9,14),"amount":5000},{"type":"wood","cell":Vector2i(16,7),"amount":5000},{"type":"wood","cell":Vector2i(35,21),"amount":5000},{"type":"wood","cell":Vector2i(30,30),"amount":5000},
                {"type":"food","cell":Vector2i(5,20),"amount":5000},{"type":"food","cell":Vector2i(18,31),"amount":5000},{"type":"food","cell":Vector2i(20,20),"amount":5000},
                {"type":"gold","cell":Vector2i(20,19),"amount":5000},{"type":"gold","cell":Vector2i(19,21),"amount":5000},{"type":"gold","cell":Vector2i(7,25),"amount":5000},
                {"type":"stone","cell":Vector2i(21,18),"amount":5000},{"type":"stone","cell":Vector2i(14,27),"amount":5000},{"type":"stone","cell":Vector2i(23,5),"amount":5000}]+expanded_map_deposits()
        if template==2:
                # Edge-poor: fewer far deposits, tighter home fields.
                return [
                {"type":"wood","cell":Vector2i(9,14),"amount":5000},{"type":"wood","cell":Vector2i(31,25),"amount":5000},{"type":"wood","cell":Vector2i(16,7),"amount":5000},
                {"type":"food","cell":Vector2i(5,20),"amount":5000},{"type":"food","cell":Vector2i(34,29),"amount":5000},
                {"type":"gold","cell":Vector2i(7,25),"amount":5000},{"type":"gold","cell":Vector2i(32,9),"amount":5000},
                {"type":"stone","cell":Vector2i(14,27),"amount":5000},{"type":"stone","cell":Vector2i(26,7),"amount":5000}]+expanded_map_deposits()
        # Shared-line: rich nodes near both bases plus a hard middle bonus.
        return [
                {"type":"wood","cell":Vector2i(9,14),"amount":5000},{"type":"wood","cell":Vector2i(31,30),"amount":5000},{"type":"wood","cell":Vector2i(21,17),"amount":5000},
                {"type":"food","cell":Vector2i(5,20),"amount":5000},{"type":"food","cell":Vector2i(34,29),"amount":5000},{"type":"food","cell":Vector2i(20,21),"amount":5000},
                {"type":"gold","cell":Vector2i(10,23),"amount":5000},{"type":"gold","cell":Vector2i(30,17),"amount":5000},{"type":"gold","cell":Vector2i(20,19),"amount":5000},
                {"type":"stone","cell":Vector2i(14,27),"amount":5000},{"type":"stone","cell":Vector2i(25,12),"amount":5000}]+expanded_map_deposits()

# E2 (phase 17): the nine-times-larger battlefield needs an outer economy so
# expansion is a real strategic choice. Every added deposit is emitted as a
# mirrored pair through the map's 180-degree point symmetry, so both teams
# always see identical opportunity regardless of the seed template.
static func expanded_map_deposits()->Array:
        var half:Array=[
                {"type":"wood","cell":Vector2i(55,25),"amount":6000},
                {"type":"wood","cell":Vector2i(80,14),"amount":6000},
                {"type":"wood","cell":Vector2i(105,40),"amount":6000},
                {"type":"wood","cell":Vector2i(30,50),"amount":6000},
                {"type":"food","cell":Vector2i(60,60),"amount":6000},
                {"type":"food","cell":Vector2i(45,45),"amount":5000},
                {"type":"gold","cell":Vector2i(70,50),"amount":6000},
                {"type":"gold","cell":Vector2i(95,25),"amount":6000},
                {"type":"stone","cell":Vector2i(50,80),"amount":6000},
                {"type":"stone","cell":Vector2i(85,90),"amount":6000},
        ]
        var result:Array=[]
        for deposit in half:
                result.append(deposit)
                var cell:Vector2i=deposit["cell"]
                result.append({"type":deposit["type"],"cell":Vector2i(GRID.x-1-cell.x,GRID.y-1-cell.y),"amount":deposit["amount"]})
        return result

# E2 (phase 17): neutral capturable landmarks. Every layout entry is a
# mirrored pair, so capture opportunities are identical for both teams. The
# two Shrines grant +8% attack damage each while held; the four Ruins trickle
# 1 gold every 6 seconds to their owner. All buffs flow through game-level
# hooks (landmark_damage_multiplier / on_landmark_trickle) so they stay
# deterministic and audit-friendly.
const LANDMARK_LAYOUT:=[
        {"kind":"Shrine","cell":Vector2i(45,75)},
        {"kind":"Shrine","cell":Vector2i(74,44)},
        {"kind":"Ruin","cell":Vector2i(60,15)},
        {"kind":"Ruin","cell":Vector2i(59,104)},
        {"kind":"Ruin","cell":Vector2i(15,60)},
        {"kind":"Ruin","cell":Vector2i(104,59)},
]

func spawn_landmarks()->void:
        for landmark in landmarks:
                if is_instance_valid(landmark):landmark.queue_free()
        landmarks.clear()
        for entry in LANDMARK_LAYOUT:
                var node:Node2D=Node2D.new()
                node.set_script(LandmarkScript)
                add_child(node)
                node.call("setup",str(entry["kind"]),-1)
                node.position=grid_to_screen(entry["cell"])
                node.z_index=2
                landmarks.append(node)

func process_landmarks(delta:float)->void:
        for landmark in landmarks:
                if not is_instance_valid(landmark):continue
                landmark.call("step_capture",delta,units,self)
                landmark.call("step_trickle",delta,self)

# Ownership flip callback from landmark.gd. Records the event, alerts the
# player, and releases every courier whose capture mission just ended.
func on_landmark_captured(landmark:Node2D,previous_team:int)->void:
        var kind:String=str(landmark.get("landmark_kind"))
        var team_id:int=int(landmark.get("team"))
        decision_log.append({"t":snappedf(sim_time,0.1),"type":"landmark_captured","landmark":kind,"team":team_id,"previous":previous_team})
        if team_id==local_player_team:
                alert_center.push(I18NScript.tf("alert_landmark_captured",[kind]),landmark.position,Color(0.45,0.75,1.0),"landmark_%d"%landmark.get_instance_id(),10.0,sim_time)
        elif previous_team==local_player_team:
                alert_center.push(I18NScript.tf("alert_landmark_lost",[kind]),landmark.position,Color(1.0,0.5,0.35),"landmark_%d"%landmark.get_instance_id(),10.0,sim_time)
        for unit in units:
                if is_instance_valid(unit) and unit.get("landmark_capture_target")==landmark:
                        unit.set("landmark_capture_target",null)

# Ruin trickle: 1 gold every 6 seconds to the owning team.
func on_landmark_trickle(landmark:Node2D)->void:
        # E9 balance rule - one banner per monument class: only the FIRST Ruin
        # a team holds trickles gold, so sweeping all four ruins cannot become
        # an economy snowball (seed-1337 soak diagnosis).
        var team_id:int=int(landmark.get("team"))
        if team_id<0:return
        for other in landmarks:
                if is_instance_valid(other) and int(other.get("team"))==team_id and str(other.get("landmark_kind"))=="Ruin":
                        if other.get_instance_id()!=landmark.get_instance_id():
                                return
        if team_id==0:
                resources["gold"]=int(resources["gold"])+1;economy_ledger_gain(0,"gold",1)
        elif team_id==1:
                enemy_resources["gold"]=int(enemy_resources["gold"])+1;economy_ledger_gain(1,"gold",1)

func landmark_damage_multiplier(team_id:int)->float:
        # E9 balance rule - one banner per monument class: a team holding two
        # Shrines still gains a single +8%, mirroring the Ruin trickle cap.
        var multiplier:=1.0
        for landmark in landmarks:
                if is_instance_valid(landmark) and int(landmark.get("team"))==team_id and str(landmark.get("landmark_kind"))=="Shrine":
                        multiplier*=1.08
                        break
        return multiplier

func spawn_resource_nodes(deposits:Array) -> void:
        for node in resource_nodes:
                if is_instance_valid(node):node.queue_free()
        resource_nodes.clear()
        for deposit in deposits:
                var node:=Node2D.new()
                node.set_script(ResourceNodeScript)
                node.resource_type=deposit["type"]
                node.amount=int(deposit["amount"])
                node.position=grid_to_screen(deposit["cell"])
                add_child(node)
                resource_nodes.append(node)

func tile_color(x:int,y:int) -> Color:
        # E2 (phase 17): tile tinting follows the interactive terrain kinds -
        # forest reads darker, mud reads brown, high ground reads rocky while
        # plain grass keeps the original palette untouched.
        var kind:=terrain_kind_for_cell(x,y)
        var v := float((x*17+y*31)%11)/100.0
        if kind=="forest":return Color(0.13+v*0.5,0.30+v,0.16+v*0.5)
        if kind=="mud":return Color(0.36+v*0.4,0.30+v*0.4,0.20+v*0.3)
        if kind=="high_ground":return Color(0.42+v*0.3,0.44+v*0.3,0.38+v*0.3)
        if (x+y)%9==0:
                return Color(0.28+v,0.39+v,0.2+v*0.5)
        return Color(0.23+v,0.42+v,0.22+v*0.5)

# E2 (phase 17): interactive terrain. The battlefield is divided into 6x6
# blocks; each block rolls one local flavor (forest / high ground / mud /
# grass) from a stable FNV hash, and each tile inside rolls membership in that
# flavor. Two guarantees are baked into the math:
# 1. Determinism - the same (x,y) always resolves to the same kind on every
#    machine and in every match, so replays and fingerprints stay stable.
# 2. Fairness - kinds are computed once through the map's 180-degree point
#    symmetry, so both teams always see mirrored terrain.
const TERRAIN_BLOCK_SIZE := 6
const TERRAIN_MUD_SPEED_FACTOR := 0.6
const HOME_SAFE_CELLS := [Vector2i(11,11),Vector2i(28,28)]
const HOME_SAFE_RADIUS := 9

# E8 (phase 19): memoized terrain kinds. The map layout is static for the
# whole process, so every (x,y) resolves exactly once; hot loops (steering,
# acquisition, concealment) hit this dictionary instead of re-hashing.
static var terrain_kind_cache:Dictionary={}

static func terrain_kind_for_cell(x:int,y:int)->String:
        var cache_key:=Vector2i(x,y)
        if terrain_kind_cache.has(cache_key):return str(terrain_kind_cache[cache_key])
        var grid_size:Vector2i=GRID
        var mirror_x:int=grid_size.x-1-x
        var mirror_y:int=grid_size.y-1-y
        # Canonical half: compute the kind once and let the mirrored tile
        # inherit it, so both bases fight over identical ground. (Vector2i has
        # no < / > operators in Godot 4, so the lexicographic test is manual.)
        if x>mirror_x or (x==mirror_x and y>mirror_y):
                x=mirror_x
                y=mirror_y
        # E2 fix (phase 17, hardened in 19): the entire legacy 40x40 battlefield
        # and its point-symmetric mirror stay plain grass. Every legacy test
        # trajectory, wall/trap placement and formation drill plays out there,
        # so the interactive terrain lives exclusively in the NEW outer ring -
        # exactly where the expanded deposits and landmarks already are.
        if x<LEGACY_MAP_GRID.x and y<LEGACY_MAP_GRID.y:return "grass"
        var grid_size_mirror:Vector2i=GRID
        if x>=grid_size_mirror.x-LEGACY_MAP_GRID.x and y>=grid_size_mirror.y-LEGACY_MAP_GRID.y:return "grass"
        var block_roll:int=EnemyAIScript.fnv1a("%d|%d"%[int(x/TERRAIN_BLOCK_SIZE),int(y/TERRAIN_BLOCK_SIZE)])%100
        var tile_roll:int=EnemyAIScript.fnv1a("%d,%d"%[x,y])%100
        if block_roll<40:
                var forest_kind:String="forest" if tile_roll<70 else "grass"
                terrain_kind_cache[cache_key]=forest_kind
                return forest_kind
        if block_roll<65:
                var high_kind:String="high_ground" if tile_roll<60 else "grass"
                terrain_kind_cache[cache_key]=high_kind
                return high_kind
        if block_roll<80:
                var mud_kind:String="mud" if tile_roll<50 else "grass"
                terrain_kind_cache[cache_key]=mud_kind
                return mud_kind
        terrain_kind_cache[cache_key]="grass"
        return "grass"

func terrain_kind_at_pos(world_pos:Vector2)->String:
        # Exact inverse of grid_to_screen: px=(cx-cy)*TILE_W/2, py=(cx+cy)*TILE_H/2.
        var cx:float=world_pos.x/TILE_W+world_pos.y/TILE_H
        var cy:float=world_pos.y/TILE_H-world_pos.x/TILE_W
        var cell:=Vector2i(int(floor(cx)),int(floor(cy)))
        if cell.x<0 or cell.y<0 or cell.x>=GRID.x or cell.y>=GRID.y:return "grass"
        return terrain_kind_for_cell(cell.x,cell.y)

func terrain_speed_factor_at(world_pos:Vector2)->float:
        return TERRAIN_MUD_SPEED_FACTOR if terrain_kind_at_pos(world_pos)=="mud" else 1.0

func grid_to_screen(cell:Vector2i) -> Vector2:
        return Vector2((cell.x-cell.y)*TILE_W/2,(cell.x+cell.y)*TILE_H/2)

func screen_to_world(p:Vector2) -> Vector2:
        return (p-camera_offset)/zoom_level

func _input(event:InputEvent) -> void:
        # C1 (phase 13): control groups and the rally hotkey work even while a
        # window is open, but never while a text field owns the focus.
        if event is InputEventKey and event.pressed:
                var focus_owner:=get_viewport().gui_get_focus_owner()
                var typing:=focus_owner is LineEdit
                if not typing and event.keycode>=KEY_1 and event.keycode<=KEY_9:
                        var group_index:int=event.keycode-KEY_1
                        if event.ctrl_pressed or event.meta_pressed:
                                assign_control_group(group_index)
                                return
                        if not event.shift_pressed and not event.alt_pressed:
                                recall_control_group(group_index)
                                return
                if not typing and event.keycode==KEY_G and not event.echo:
                        if selected.size()==1 and is_instance_valid(selected[0]) and selected[0].is_general:
                                activate_general_rally(selected[0])
                                return
        if match_over:
                return
        if is_instance_valid(motivation_panel) or is_instance_valid(archery_panel) or is_instance_valid(building_action_panel) or market_window_open:return
        if event is InputEventKey and event.pressed and event.keycode==KEY_ESCAPE:
                if volley_focus_target_mode:
                        volley_focus_target_mode=false
                        refresh_volley_focus_button()
                        help_label.text="Volley Focus target selection cancelled."
                        return
                if defend_zone_target_mode:
                        defend_zone_target_mode=false
                        refresh_defend_zone_button()
                        help_label.text="Defend Position placement cancelled."
                        return
                if protect_target_mode:
                        protect_target_mode=false
                        refresh_protect_building_button()
                        help_label.text=I18NScript.t("protect_building_tap_cancelled")
                        return
                if patrol_target_mode:
                        cancel_patrol_config(I18NScript.t("patrol_config_cancelled"))
                        return
                if pincer_area_target_mode:
                        pincer_area_target_mode=false
                        refresh_pincer_flank_button()
                        help_label.text="Pincer attack-area selection cancelled."
                        return
                if shielded_advance_target_mode:
                        shielded_advance_target_mode=false
                        refresh_shielded_advance_button()
                        help_label.text="Shielded Advance destination selection cancelled."
                        return
                if siege_tower_unload_mode:
                        siege_tower_unload_mode=false
                        active_siege_tower=null
                        help_label.text="Siege Tower landing selection cancelled."
                cancel_build_placement()
                return
        if event is InputEventMouseButton or event is InputEventMouseMotion:
                if ignore_emulated_mouse_for_touch:
                        if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT and not event.pressed:
                                ignore_emulated_mouse_for_touch=false
                        return
        if event is InputEventMouseButton:
                if event.button_index==MOUSE_BUTTON_LEFT:
                        if event.pressed and is_over_hud(event.position):
                                return
                        if event.pressed:
                                touch_start_screen=event.position
                                drag_start=screen_to_world(event.position)
                                drag_current=drag_start
                                touch_dragging_preview=placing_building and preview_initialized and is_point_on_preview(screen_to_world(event.position))
                                dragging=true
                                touch_unit_start=find_player_unit_at(screen_to_world(event.position))!=null
                                box_add_mode=add_selection_mode or event.shift_pressed or event.ctrl_pressed or event.meta_pressed
                        elif dragging:
                                var moved=event.position.distance_to(touch_start_screen)
                                if placing_building:
                                        if not preview_initialized or (not touch_dragging_preview and moved<=TOUCH_DRAG_THRESHOLD):
                                                placement_cursor_world=screen_to_world(event.position)
                                                preview_initialized=true
                                                update_building_ghost()
                                        elif touch_dragging_preview and moved>TOUCH_DRAG_THRESHOLD:
                                                placement_cursor_world=screen_to_world(event.position)
                                                update_building_ghost()
                                elif moved<=TOUCH_DRAG_THRESHOLD:
                                        touch_tap(screen_to_world(event.position))
                                elif any_targeting_mode_active():
                                        pass
                                elif touch_unit_start or drag_select_enabled:
                                        finish_selection(screen_to_world(event.position),box_add_mode)
                                else:
                                        # OFF empty-ground release: this drag was a camera pan,
                                        # never a tap and never a selection change.
                                        pass
                                dragging=false
                                touch_dragging_preview=false
                                abort_box_drag()
                elif event.button_index==MOUSE_BUTTON_RIGHT and event.pressed:
                        if placing_building:cancel_build_placement()
                        else:attack_or_move(screen_to_world(event.position))
                elif event.button_index==MOUSE_BUTTON_WHEEL_UP:
                        zoom_level=min(zoom_level*1.12,2.2);update_view()
                elif event.button_index==MOUSE_BUTTON_WHEEL_DOWN:
                        zoom_level=max(zoom_level/1.12,0.35);update_view()
        elif event is InputEventMouseMotion and dragging:
                if placing_building and touch_dragging_preview:
                        placement_cursor_world=screen_to_world(event.position);update_building_ghost()
                elif not placing_building and event.position.distance_to(touch_start_screen)>TOUCH_DRAG_THRESHOLD and not any_targeting_mode_active():
                        if touch_unit_start or drag_select_enabled:
                                drag_current=screen_to_world(event.position);overlay_update();update_box_preview()
                        else:
                                # OFF empty-ground mouse drag pans exactly like the touch
                                # gesture: same delta, same update_view, no overlay drawn.
                                camera_offset+=event.relative;touch_pan=true;update_view()
        elif event is InputEventScreenTouch:
                if event.pressed:
                        ignore_emulated_mouse_for_touch=true
                        if is_over_hud(event.position):
                                touch_start_screen=event.position
                                dragging=false
                                return
                        touch_start_screen=event.position
                        touch_unit_start=find_player_unit_at(screen_to_world(event.position))!=null
                        box_add_mode=add_selection_mode
                        touch_dragging_preview=placing_building and preview_initialized and is_point_on_preview(screen_to_world(event.position))
                        dragging=true
                elif dragging:
                        var moved=event.position.distance_to(touch_start_screen)
                        if placing_building:
                                if not preview_initialized or (not touch_dragging_preview and moved<=TOUCH_DRAG_THRESHOLD):
                                        placement_cursor_world=screen_to_world(event.position);preview_initialized=true;update_building_ghost()
                                elif touch_dragging_preview and moved>TOUCH_DRAG_THRESHOLD:
                                        placement_cursor_world=screen_to_world(event.position);update_building_ghost()
                        elif moved<=TOUCH_DRAG_THRESHOLD:
                                touch_tap(screen_to_world(event.position))
                        elif (touch_unit_start or drag_select_enabled) and not any_targeting_mode_active():
                                finish_selection(screen_to_world(event.position),box_add_mode)
                        dragging=false;touch_dragging_preview=false
                        abort_box_drag();update_status()
        elif event is InputEventScreenDrag and dragging:
                var moved=event.position.distance_to(touch_start_screen)
                if placing_building and touch_dragging_preview:
                        placement_cursor_world=screen_to_world(event.position);update_building_ghost()
                elif not placing_building and moved>TOUCH_DRAG_THRESHOLD and (not touch_unit_start or any_targeting_mode_active()) and (not drag_select_enabled or any_targeting_mode_active()):
                        camera_offset+=event.relative;touch_pan=true;update_view()
                elif not placing_building and moved>TOUCH_DRAG_THRESHOLD and not any_targeting_mode_active() and (touch_unit_start or drag_select_enabled):
                        drag_current=screen_to_world(event.position);overlay_update();update_box_preview()

func find_player_unit_at(pos:Vector2)->Node2D:
        for unit in units:
                if is_instance_valid(unit) and unit.team==local_player_team and unit.health>0 and not unit.sheltered:
                        if Rect2(unit.position-Vector2(11,15),Vector2(22,30)).has_point(pos):return unit
        return null

func find_town_center_at(pos:Vector2)->Node2D:
        for b in team_buildings(local_player_team):
                if is_instance_valid(b) and b.team==local_player_team and b.building_type=="Town Center" and b.health>0 and Rect2(b.position-Vector2(36,42),Vector2(72,84)).has_point(pos):return b
        return null

func find_player_building_at(pos:Vector2)->Node2D:
        for b in team_buildings(local_player_team):
                if is_instance_valid(b) and b.team==local_player_team and b.building_type!="Town Center" and b.health>0 and b.is_complete and Rect2(b.position-Vector2(26,30),Vector2(52,60)).has_point(pos):return b
        return null

func find_resource_node_at(pos:Vector2)->Node2D:
        for node in resource_nodes:
                if is_instance_valid(node) and node.amount>0 and Rect2(node.position-Vector2(19,17),Vector2(38,34)).has_point(pos):return node
        return null

func touch_tap(pos:Vector2)->void:
        if volley_focus_target_mode:
                issue_volley_focus(pos)
                return
        if defend_zone_target_mode:
                issue_defend_zone(pos)
                return
        if protect_target_mode:
                try_issue_protect_building_at(pos)
                return
        if patrol_target_mode:
                patrol_config_tap(pos)
                return
        if pincer_area_target_mode:
                issue_pincer_area_attack(pos)
                return
        if shielded_advance_target_mode:
                issue_shielded_advance(pos)
                return
        if is_instance_valid(rally_setting_building):
                finish_setting_rally_point(pos)
                return
        if siege_tower_unload_mode:
                unload_siege_tower_at(pos)
                return
        if wall_preview_mode:
                var tapped_cell:=world_to_grid(pos)
                if tapped_cell.x<0 or tapped_cell.y<0 or tapped_cell.x>=GRID.x or tapped_cell.y>=GRID.y:
                        help_label.text="Wall preview point is outside the map"
                        return
                # Taps near an existing wall end (or its middle, for a T) snap onto it so walls join at any angle.
                var anchor:=find_wall_anchor(pos)
                var tapped_pos:=grid_to_screen(tapped_cell)
                var tapped_snapped:=false
                if not anchor.is_empty():
                        tapped_pos=anchor["pos"]
                        tapped_snapped=true
                if not wall_preview_has_start:
                        wall_preview_start_cell=tapped_cell
                        wall_preview_end_cell=tapped_cell
                        wall_preview_start_pos=tapped_pos
                        wall_preview_end_pos=tapped_pos
                        wall_preview_start_snapped=tapped_snapped
                        wall_preview_end_snapped=tapped_snapped
                        wall_preview_has_start=true
                        clear_wall_preview_nodes()
                        add_wall_marker(wall_preview_start_pos,wall_preview_start_snapped)
                        help_label.text="Wall: tap the endpoint (snaps to existing walls)" if not tapped_snapped else "Wall start joined to an existing wall — tap the endpoint"
                else:
                        wall_preview_end_cell=tapped_cell
                        wall_preview_end_pos=tapped_pos
                        wall_preview_end_snapped=tapped_snapped
                        update_wall_preview()
                        if not wall_preview_end_snapped:
                                help_label.text="Wall line preview — no resources spent or workers assigned"
                return
        if placing_building:
                if not preview_initialized:
                        placement_cursor_world=pos;preview_initialized=true;update_building_ghost()
                return
        var resource_hit=find_resource_node_at(pos)
        if resource_hit!=null:
                if not selected.is_empty():
                        if mp_client_command("resource_order",{"resource":int(resource_hit.get("net_id"))}):
                                clear_selection()
                                return
                        var result:=issue_resource_order_for_units(resource_hit,selected,local_player_team)
                        clear_selection()
                        mp_show_operation_result(result)
                else:
                        clear_selection()
                        create_selection_frame(resource_hit,Vector2(38,34))
                        help_label.text="Resource selected — select workers to gather"
                return
        var upgrading_target=find_upgrading_building_at(pos)
        if upgrading_target!=null and not selected.is_empty():
                assign_selected_workers_to_upgrade(upgrading_target);return
        var site=find_unfinished_building_at(pos)
        if site!=null and not selected.is_empty():
                # FIX 6: on a client this tap routes through the Host as a
                # validated assign_builders request (site + worker ownership
                # checked server-side); the local loop below stays the
                # offline/host path. Without the gate the client silently
                # "reassigned" replicas the host never learned about.
                if mp_client_command("assign_builders",{"site":int(site.get("net_id")) if is_instance_valid(site) else -1}):return
                var assigned:=false
                for worker in selected:
                        if is_instance_valid(worker) and worker.team==local_player_team:
                                if site.building_type=="Wall" and wall_build_batch.has(site) and wall_batch_index<wall_build_batch.size():
                                        worker.build_target(wall_build_batch[wall_batch_index])
                                        if not wall_batch_workers.has(worker):
                                                wall_batch_workers.append(worker)
                                else:
                                        worker.build_target(site)
                                assigned=true
                if assigned:
                        clear_selection()
                        help_label.text="Builders reassigned to construction!";return
        if site!=null:
                clear_selection();selected_building=site;create_selection_frame(site,Vector2(52,60))
                if is_instance_valid(cancel_build_button):cancel_build_button.visible=true
                if is_instance_valid(demolish_building_button):demolish_building_button.visible=false
                help_label.text="Construction selected — cancel to recover 60% of cost";return
        var tc=find_town_center_at(pos)
        if tc!=null:
                clear_selection();selected_building=tc;create_selection_frame(tc,Vector2(72,84))
                if is_instance_valid(upgrade_town_center_button):upgrade_town_center_button.visible=true
                if is_instance_valid(demolish_building_button):demolish_building_button.visible=false
                if is_instance_valid(recall_workers_button):
                        recall_workers_button.visible=true;recall_workers_button.text="Release Workers" if workers_recalled else "Recall Workers"
                help_label.text="Town Center selected — upgrade to Level 2";return
        var structure=find_player_building_at(pos)
        if structure!=null:
                if structure.building_type=="Keep":
                        close_motivation_center_window()
                        close_archery_range_window()
                        close_building_action_window()
                        clear_selection_frame()
                        if is_instance_valid(selected_building):selected_building.set_range_visible(false)
                        selected_building=null
                        if is_instance_valid(cancel_build_button):cancel_build_button.visible=false
                        if is_instance_valid(demolish_building_button):demolish_building_button.visible=false
                        if is_instance_valid(upgrade_town_center_button):upgrade_town_center_button.visible=false
                        if is_instance_valid(upgrade_building_button):upgrade_building_button.visible=false
                        if is_instance_valid(recall_workers_button):recall_workers_button.visible=false
                else:
                        clear_selection()
                selected_building=structure;create_selection_frame(structure,Vector2(52,60))
                if structure.building_type=="Healing Center":
                        structure.set_range_visible(true)
                        open_healing_center_window();return
                if structure.building_type=="Market":
                        open_market_window();return
                if structure.building_type=="Motivation Center":
                        if is_instance_valid(demolish_building_button):demolish_building_button.visible=true
                        if is_instance_valid(upgrade_building_button):upgrade_building_button.visible=(structure.is_complete and not structure.is_upgrading and structure.building_upgrade_level<2 and find_town_center_level()>=2)
                        open_motivation_center_window();return
                if structure.building_type=="Archery Range":
                        open_archery_range_window();return
                if structure.is_tower():structure.set_range_visible(true)
                open_building_action_window();return
                if is_instance_valid(cancel_build_button):cancel_build_button.visible=false
                if is_instance_valid(demolish_building_button):demolish_building_button.visible=true
                if is_instance_valid(upgrade_building_button):upgrade_building_button.visible=(structure.is_complete and not structure.is_upgrading and structure.building_upgrade_level<2 and find_town_center_level()>=2)
                if structure.is_tower():structure.set_range_visible(true)
                help_label.text="Building selected — demolish or upgrade (Town Center Level 2 unlocks upgrades)";return
        var unit=find_player_unit_at(pos)
        if unit!=null:
                # Detect double-clicks before the Add Units single-click path. This lets
                # the same-type shortcut add a whole group without clearing prior groups.
                var now:=sim_time
                var additive:=add_selection_mode or Input.is_key_pressed(KEY_SHIFT)
                if last_tap_unit==unit and now-last_tap_time<=0.35:
                        select_same_type_on_screen(unit,additive)
                        last_tap_time=-10.0
                        last_tap_unit=null
                        return
                if additive:
                        add_selection(unit)
                        help_label.text="Added unit to selection — %d selected" % selected.size()
                        last_tap_time=now
                        last_tap_unit=unit
                        return
                # C1: double-click on a unit selects every unit of the same type
                # on screen (the classic RTS shortcut).
                last_tap_time=now
                last_tap_unit=unit
                clear_selection()
                add_selection(unit)
                return
        if not selected.is_empty():attack_or_move(pos)
        else:clear_selection()

func overlay_update() -> void:
        var overlay:Node = get_node("SelectionOverlay")
        overlay.set_rect(Rect2(drag_start,drag_current-drag_start).abs())

# Box selection conflict guards (drag-selection phase). Targeting modes own
# taps only: a drag must never wipe the selection the player is aiming with.
func any_targeting_mode_active() -> bool:
        return volley_focus_target_mode or defend_zone_target_mode or protect_target_mode or patrol_target_mode or pincer_area_target_mode or shielded_advance_target_mode or siege_tower_unload_mode or wall_preview_mode or placing_building or is_instance_valid(rally_setting_building)

# Single choke point for "this press belongs to the HUD, not the battlefield".
func is_over_hud(screen_pos:Vector2) -> bool:
        # Every reorganized HUD panel registers itself in hud_hit_panels, so
        # taps over visible interface never leak through to the map.
        for panel in hud_hit_panels:
                if is_instance_valid(panel) and panel.visible and panel.get_global_rect().has_point(screen_pos):return true
        if is_screen_over_placement_controls(screen_pos):return true
        if is_instance_valid(power_bar) and power_bar.get_global_rect().has_point(screen_pos):return true
        return false

func abort_box_drag() -> void:
        get_node("SelectionOverlay").clear_rect()
        clear_box_preview()

func clear_box_preview() -> void:
        for u in box_preview_units:
                if is_instance_valid(u) and not selected.has(u) and u.has_method("set_selected"):u.set_selected(false)
        box_preview_units.clear()

# Live highlight of the units a box release would pick. Uses set_selected so
# the preview looks exactly like the final selection, and restores anything
# the shrinking box leaves behind.
func update_box_preview() -> void:
        var box=Rect2(drag_start,drag_current-drag_start).abs()
        var in_box: Array[Node2D] = []
        for u in units:
                if is_instance_valid(u) and u.team==local_player_team and u.health>0 and not u.sheltered and box.has_point(u.position):
                        in_box.append(u)
                        if not u.selected:u.set_selected(true)
        for u in box_preview_units:
                if is_instance_valid(u) and not in_box.has(u) and not selected.has(u):u.set_selected(false)
        box_preview_units=in_box

func finish_selection(end_pos:Vector2,add_mode:=false) -> void:
        if placing_building:
                abort_box_drag();return
        var box=Rect2(drag_start,end_pos-drag_start).abs()
        if box.size.length()<14.0:
                touch_tap(end_pos)
        else:
                clear_box_preview()
                if not add_mode:clear_selection()
                var picked:=0
                for u in units:
                        if is_instance_valid(u) and u.team==local_player_team and u.health>0 and not u.sheltered and box.has_point(u.position):
                                add_selection(u);picked+=1
                if picked>0:
                        help_label.text=("Added %d units to selection — %d selected"%[picked,selected.size()]) if add_mode else ("%d units selected"%selected.size())
        abort_box_drag();update_status()

func toggle_recall_workers()->void:
        var tc:=selected_building
        if mp_client_command("recall_workers",{"building":mp_entity_id(tc)}):return
        mp_show_operation_result(recall_workers_for_team(local_player_team,tc))

func recall_workers_for_team(team:int,tc:Node2D)->Dictionary:
        if mp_client_world or not mp_valid_building(tc,team,"Town Center"):return mp_operation_result(false,"Select a completed Town Center.")
        var recalled:=bool(tc.get_meta("workers_recalled",false))
        if recalled:
                release_sheltered_workers(tc)
        else:
                recall_workers_into_tc(tc)
        tc.set_meta("workers_recalled",not recalled)
        if selected_building==tc and is_instance_valid(recall_workers_button):
                recall_workers_button.text="Recall Workers" if recalled else "Release Workers"
        update_status()
        return mp_operation_result(true,"Workers released and orders restored." if recalled else "Workers sheltered inside Town Center.")

func recall_workers_into_tc(tc:Node2D)->void:
        if mp_client_world:return
        tc.set_meta("workers_recalled",true)
        for worker in units:
                if not is_instance_valid(worker) or worker.team!=tc.team or worker.soldier_data!=null or worker.health<=0 or worker.sheltered or worker.shelter_pending or worker.shelter_cooldown>0.0:
                        continue
                var active_harvest=worker.harvest_target_node if is_instance_valid(worker.harvest_target_node) else worker.resume_harvest_node
                var saved:Dictionary={
                        "harvest":active_harvest,
                        "build":worker.build_target_site,
                        "upgrade":worker.upgrade_target_building,
                        "target":worker.target,
                        "destination":worker.destination,
                        "position":worker.position,
                        "moving":worker.moving,
                        "was_idle":worker.harvest_target_node==null and worker.storage_target==null and worker.build_target_site==null and worker.upgrade_target_building==null and worker.target==null and worker.carried_amount<=0 and not worker.moving,
                        "carried_amount":worker.carried_amount,
                        "carried_type":worker.carried_type
                }
                worker.shelter_saved_state=saved
                worker.clear_production_assignment()
                if is_instance_valid(worker.upgrade_target_building):
                        worker.upgrade_target_building.unregister_upgrade_worker(worker)
                worker.harvest_target_node=null
                worker.resume_harvest_node=null
                worker.storage_target=null
                worker.build_target_site=null
                worker.upgrade_target_building=null
                worker.target=null
                worker.moving=false
                worker.path_pending=false
                worker.route=PackedVector2Array()
                worker.shelter_pending=true
                worker.shelter_tc=tc
                worker.visible=true
                worker.destination=tc.position
                worker.set_route(tc.position)
                worker.moving=true


func release_sheltered_workers(tc:Node2D)->void:
        if mp_client_world:return
        tc.set_meta("workers_recalled",false)
        for worker in units:
                if not is_instance_valid(worker) or worker.team!=tc.team or worker.soldier_data!=null or worker.shelter_tc!=tc or (not worker.sheltered and not worker.shelter_pending):
                        continue
                worker.shelter_pending=false
                worker.shelter_tc=null
                worker.sheltered=false
                worker.visible=true
                worker.position=tc.position+Vector2((worker.spawn_index%5)*8-16,24)
                var saved=worker.shelter_saved_state
                worker.shelter_saved_state={}
                worker.carried_amount=int(saved.get("carried_amount",worker.carried_amount))
                worker.carried_type=str(saved.get("carried_type",worker.carried_type))
                var harvest=saved.get("harvest")
                var build=saved.get("build")
                var upgrade=saved.get("upgrade")
                var old_target=saved.get("target")
                if is_instance_valid(build) and not build.is_complete:
                        worker.build_target(build)
                elif is_instance_valid(upgrade) and upgrade.is_upgrading:
                        worker.upgrade_target(upgrade)
                elif is_instance_valid(harvest) and harvest.amount>0:
                        worker.harvest_target(harvest)
                elif is_instance_valid(old_target) and old_target.health>0:
                        worker.attack_target(old_target)
                elif int(saved.get("carried_amount",0))>0:
                        worker.return_to_storage()
                elif bool(saved.get("moving",false)):
                        worker.destination=saved.get("destination",worker.position)
                        worker.moving=true
                        worker.set_route(worker.destination)
                else:
                        worker.destination=saved.get("position",worker.position)
                        if worker.position.distance_to(worker.destination)>18.0:
                                worker.moving=true
                                worker.set_route(worker.destination)
                        else:
                                worker.moving=false
                                worker.path_pending=false
                                worker.route=PackedVector2Array()

func town_center_destroyed(tc:Node2D)->void:
        if not is_instance_valid(tc):return
        # A1 (phase 13): a Town Center falling ends the match. The result is
        # judged from the LOCAL team's perspective: its own TC is defeat, the
        # hostile TC is victory (default local team 0 keeps the classic PvE
        # semantics: player TC = defeat, enemy TC handled in enemy_building_destroyed).
        if match_end_enabled and not match_over:
                end_match("defeat" if tc.team==local_player_team else "victory")
        if bool(tc.get_meta("workers_recalled",false)):
                release_sheltered_workers(tc)
        if is_instance_valid(recall_workers_button):
                recall_workers_button.visible=false
                recall_workers_button.text="Recall Workers"

func clear_selection() -> void:
        close_motivation_center_window()
        close_archery_range_window()
        close_building_action_window()
        clear_selection_frame()
        # Force-hide selection rings for every player worker, not only the selected list.
        # This prevents stale visual selection if the list and unit state become desynchronized.
        for u in units:
                if is_instance_valid(u) and u.team==local_player_team and u.has_method("set_selected"):
                        u.set_selected(false)
        selected.clear()
        add_selection_mode=false
        if is_instance_valid(add_selection_mode_button):add_selection_mode_button.text="Add Units: OFF"
        siege_tower_unload_mode=false
        active_siege_tower=null
        refresh_shield_wall_button()
        refresh_shielded_advance_button()
        refresh_siege_tower_buttons()
        refresh_defend_zone_button()
        refresh_protect_building_button()
        refresh_patrol_button()
        if is_instance_valid(selected_building):
                selected_building.set_range_visible(false)
        selected_building=null
        if is_instance_valid(cancel_build_button):cancel_build_button.visible=false
        if is_instance_valid(demolish_building_button):demolish_building_button.visible=false
        if is_instance_valid(upgrade_town_center_button):upgrade_town_center_button.visible=false
        if is_instance_valid(upgrade_building_button):upgrade_building_button.visible=false
        if is_instance_valid(recall_workers_button):recall_workers_button.visible=false
        update_status()

func clear_selection_frame()->void:
        if is_instance_valid(selected_frame):selected_frame.queue_free()
        selected_frame=null

func create_selection_frame(target:Node2D,frame_size:Vector2)->void:
        clear_selection_frame()
        var frame:=Line2D.new()
        frame.width=2.2
        frame.default_color=Color(1.0,0.88,0.25,1.0)
        frame.points=PackedVector2Array([Vector2(-frame_size.x/2,-frame_size.y/2),Vector2(frame_size.x/2,-frame_size.y/2),Vector2(frame_size.x/2,frame_size.y/2),Vector2(-frame_size.x/2,frame_size.y/2),Vector2(-frame_size.x/2,-frame_size.y/2)])
        frame.position=target.position;frame.z_index=15;add_child(frame);selected_frame=frame

func is_screen_over_placement_controls(screen_pos:Vector2)->bool:
        if is_instance_valid(minimap) and minimap.get_global_rect().has_point(screen_pos):return true
        for button in [preview_confirm_button,preview_cancel_button,shield_wall_button,shielded_advance_button,pincer_flank_button,volley_focus_button,phalanx_button,fighting_retreat_button,siege_escort_button,hold_button,add_selection_mode_button,siege_tower_load_button,siege_tower_unload_button,drag_select_button,defend_zone_button,protect_building_button,patrol_button]:
                if is_instance_valid(button) and button.visible and button.get_global_rect().has_point(screen_pos):return true
        return false

func is_point_on_preview(pos:Vector2)->bool:
        return is_instance_valid(building_ghost) and Rect2(building_ghost.position-Vector2(26,30),Vector2(52,60)).has_point(pos)

func toggle_idle_unit_menu()->void:
        if is_instance_valid(idle_menu_scroll):
                idle_menu_scroll.visible=not idle_menu_scroll.visible

func select_idle_units(unit_type:String)->void:
        clear_selection()
        for u in units:
                if not is_instance_valid(u) or u.team!=local_player_team or u.health<=0 or u.sheltered or u.shelter_pending:
                        continue
                if u.moving or u.path_pending:
                        continue
                if is_instance_valid(u.target) or is_instance_valid(u.harvest_target_node) or is_instance_valid(u.resume_harvest_node) or is_instance_valid(u.storage_target) or is_instance_valid(u.build_target_site) or is_instance_valid(u.upgrade_target_building) or is_instance_valid(u.production_target_building):
                        continue
                if unit_type=="workers":
                        if u.soldier_data!=null:continue
                else:
                        if u.soldier_data==null:continue
                        if unit_type!="all" and u.soldier_data.unit_id!=unit_type:continue
                add_selection(u)
        update_status()
        var label_text="idle workers" if unit_type=="workers" else "idle soldiers" if unit_type=="all" else "idle "+unit_type
        help_label.text="Selected %d %s" % [selected.size(),label_text]
        if is_instance_valid(idle_menu_scroll):idle_menu_scroll.visible=false

func toggle_add_selection_mode()->void:
        add_selection_mode=not add_selection_mode
        if is_instance_valid(add_selection_mode_button):
                add_selection_mode_button.text="Add Units: ON" if add_selection_mode else "Add Units: OFF"
        help_label.text="Add Units mode: tap soldiers one by one to combine them." if add_selection_mode else "Add Units mode disabled."
        refresh_shielded_advance_button()

# HUD master switch for the drag box-selection gesture. OFF (default)
# keeps the empty-ground drag as a camera pan; ON turns that same gesture
# into a unit-selection rectangle for mouse and touch alike. Never
# touches taps, unit-started drags, targeting modes or building placement.
func toggle_drag_select()->void:
        drag_select_enabled=not drag_select_enabled
        if is_instance_valid(drag_select_button):
                drag_select_button.text=I18NScript.t("drag_select_on") if drag_select_enabled else I18NScript.t("drag_select_off")
        help_label.text=I18NScript.t("drag_select_enabled_msg") if drag_select_enabled else I18NScript.t("drag_select_disabled_msg")

func add_selection(u:Node2D) -> void:
        if not selected.has(u):
                selected.append(u)
                u.set_selected(true)
        refresh_shield_wall_button()
        refresh_shielded_advance_button()
        refresh_volley_focus_button()
        refresh_siege_tower_buttons()
        refresh_defend_zone_button()
        refresh_protect_building_button()
        refresh_patrol_button()
        update_status()

func get_selected_volley_focus_units()->Array[Node2D]:
        return VolleyFocusFormationScript.collect_ranged_units(selected,local_player_team)

func refresh_volley_focus_button()->void:
        _set_tactical_team(local_player_team)
        if not is_instance_valid(volley_focus_button):return
        var ranged:=get_selected_volley_focus_units()
        volley_focus_button.visible=ranged.size()>=VOLLEY_FOCUS_MIN_UNITS or not pending_volley_focus.is_empty()
        if volley_focus_target_mode:volley_focus_button.text="Volley Focus: SELECT AREA"
        elif not pending_volley_focus.is_empty():volley_focus_button.text="Volley Focus: ACTIVE"
        else:volley_focus_button.text="Volley Focus (6+)"

func get_volley_focus_targeting_units()->Array[Node2D]:
        if not pending_volley_focus.is_empty():
                return VolleyFocusFormationScript.collect_ranged_units(pending_volley_focus.get("participants",[]),local_player_team)
        return get_selected_volley_focus_units()

func begin_volley_focus_targeting()->void:
        var participants:=get_volley_focus_targeting_units()
        if participants.size()<VOLLEY_FOCUS_MIN_UNITS:
                help_label.text="Volley Focus requires at least 6 Archers or Crossbowmen."
                return
        # Keep the previous circle and order intact until a replacement area is accepted.
        volley_focus_target_mode=true
        refresh_volley_focus_button()
        help_label.text="Tap a new enemy or ground point to reposition the Volley Focus circle."

func issue_volley_focus(center:Vector2)->void:
        if mp_client_command("volley",{"pos":center}):return
        var participants:=get_volley_focus_targeting_units()
        if participants.size()<VOLLEY_FOCUS_MIN_UNITS:
                volley_focus_target_mode=false
                refresh_volley_focus_button()
                update_volley_focus_overlay()
                help_label.text="Volley Focus requires at least 6 living Archers or Crossbowmen."
                return
        var explicit_target:Node2D=null
        var nearest_target_distance:=58.0
        var volley_hostile:=hostile_team_of(local_player_team)
        for candidate in units:
                if is_instance_valid(candidate) and candidate.team==volley_hostile and candidate.health>0:
                        var candidate_distance:=candidate.position.distance_to(center)
                        if candidate_distance<nearest_target_distance:
                                nearest_target_distance=candidate_distance
                                explicit_target=candidate
        for structure in team_buildings(volley_hostile):
                if is_instance_valid(structure) and structure.health>0:
                        var structure_distance:float=structure.position.distance_to(center)
                        if structure_distance<nearest_target_distance:
                                nearest_target_distance=structure_distance
                                explicit_target=structure
        var targets:Array[Node2D]=[]
        if explicit_target!=null:
                var army_center:=Vector2.ZERO
                for unit in participants:army_center+=unit.position
                army_center/=float(participants.size())
                var direction:Vector2=(explicit_target.position-army_center).normalized()
                if direction.length()<0.1:direction=Vector2.RIGHT
                center=explicit_target.position+direction*VOLLEY_FOCUS_RADIUS
                targets.append(explicit_target)
        else:
                # FIX 3: target collection is team-relative - the issuing
                # team's perspective decides which units and WHICH BUILDING
                # ROSTER are hostile. The old call hardcoded friendly team 0
                # and the enemy_buildings roster, so a Team 1 volley could
                # never find targets on its own.
                targets=VolleyFocusFormationScript.collect_targets(units,team_buildings(volley_hostile),local_player_team,center,VOLLEY_FOCUS_RADIUS)
        if targets.is_empty():
                volley_focus_target_mode=false
                refresh_volley_focus_button()
                update_volley_focus_overlay()
                help_label.text="No enemy units or buildings inside the selected bombardment circle. Previous Volley Focus order preserved."
                return
        var assignments:Dictionary=VolleyFocusFormationScript.build_assignments(participants,targets,center,VOLLEY_FOCUS_RADIUS,VOLLEY_FOCUS_RING_MARGIN)
        if assignments.size()!=participants.size():
                volley_focus_target_mode=false
                refresh_volley_focus_button()
                update_volley_focus_overlay()
                help_label.text="Target is out of range from outside the circle. Previous Volley Focus order preserved."
                return
        var group_id:=next_formation_group_id
        next_formation_group_id+=1
        var destinations:Dictionary={}
        for unit in participants:
                var assignment:Dictionary=assignments[unit]
                unit.volley_focus_managed=true
                unit.formation_group_id=group_id
                unit.target=null
                unit.harvest_target_node=null
                unit.storage_target=null
                unit.build_target_site=null
                unit.upgrade_target_building=null
                unit.destination=assignment["position"]
                unit.moving=true
                unit.set_route(unit.destination)
                destinations[unit]=unit.destination
        volley_focus_target_mode=false
        volley_focus_center=center
        volley_focus_visible=true
        pending_volley_focus={"participants":participants.duplicate(),"targets":targets.duplicate(),"assignments":assignments,"destinations":destinations,"group_id":group_id,"phase":"moving","elapsed":0.0}
        update_volley_focus_overlay()
        refresh_volley_focus_button()
        help_label.text="Volley Focus: moving %d ranged units to firing positions outside the circle." % participants.size()

func process_pending_volley_focus(delta:float)->void:
        for team in [0,1]:
                if (_pending_volley_focus_by_team.get(team,{})).is_empty():continue
                _set_tactical_team(team)
                _process_pending_volley_focus_for_team(delta)
        _set_tactical_team(local_player_team)

func _process_pending_volley_focus_for_team(delta:float)->void:
        if pending_volley_focus.is_empty() or volley_focus_target_mode:return
        var participants:Array=pending_volley_focus.get("participants",[])
        var assignments:Dictionary=pending_volley_focus.get("assignments",{})
        var destinations:Dictionary=pending_volley_focus.get("destinations",{})
        if str(pending_volley_focus.get("phase","moving"))=="fired":
                pending_volley_focus["elapsed"]=float(pending_volley_focus.get("elapsed",0.0))+delta
                if float(pending_volley_focus["elapsed"])>=0.8:
                        # One synchronized volley is only the opening shot: the
                        # formation now sustains fire until the range is clear.
                        pending_volley_focus["phase"]="sustained"
                        pending_volley_focus["elapsed"]=0.0
                        pending_volley_focus["sustain_idle"]=0.0
                        pending_volley_focus["effects_refresh"]=0.0
                        # Full roster of the formation: dead participants are
                        # pruned from participants while firing, but they must
                        # still be released when the formation ends.
                        pending_volley_focus["roster"]=(pending_volley_focus["participants"] as Array).duplicate()
                        if is_instance_valid(help_label):help_label.text="Volley Focus: sustaining fire until the area is cleared."
                        alert_center.push(I18NScript.t("alert_volley_sustaining"),volley_focus_center,Color(1.0,0.86,0.25),"volley_sustain",12.0,sim_time)
                return
        if str(pending_volley_focus.get("phase","moving"))=="sustained":
                process_sustained_volley_focus(delta)
                return
        pending_volley_focus["elapsed"]=float(pending_volley_focus.get("elapsed",0.0))+delta
        if float(pending_volley_focus["elapsed"])>35.0:
                cancel_volley_focus("Volley Focus could not assemble in time; the order was cancelled.")
                return
        var all_arrived:=true
        for unit in participants:
                if not is_instance_valid(unit) or unit.health<=0 or not unit.volley_focus_managed:
                        cancel_volley_focus("A participating archer was lost; Volley Focus cancelled.")
                        return
                if not unit.moving and not unit.path_pending and unit.position.distance_to(volley_focus_center)<VOLLEY_FOCUS_RADIUS:
                        cancel_volley_focus("A firing position crossed into the bombardment circle; Volley Focus cancelled.")
                        return
                if unit.moving or unit.path_pending or not destinations.has(unit) or unit.position.distance_to(destinations[unit])>12.0:all_arrived=false
        if not all_arrived:return
        for unit in participants:
                var assignment:Dictionary=assignments.get(unit,{})
                var target:Node2D=assignment.get("target")
                if not is_instance_valid(target) or target.health<=0 or unit.position.distance_to(target.position)>unit.effective_attack_range():
                        cancel_volley_focus("A target moved or left firing range before the volley. Choose another area.")
                        return
        # H5: open the formal Volley Focus effect window (+10% attack range,
        # +25% damage vs unarmored) and book the tactic as the volley fires, so
        # these very projectiles already carry the damage bonus.
        start_volley_focus_combat_effects(0,participants)
        for unit in participants:
                var target:Node2D=assignments[unit]["target"]
                var projectile:Node2D=Node2D.new()
                projectile.set_script(ProjectileScript)
                projectile.set("target",target)
                # M2: volley projectiles carry the tactical damage multiplier at
                # launch like every other ranged attack path.
                projectile.set("damage",roundi(float(unit.get_damage_for_target(target))*float(get_tactical_attack_damage_multiplier(unit,target))))
                projectile.set("attacker_team",unit.team)
                projectile.set("attacker",unit)
                projectile.set("speed",420.0)
                projectile.position=unit.position+Vector2(0,-6)
                add_child(projectile)
                unit.attack_timer=unit.attack_cooldown
        pending_volley_focus["phase"]="fired"
        pending_volley_focus["elapsed"]=0.0
        help_label.text="Volley Focus: %d arrows launched simultaneously." % participants.size()

# Sustained fire: keep the formation in its firing positions and keep shooting
# every enemy within weapon range until the range is clear. Dead participants
# are pruned instead of cancelling the order; the formation dissolves the
# moment fewer than 6 soldiers remain (the Volley Focus requirement). While it
# holds, the H5 effect window (+10% range, +25% damage vs unarmored) is kept
# open so every sustained arrow carries the same bonus as the first volley.
func process_sustained_volley_focus(delta:float)->void:
        var participants:Array=pending_volley_focus.get("participants",[])
        var alive:Array=[]
        for unit in participants:
                if is_instance_valid(unit) and unit.health>0 and unit.volley_focus_managed:alive.append(unit)
        if alive.size()!=participants.size():pending_volley_focus["participants"]=alive
        if alive.size()<VOLLEY_FOCUS_MIN_UNITS:
                finish_volley_focus("Volley Focus dissolved: fewer than %d ranged units remain." % VOLLEY_FOCUS_MIN_UNITS)
                return
        pending_volley_focus["elapsed"]=float(pending_volley_focus.get("elapsed",0.0))+delta
        pending_volley_focus["sustain_idle"]=float(pending_volley_focus.get("sustain_idle",0.0))+delta
        pending_volley_focus["effects_refresh"]=float(pending_volley_focus.get("effects_refresh",0.0))+delta
        if float(pending_volley_focus["effects_refresh"])>=VOLLEY_SUSTAIN_EFFECT_REFRESH:
                pending_volley_focus["effects_refresh"]=0.0
                start_volley_focus_combat_effects(0,alive)
        if float(pending_volley_focus["elapsed"])>=VOLLEY_SUSTAIN_MAX_SECONDS:
                finish_volley_focus("Volley Focus: sustained fire ended after %d seconds." % int(VOLLEY_SUSTAIN_MAX_SECONDS))
                return
        var fired_any:=false
        for unit in alive:
                if unit.attack_timer>0.0:continue
                var target:Node2D=find_sustained_volley_target(unit)
                if target==null:continue
                var projectile:Node2D=Node2D.new()
                projectile.set_script(ProjectileScript)
                projectile.set("target",target)
                # M2: sustained projectiles carry the tactical damage multiplier
                # at launch exactly like the synchronized opening volley.
                projectile.set("damage",roundi(float(unit.get_damage_for_target(target))*float(get_tactical_attack_damage_multiplier(unit,target))))
                projectile.set("attacker_team",unit.team)
                projectile.set("attacker",unit)
                projectile.set("speed",420.0)
                projectile.position=unit.position+Vector2(0,-6)
                add_child(projectile)
                unit.attack_timer=unit.attack_cooldown
                fired_any=true
        if fired_any:pending_volley_focus["sustain_idle"]=0.0
        if float(pending_volley_focus["sustain_idle"])>=VOLLEY_SUSTAIN_IDLE_SECONDS:
                finish_volley_focus("Volley Focus complete: no enemy is left inside firing range.")

# Nearest living enemy within the unit's weapon range; enemies inside the
# bombardment circle are preferred so the focus stays on the selected area.
func find_sustained_volley_target(unit:Node2D)->Node2D:
        var best_inside:Node2D=null
        var best_inside_distance:=INF
        var best_any:Node2D=null
        var best_any_distance:=INF
        for source in [units,enemy_buildings]:
                for candidate in source:
                        if not is_instance_valid(candidate) or candidate.health<=0:continue
                        if candidate.team==unit.team:continue
                        if source==enemy_buildings and candidate.has_method("is_terrain_work") and candidate.is_terrain_work():continue
                        var distance:float=unit.position.distance_to(candidate.position)
                        if distance>unit.effective_attack_range():continue
                        if distance<best_any_distance:
                                best_any_distance=distance
                                best_any=candidate
                        if candidate.position.distance_to(volley_focus_center)<=VOLLEY_FOCUS_RADIUS and distance<best_inside_distance:
                                best_inside_distance=distance
                                best_inside=candidate
        if best_inside!=null:return best_inside
        return best_any

# H5: Volley Focus used to be pure theater - the ring, the slots and the
# synchronized volley - while the two combat effects promised by its definition
# (immediate_effects: +10% attack range, +25% damage vs unarmored for
# participating ranged units, 8s) were never applied anywhere and the tactic
# never went through tactic_manager. Called at volley fire time on both sides:
# opens the per-unit effect window consumed by unit.effective_attack_range()
# and unit.get_damage_for_target(), and books the tactic for its formal 8s
# duration. Units already reserved by another tactic are skipped for booking
# (start_tactic is all-or-nothing) but still receive the effect window.
func start_volley_focus_combat_effects(team_id:int,participants:Array)->void:
        var bookable:Array=[]
        for unit in participants:
                if is_instance_valid(unit) and int(unit.get("health"))>0 and not tactic_manager.is_unit_reserved(unit):
                        bookable.append(unit)
        if not bookable.is_empty():
                tactic_manager.start_tactic("volley_focus",team_id,bookable,8.0,{})
        for unit in participants:
                if is_instance_valid(unit) and unit.has_method("begin_volley_focus_effect"):
                        unit.begin_volley_focus_effect(8.0)

func notify_volley_focus_manual_order(unit:Node2D)->void:
        if not pending_volley_focus.is_empty() and pending_volley_focus.get("participants",[]).has(unit):
                cancel_volley_focus("A new unit order cancelled Volley Focus.")
        elif pending_volley_focus.is_empty() and volley_focus_visible:
                volley_focus_visible=false
                update_volley_focus_overlay()

func cancel_volley_focus(message:String="Volley Focus cancelled.") -> void:
        var participants:Array=pending_volley_focus.get("participants",[])
        for unit in participants:
                if not is_instance_valid(unit):continue
                unit.volley_focus_managed=false
                unit.formation_group_id=-1
                unit.moving=false
                unit.path_pending=false
                unit.route=PackedVector2Array()
                unit.route_index=0
                unit.target=null
                unit.destination=unit.position
        pending_volley_focus.clear()
        volley_focus_target_mode=false
        volley_focus_visible=false
        update_volley_focus_overlay()
        refresh_volley_focus_button()
        if is_instance_valid(help_label):help_label.text=message

func finish_volley_focus(message:String="")->void:
        # Release every soldier that ever joined the formation, including
        # participants pruned as dead during sustained fire.
        var release_list:Array=pending_volley_focus.get("roster",pending_volley_focus.get("participants",[]))
        # E9 (phase 20): the outcome becomes a live alert, not just a log line.
        var alive_count:int=0
        for unit in release_list:
                if is_instance_valid(unit) and unit.health>0:alive_count+=1
        if alive_count>0 and alive_count<VOLLEY_FOCUS_MIN_UNITS:
                alert_center.push(I18NScript.t("alert_volley_dissolved"),Vector2.ZERO,Color(1.0,0.5,0.35),"volley_dissolved",12.0,sim_time)
        elif not pending_volley_focus.is_empty():
                alert_center.push(I18NScript.t("alert_volley_complete"),Vector2.ZERO,Color(0.5,1.0,0.6),"volley_complete",12.0,sim_time)
        for unit in release_list:
                if is_instance_valid(unit):
                        unit.volley_focus_managed=false
                        unit.formation_group_id=-1
        pending_volley_focus.clear()
        # Keep the selected bombardment radius visible after the synchronized volley.
        update_volley_focus_overlay()
        refresh_volley_focus_button()
        if message!="" and is_instance_valid(help_label):help_label.text=message

func update_volley_focus_overlay()->void:
        if not is_instance_valid(volley_focus_overlay):return
        if volley_focus_visible:volley_focus_overlay.call("show_area",volley_focus_center,VOLLEY_FOCUS_RADIUS)
        else:volley_focus_overlay.call("clear_area")


# ------------------------------------------------------- Defend Position
# The Defend Position army command. Button -> tap the map -> a square zone
# (440x440) appears and stays visible while the command is active; the selected
# combat units take balanced square slots inside it (FormationLayoutsScript),
# engage every enemy that enters the zone automatically, may fight anywhere
# INSIDE the zone but never chase past its boundary, and after each fight the
# survivors reorganize into a fresh square that matches their new count.
# Everything reuses the existing movement (move_to_formation discipline +
# slot book + maintenance), the existing combat chain and the shared targeting
# mode plumbing - there is no duplicate movement or combat system here.
func defend_zone_rect()->Rect2:
        return Rect2(defend_zone_center-Vector2(DEFEND_ZONE_HALF,DEFEND_ZONE_HALF),Vector2(DEFEND_ZONE_HALF*2.0,DEFEND_ZONE_HALF*2.0))

func defend_zone_contains(pos:Vector2)->bool:
        return not active_defend_zone.is_empty() and defend_zone_rect().has_point(pos)

func refresh_defend_zone_button()->void:
        _set_tactical_team(local_player_team)
        if not is_instance_valid(defend_zone_button):return
        defend_zone_button.visible=not selected_combat_units().is_empty() or defend_zone_target_mode or not active_defend_zone.is_empty()
        if defend_zone_target_mode:defend_zone_button.text=I18NScript.t("defend_zone_tap")
        elif not active_defend_zone.is_empty():defend_zone_button.text=I18NScript.t("defend_zone_active")
        else:defend_zone_button.text=I18NScript.t("defend_zone_btn")

func begin_defend_zone_targeting()->void:
        if not active_defend_zone.is_empty():
                cancel_defend_zone(I18NScript.t("defend_zone_cancelled"))
                return
        if any_targeting_mode_active():
                help_label.text=I18NScript.t("defend_zone_mode_busy")
                return
        if selected_combat_units().is_empty():
                help_label.text=I18NScript.t("defend_zone_need_units")
                return
        defend_zone_target_mode=true
        refresh_defend_zone_button()
        help_label.text=I18NScript.t("defend_zone_tap_msg")

func defend_zone_send_to_slot(unit:Node2D,slot:Vector2,group_id:int)->void:
        # defend_slot is refreshed BEFORE the march is issued so the system's
        # own move_to_formation never reads as a manual order in the notify.
        unit.defend_slot=slot
        unit.move_to_formation(slot,group_id)

func defend_zone_inset_clamp(p:Vector2)->Vector2:
        var rect:=defend_zone_rect()
        return Vector2(clampf(p.x,rect.position.x+12.0,rect.end.x-12.0),clampf(p.y,rect.position.y+12.0,rect.end.y-12.0))

func issue_defend_zone(center:Vector2)->void:
        if mp_client_command("defend",{"pos":center}):return
        defend_zone_target_mode=false
        var participants:=selected_combat_units()
        if participants.is_empty():
                refresh_defend_zone_button()
                help_label.text=I18NScript.t("defend_zone_need_units")
                return
        # Keep the square on the battlefield: clamp the center into the map's
        # axis-aligned bounding box (the four grid corners).
        var corners:=[grid_to_screen(Vector2i(0,0)),grid_to_screen(Vector2i(GRID.x-1,0)),grid_to_screen(Vector2i(0,GRID.y-1)),grid_to_screen(Vector2i(GRID.x-1,GRID.y-1))]
        var min_corner:Vector2=corners[0]
        var max_corner:Vector2=corners[0]
        for corner in corners:
                min_corner=min_corner.min(corner)
                max_corner=max_corner.max(corner)
        center=Vector2(clampf(center.x,min_corner.x+DEFEND_ZONE_HALF*0.5,max_corner.x-DEFEND_ZONE_HALF*0.5),clampf(center.y,min_corner.y+DEFEND_ZONE_HALF*0.5,max_corner.y-DEFEND_ZONE_HALF*0.5))
        # defend_zone_center MUST be set before the slot loop below:
        # defend_zone_inset_clamp() clamps into defend_zone_rect(), which is
        # centered on defend_zone_center - assigning it afterwards silently
        # clamped every slot into a square around (0, 0) instead.
        defend_zone_center=center
        var slots:Dictionary=FormationLayoutsScript.square_defense_slots(participants,center,DEFEND_ZONE_HALF)
        var group_id:=next_formation_group_id
        next_formation_group_id+=1
        for unit in participants:
                if not slots.has(unit):continue
                # One zone command per unit: taking the defend square releases
                # the unit from any active Protect Building roster first.
                detach_unit_from_protect_zone(unit)
                # ...and from any active Patrol route (the route belongs to
                # this soldier alone; the zone command takes over).
                detach_unit_from_patrol_route(unit)
                var slot:Vector2=defend_zone_inset_clamp(unit.get_free_destination(slots[unit]))
                unit.target=null
                unit.harvest_target_node=null
                unit.storage_target=null
                unit.build_target_site=null
                unit.upgrade_target_building=null
                unit.defend_zone_managed=true
                unit.defend_zone_center=center
                unit.defend_zone_half=DEFEND_ZONE_HALF
                defend_zone_send_to_slot(unit,slot,group_id)
        defend_zone_visible=true
        active_defend_zone={"participants":participants.duplicate(),"roster":participants.duplicate(),"slots":{},"group_id":group_id,"settle_timer":0.0}
        for unit in participants:
                if is_instance_valid(unit):active_defend_zone["slots"][unit]=unit.defend_slot
        update_defend_zone_overlay()
        refresh_defend_zone_button()
        help_label.text=I18NScript.tf("defend_zone_issued",[participants.size()])

func notify_defend_zone_manual_order(unit:Node2D,destination:Vector2)->void:
        if not is_instance_valid(unit):return
        if not active_defend_zone.is_empty():
                var participants:Array=active_defend_zone.get("participants",[])
                if participants.has(unit):
                        # System marches (initial issue, drift maintenance, regroup) always aim
                        # exactly at the recorded slot; anything else is a player order.
                        if destination.distance_to(unit.defend_slot)<=2.0:return
                        cancel_defend_zone(I18NScript.t("defend_zone_cancelled_manual"))
                        return
        # Protect Building shares the same unit-side hook: an explicit player
        # order ends the guarding command too (system marches aim at the slot
        # and stay silent, exactly like above).
        if not active_protect_zone.is_empty():
                var guards:Array=active_protect_zone.get("participants",[])
                if guards.has(unit):
                        if destination.distance_to(unit.defend_slot)<=2.0:return
                        cancel_protect_building(I18NScript.t("protect_building_cancelled_manual"))

func cancel_defend_zone(message:String="")->void:
        var release_list:Array=active_defend_zone.get("roster",active_defend_zone.get("participants",[]))
        for unit in release_list:
                if not is_instance_valid(unit):continue
                unit.defend_zone_managed=false
                unit.defend_slot=Vector2.ZERO
                unit.defend_zone_center=Vector2.ZERO
                unit.defend_zone_half=0.0
                unit.formation_group_id=-1
                formation_slot_book.erase(unit)
        active_defend_zone.clear()
        defend_zone_target_mode=false
        defend_zone_visible=false
        update_defend_zone_overlay()
        refresh_defend_zone_button()
        if message!="" and is_instance_valid(help_label):help_label.text=message

# ------------------------------------------------- shared zone-command combat core
# ONE combat orchestration serves BOTH zone commands (Defend Position and
# Protect Building): target-loss drops, the engagement allocator and the
# post-combat settle timer live here exactly once. The two commands differ
# only in where the square sits, which slot layout fills it and when the
# command ends - never in how units fight.
func zone_command_rect(center:Vector2,half:float)->Rect2:
        return Rect2(center-Vector2(half,half),Vector2(half*2.0,half*2.0))

func zone_command_drop_lost_target(unit:Node2D,rect:Rect2)->void:
        # A target that leaves the square is dropped at once: defenders never
        # chase past the boundary, they march back to their slot instead.
        # A dead enemy is freed at once: release the defender BEFORE the typed
        # read below. A freed reference compares EQUAL to null (so a plain
        # `!= null` guard never catches it) but still aborts the typed Node2D
        # assignment, which killed the whole processor - the drop logic, the
        # allocator and the regroup timer - every frame until the next full
        # reset. typeof() is the only reliable freed-state probe here
        # (Godot 4 semantics).
        if typeof(unit.target) == TYPE_OBJECT and not is_instance_valid(unit.target):
                unit.target=null
                if not unit.moving and not unit.path_pending:
                        unit.destination=unit.defend_slot
                        unit.moving=true
                        unit.set_route(unit.defend_slot)
        var current_target:Node2D=unit.target
        if current_target!=null and is_instance_valid(current_target) and current_target.health>0 and not rect.has_point(current_target.position):
                unit.target=null
                if not unit.moving and not unit.path_pending:
                        unit.destination=unit.defend_slot
                        unit.moving=true
                        unit.set_route(unit.defend_slot)

func zone_command_allocate_engagements(alive:Array,rect:Rect2)->void:
        # Engagement allocator: every enemy inside the square gets exactly one
        # defender, the nearest idle one (stable roster order, no RNG).
        var engaged:Dictionary={}
        for unit in alive:
                var fight_target:Node2D=unit.target
                if fight_target!=null and is_instance_valid(fight_target) and fight_target.health>0:engaged[fight_target]=true
        var zone_hostile:=hostile_team_of(local_player_team)
        for enemy in units:
                if not is_instance_valid(enemy) or enemy.team!=zone_hostile or enemy.health<=0 or enemy.sheltered:continue
                if not rect.has_point(enemy.position):continue
                if engaged.has(enemy):continue
                var best:Node2D=null
                var best_distance:=INF
                for unit in alive:
                        if unit.target!=null or unit.moving or unit.path_pending or unit.hold_position:continue
                        if unit.soldier_data==null or unit.is_general:continue
                        if unit.sheltered or unit.shelter_pending:continue
                        if unit.soldier_data.unit_id in DEFEND_ZONE_ENGAGE_EXCLUDED:continue
                        var distance:float=unit.position.distance_to(enemy.position)
                        if distance<best_distance:
                                best_distance=distance
                                best=unit
                if best!=null:
                        best.defend_zone_engage(enemy)
                        engaged[enemy]=true

func zone_command_settle_fired(state:Dictionary,delta:float,alive:Array,rect:Rect2)->bool:
        # After combat: when no enemy remains inside the square and every
        # defender has settled, the idle window completes and the caller runs
        # its own reorganize (square block vs four-side guard ring).
        var enemies_inside:=false
        var settle_hostile:=hostile_team_of(local_player_team)
        for enemy in units:
                if is_instance_valid(enemy) and enemy.team==settle_hostile and enemy.health>0 and not enemy.sheltered and rect.has_point(enemy.position):
                        enemies_inside=true
                        break
        var all_idle:=not enemies_inside
        if all_idle:
                for unit in alive:
                        if unit.target!=null or unit.moving or unit.path_pending:
                                all_idle=false
                                break
        if not all_idle:
                state["settle_timer"]=0.0
                return false
        state["settle_timer"]=float(state.get("settle_timer",0.0))+delta
        if float(state["settle_timer"])>=DEFEND_REGROUP_IDLE_SECONDS:
                state["settle_timer"]=0.0
                return true
        return false

func process_active_defend_zone(delta:float)->void:
        for team in [0,1]:
                if (_active_defend_zone_by_team.get(team,{})).is_empty():continue
                _set_tactical_team(team)
                _process_active_defend_zone_for_team(delta)
        _set_tactical_team(local_player_team)

func _process_active_defend_zone_for_team(delta:float)->void:
        if active_defend_zone.is_empty():return
        var participants:Array=active_defend_zone.get("participants",[])
        var alive:Array=[]
        for unit in participants:
                if is_instance_valid(unit) and unit.health>0 and unit.defend_zone_managed:alive.append(unit)
        if alive.size()!=participants.size():active_defend_zone["participants"]=alive
        if alive.is_empty():
                cancel_defend_zone(I18NScript.t("defend_zone_all_dead"))
                return
        var rect:=zone_command_rect(defend_zone_center,DEFEND_ZONE_HALF)
        for unit in alive:
                zone_command_drop_lost_target(unit,rect)
        zone_command_allocate_engagements(alive,rect)
        if zone_command_settle_fired(active_defend_zone,delta,alive,rect):
                reorganize_defend_zone_formation()

func reorganize_defend_zone_formation()->void:
        var alive:Array=active_defend_zone.get("participants",[])
        var group_id:int=int(active_defend_zone.get("group_id",-1))
        var slots:Dictionary=FormationLayoutsScript.square_defense_slots(alive,defend_zone_center,DEFEND_ZONE_HALF)
        var moved:=0
        var booked:Dictionary={}
        for unit in alive:
                if not is_instance_valid(unit) or unit.health<=0 or not slots.has(unit):continue
                var slot:Vector2=defend_zone_inset_clamp(unit.get_free_destination(slots[unit]))
                booked[unit]=slot
                if unit.position.distance_to(slot)>4.0:
                        defend_zone_send_to_slot(unit,slot,group_id)
                        moved+=1
                else:
                        unit.defend_slot=slot
        active_defend_zone["slots"]=booked
        if moved>0 and is_instance_valid(help_label):help_label.text=I18NScript.t("defend_zone_regrouped")

func update_defend_zone_overlay()->void:
        if not is_instance_valid(defend_zone_overlay):return
        if defend_zone_visible:defend_zone_overlay.call("show_square",defend_zone_center,DEFEND_ZONE_HALF)
        else:defend_zone_overlay.call("clear_square")


# ======================================================================
# Protect Building army command
# The same zone-command state machine as Defend Position (the unit-side
# defend_zone_* fields, the shared combat core above and the shared overlay
# class), but the square is centered on a friendly BUILDING: its half-extent
# adapts to the building's footprint plus fighting room, the guards take the
# four-side ring slots (FormationLayoutsScript.building_guard_slots), the
# command ends safely when the building falls, and every rule of the defend
# system still applies - guards never leave the square, engage every enemy
# inside it, never chase past the boundary, and reorganize around the
# building after each fight. No duplicate movement or combat system.
# ======================================================================
func protect_building_half_extent(structure:Node2D)->float:
        # The tap hit rects of the two building families (52x60 -> 30, and the
        # Town Center's 72x84 -> 42): the zone must clear the real footprint.
        return 42.0 if str(structure.get("building_type"))=="Town Center" else 30.0

func protect_zone_half_for(building_half:float,guard_count:int)->float:
        # Slightly larger than the footprint, plus room for the guard ring:
        # ring distance + half the row spread + a 26 px inside margin. The
        # ring rule mirrors building_guard_slots() exactly (the +44 term keeps
        # perpendicular-side corner slots >=30 px apart), so the zone the game
        # sizes and the slots the layout computes can never drift apart.
        var per_side:=maxi(1,ceili(float(maxi(1,guard_count))/4.0))
        var base_spread:=float(per_side-1)*FormationLayoutsScript.SLOT_SPACING*0.5
        var ring:=maxf(building_half+PROTECT_ZONE_RING_GAP,base_spread+44.0)
        return minf(PROTECT_ZONE_MAX_HALF,maxf(building_half+PROTECT_ZONE_MARGIN,ring+base_spread+26.0))

func protect_zone_rect()->Rect2:
        var structure:Node2D=active_protect_zone.get("building",null)
        var center:Vector2=structure.position if is_instance_valid(structure) else protect_zone_center
        return zone_command_rect(center,float(active_protect_zone.get("half",0.0)))

func protect_zone_contains(pos:Vector2)->bool:
        return not active_protect_zone.is_empty() and protect_zone_rect().has_point(pos)

func refresh_protect_building_button()->void:
        _set_tactical_team(local_player_team)
        if not is_instance_valid(protect_building_button):return
        protect_building_button.visible=not selected_combat_units().is_empty() or protect_target_mode or not active_protect_zone.is_empty()
        if protect_target_mode:protect_building_button.text=I18NScript.t("protect_building_tap")
        elif not active_protect_zone.is_empty():protect_building_button.text=I18NScript.t("protect_building_active")
        else:protect_building_button.text=I18NScript.t("protect_building_btn")

func begin_protect_building_targeting()->void:
        if not active_protect_zone.is_empty():
                cancel_protect_building(I18NScript.t("protect_building_cancelled"))
                return
        if any_targeting_mode_active():
                help_label.text=I18NScript.t("protect_building_mode_busy")
                return
        if selected_combat_units().is_empty():
                help_label.text=I18NScript.t("protect_building_need_units")
                return
        protect_target_mode=true
        refresh_protect_building_button()
        help_label.text=I18NScript.t("protect_building_tap_msg")

func try_issue_protect_building_at(pos:Vector2)->void:
        # The player taps a friendly building: the Town Center counts too (the
        # generic finder excludes it), unfinished sites do not.
        var structure:Node2D=find_town_center_at(pos)
        if structure==null:structure=find_player_building_at(pos)
        if structure==null:
                help_label.text=I18NScript.t("protect_building_no_building")
                return
        issue_protect_building(structure)

func detach_unit_from_defend_zone(unit:Node2D)->void:
        var saved_tactical:=_tactical_team
        if is_instance_valid(unit):_set_tactical_team(int(unit.team))
        _detach_unit_from_defend_zone_for_team(unit)
        _set_tactical_team(saved_tactical)

func _detach_unit_from_defend_zone_for_team(unit:Node2D)->void:
        # One zone command per unit: when Protect Building takes over a
        # defender, the defend roster must forget it (roster included, so a
        # later defend cancel can never wipe the new protect state).
        if active_defend_zone.is_empty():return
        var participants:Array=active_defend_zone.get("participants",[])
        if not participants.has(unit):return
        participants.erase(unit)
        active_defend_zone["participants"]=participants
        if active_defend_zone.has("slots"):active_defend_zone["slots"].erase(unit)
        var roster:Array=active_defend_zone.get("roster",[])
        if roster.has(unit):roster.erase(unit);active_defend_zone["roster"]=roster

func detach_unit_from_protect_zone(unit:Node2D)->void:
        if not is_instance_valid(unit):return
        var saved_tactical:=_tactical_team
        _set_tactical_team(int(unit.team))
        _detach_unit_from_protect_zone_for_team(unit)
        _set_tactical_team(saved_tactical)

func _detach_unit_from_protect_zone_for_team(unit:Node2D)->void:
        if active_protect_zone.is_empty():return
        var participants:Array=active_protect_zone.get("participants",[])
        if not participants.has(unit):return
        participants.erase(unit)
        active_protect_zone["participants"]=participants
        if active_protect_zone.has("slots"):active_protect_zone["slots"].erase(unit)
        var roster:Array=active_protect_zone.get("roster",[])
        if roster.has(unit):roster.erase(unit);active_protect_zone["roster"]=roster

func issue_protect_building(structure:Node2D)->void:
        if mp_client_command("protect",{"building":int(structure.get("net_id")) if is_instance_valid(structure) else -1}):return
        protect_target_mode=false
        var participants:=selected_combat_units()
        refresh_protect_building_button()
        if participants.is_empty():
                help_label.text=I18NScript.t("protect_building_need_units")
                return
        if not is_instance_valid(structure) or int(structure.get("health"))<=0:
                help_label.text=I18NScript.t("protect_building_no_building")
                return
        var center:Vector2=structure.position
        var building_half:float=protect_building_half_extent(structure)
        var zone_half:float=protect_zone_half_for(building_half,participants.size())
        var slots:Dictionary=FormationLayoutsScript.building_guard_slots(participants,center,zone_half,building_half)
        var group_id:=next_formation_group_id
        next_formation_group_id+=1
        for unit in participants:
                if not slots.has(unit):continue
                # The square belongs to this building alone: take the unit out
                # of any other zone command before handing it over.
                detach_unit_from_defend_zone(unit)
                # ...and out of any active Patrol route.
                detach_unit_from_patrol_route(unit)
                var slot:Vector2=zone_command_inset_clamp(unit.get_free_destination(slots[unit]),center,zone_half)
                unit.target=null
                unit.harvest_target_node=null
                unit.storage_target=null
                unit.build_target_site=null
                unit.upgrade_target_building=null
                unit.defend_zone_managed=true
                unit.defend_zone_center=center
                unit.defend_zone_half=zone_half
                defend_zone_send_to_slot(unit,slot,group_id)
        protect_zone_center=center
        protect_zone_half=zone_half
        protect_zone_building_half=building_half
        active_protect_zone={"participants":participants.duplicate(),"roster":participants.duplicate(),"slots":{},"group_id":group_id,"settle_timer":0.0,"building":structure,"half":zone_half,"building_half":building_half}
        for unit in participants:
                if is_instance_valid(unit):active_protect_zone["slots"][unit]=unit.defend_slot
        protect_zone_visible=true
        update_protect_zone_overlay()
        refresh_protect_building_button()
        help_label.text=I18NScript.tf("protect_building_issued",[participants.size(),str(structure.get("building_type"))])

func zone_command_inset_clamp(p:Vector2,center:Vector2,half:float)->Vector2:
        # Shared inset clamp: keeps every slot (and its unit) inside the
        # command's own square, whatever the zone geometry is.
        var rect:=zone_command_rect(center,half)
        return Vector2(clampf(p.x,rect.position.x+12.0,rect.end.x-12.0),clampf(p.y,rect.position.y+12.0,rect.end.y-12.0))

func cancel_protect_building(message:String="")->void:
        var release_list:Array=active_protect_zone.get("roster",active_protect_zone.get("participants",[]))
        for unit in release_list:
                if not is_instance_valid(unit):continue
                unit.defend_zone_managed=false
                unit.defend_slot=Vector2.ZERO
                unit.defend_zone_center=Vector2.ZERO
                unit.defend_zone_half=0.0
                unit.formation_group_id=-1
                formation_slot_book.erase(unit)
        active_protect_zone.clear()
        protect_target_mode=false
        protect_zone_visible=false
        update_protect_zone_overlay()
        refresh_protect_building_button()
        if message!="" and is_instance_valid(help_label):help_label.text=message

func process_active_protect_zone(delta:float)->void:
        for team in [0,1]:
                if (_active_protect_zone_by_team.get(team,{})).is_empty():continue
                _set_tactical_team(team)
                _process_active_protect_zone_for_team(delta)
        _set_tactical_team(local_player_team)

func _process_active_protect_zone_for_team(delta:float)->void:
        if active_protect_zone.is_empty():return
        # The command lives and dies with the building: any destruction path
        # (combat damage, demolish, cancelled construction) frees or empties
        # the node, and the surviving guards return to normal player control.
        var structure:Node2D=active_protect_zone.get("building",null)
        if structure==null or not is_instance_valid(structure) or int(structure.get("health"))<=0 or bool(structure.get("death_notified")):
                cancel_protect_building(I18NScript.t("protect_building_destroyed"))
                return
        var participants:Array=active_protect_zone.get("participants",[])
        var alive:Array=[]
        for unit in participants:
                if is_instance_valid(unit) and unit.health>0 and unit.defend_zone_managed:alive.append(unit)
        if alive.size()!=participants.size():active_protect_zone["participants"]=alive
        if alive.is_empty():
                cancel_protect_building(I18NScript.t("protect_building_all_dead"))
                return
        var rect:=zone_command_rect(protect_zone_center,protect_zone_half)
        for unit in alive:
                zone_command_drop_lost_target(unit,rect)
        zone_command_allocate_engagements(alive,rect)
        if zone_command_settle_fired(active_protect_zone,delta,alive,rect):
                reorganize_protect_building_formation()

func reorganize_protect_building_formation()->void:
        var alive:Array=active_protect_zone.get("participants",[])
        var group_id:int=int(active_protect_zone.get("group_id",-1))
        var slots:Dictionary=FormationLayoutsScript.building_guard_slots(alive,protect_zone_center,protect_zone_half,protect_zone_building_half)
        var moved:=0
        var booked:Dictionary={}
        for unit in alive:
                if not is_instance_valid(unit) or unit.health<=0 or not slots.has(unit):continue
                var slot:Vector2=zone_command_inset_clamp(unit.get_free_destination(slots[unit]),protect_zone_center,protect_zone_half)
                booked[unit]=slot
                if unit.position.distance_to(slot)>4.0:
                        defend_zone_send_to_slot(unit,slot,group_id)
                        moved+=1
                else:
                        unit.defend_slot=slot
        active_protect_zone["slots"]=booked
        if moved>0 and is_instance_valid(help_label):help_label.text=I18NScript.t("protect_building_regrouped")

func update_protect_zone_overlay()->void:
        if not is_instance_valid(protect_zone_overlay):return
        if protect_zone_visible:protect_zone_overlay.call("show_square",protect_zone_center,protect_zone_half,protect_zone_building_half)
        else:protect_zone_overlay.call("clear_square")


# ======================================================================
# Patrol army command
# The player selects combat units, presses Patrol, taps Point A and then
# Point B: the soldiers march back and forth between the two points
# forever, engaging only hostiles that enter their small engagement
# circle (anchored where each fight started) and never chasing past it.
# The movement/combat control lives on the unit (unit.gd patrol_step /
# patrol_enforce) and reuses the standard march, path-finding and attack
# chains - there is no duplicate movement or combat system here. The game
# side owns the HUD flow, the roster lifecycle, the shared route overlay
# and the manual-order cancellation, exactly like the zone commands above.
# ======================================================================
func refresh_patrol_button()->void:
        _set_tactical_team(local_player_team)
        if not is_instance_valid(patrol_button):return
        patrol_button.visible=not selected_combat_units().is_empty() or patrol_target_mode or not active_patrol.is_empty()
        if patrol_target_mode:patrol_button.text=I18NScript.t("patrol_tap_a") if not patrol_point_a_set else I18NScript.t("patrol_tap_b")
        elif not active_patrol.is_empty():patrol_button.text=I18NScript.t("patrol_active")
        else:patrol_button.text=I18NScript.t("patrol_btn")

func begin_patrol_targeting()->void:
        if not active_patrol.is_empty():
                cancel_patrol_route(I18NScript.t("patrol_cancelled"))
                return
        if any_targeting_mode_active():
                help_label.text=I18NScript.t("patrol_mode_busy")
                return
        if selected_combat_units().is_empty():
                help_label.text=I18NScript.t("patrol_need_units")
                return
        patrol_target_mode=true
        patrol_point_a_set=false
        refresh_patrol_button()
        help_label.text=I18NScript.t("patrol_tap_msg")

func cancel_patrol_config(message:String="")->void:
        patrol_target_mode=false
        patrol_point_a_set=false
        refresh_patrol_button()
        update_patrol_route_overlay()
        if message!="" and is_instance_valid(help_label):help_label.text=message

# Configuration taps: the first tap places Point A (already visible), the
# second places Point B and issues the route. Two too-close taps are
# rejected so the route can never collapse onto a single point.
func patrol_config_tap(pos:Vector2)->void:
        if not patrol_point_a_set:
                patrol_point_a=pos
                patrol_point_a_set=true
                refresh_patrol_button()
                update_patrol_route_overlay()
                help_label.text=I18NScript.t("patrol_point_b_msg")
                return
        if pos.distance_to(patrol_point_a)<PATROL_MIN_POINT_DISTANCE:
                help_label.text=I18NScript.t("patrol_points_too_close")
                return
        var point_b:Vector2=pos
        var point_a:Vector2=patrol_point_a
        patrol_point_a_set=false
        issue_patrol_route(point_a,point_b)

func issue_patrol_route(point_a:Vector2,point_b:Vector2)->void:
        if mp_client_command("patrol",{"a":point_a,"b":point_b}):return
        patrol_target_mode=false
        var participants:=selected_combat_units()
        refresh_patrol_button()
        if participants.is_empty():
                help_label.text=I18NScript.t("patrol_need_units")
                return
        var group_id:=next_formation_group_id
        next_formation_group_id+=1
        for unit in participants:
                # One route command per unit: joining the patrol releases the
                # soldier from any active zone command roster first.
                detach_unit_from_defend_zone(unit)
                detach_unit_from_protect_zone(unit)
                unit.target=null
                unit.harvest_target_node=null
                unit.storage_target=null
                unit.build_target_site=null
                unit.upgrade_target_building=null
                unit.start_patrol_route(point_a,point_b)
        # Unified group speed: the whole file marches at the slowest member's
        # base speed (per-unit terrain/slow/rally multipliers still apply on
        # top, so every soldier keeps its own movement mechanics).
        var group_speed:=INF
        for unit in participants:
                group_speed=minf(group_speed,float(unit.speed))
        if group_speed==INF or group_speed<=0.0:group_speed=120.0
        for unit in participants:
                # Take over at once: the first waypoint march is a system
                # march aimed exactly at the recorded waypoint, so the
                # manual-order notify stays silent.
                unit.move_to(unit.patrol_waypoint,false)
                unit.speed_cap=group_speed
        active_patrol={"participants":participants.duplicate(),"roster":participants.duplicate(),"point_a":point_a,"point_b":point_b,"group_id":group_id,
                # Organized march state: shared progress along the current
                # leg's arc (0..1), the leg index (0 = A->B, 1 = B->A on the
                # opposite arc), the arc length used to convert spacing into
                # progress, the unified speed, and the slot-pack size so any
                # roster change repacks the rows of three exactly once.
                "march_leg":0,"march_t":0.0,"march_hold":0.0,
                "leg_len":UnitScript.patrol_leg_length(point_a,point_b,0),
                "group_speed":group_speed,"slot_count":-1}
        assign_patrol_slots(participants)
        update_patrol_route_overlay()
        refresh_patrol_button()
        help_label.text=I18NScript.tf("patrol_issued",[participants.size()])

# Pack the marching file: order the alive patrollers front-to-back along the
# current leg's arc (deterministic tie-break on spawn_index, never instance
# ids) and hand out slots - three soldiers per row, the remainder walks the
# short row behind. Called on issue and whenever the roster changes, so
# deaths and detachments automatically reorganize the survivors.
func assign_patrol_slots(alive:Array)->void:
        if active_patrol.is_empty():return
        var leg:=int(active_patrol.get("march_leg",0))
        var point_a:Vector2=active_patrol.get("point_a",Vector2.ZERO)
        var point_b:Vector2=active_patrol.get("point_b",Vector2.ZERO)
        var ordered:=alive.duplicate()
        ordered.sort_custom(func(x,y):
                var tx:=UnitScript.patrol_progress(point_a,point_b,leg,x.position)
                var ty:=UnitScript.patrol_progress(point_a,point_b,leg,y.position)
                if tx!=ty:return tx>ty
                return int(x.spawn_index)<int(y.spawn_index))
        var index:=0
        for unit in ordered:
                unit.patrol_slot=index
                index+=1
        active_patrol["slot_count"]=alive.size()

func detach_unit_from_patrol_route(unit:Node2D)->void:
        # FIX 3: the detachment targets the DEAD UNIT'S team route, whichever
        # context this runs under (unit death, manual order, takeover).
        if not is_instance_valid(unit):return
        var saved_tactical:=_tactical_team
        _set_tactical_team(int(unit.team))
        _detach_unit_from_patrol_route_for_team(unit)
        _set_tactical_team(saved_tactical)

func _detach_unit_from_patrol_route_for_team(unit:Node2D)->void:
        if active_patrol.is_empty():return
        var participants:Array=active_patrol.get("participants",[])
        if not participants.has(unit):return
        unit.end_patrol()
        participants.erase(unit)
        active_patrol["participants"]=participants
        var roster:Array=active_patrol.get("roster",[])
        if roster.has(unit):roster.erase(unit);active_patrol["roster"]=roster

# A participant that received a player order (move/attack through
# unit.move_to / attack_target) or was picked up by another command leaves
# the route alone; the rest of the squad keeps patrolling. The route's own
# system marches aim exactly at the unit's current waypoint and stay silent.
func notify_patrol_manual_order(unit:Node2D,order_point:Vector2)->void:
        if not is_instance_valid(unit):return
        var saved_tactical:=_tactical_team
        _set_tactical_team(int(unit.team))
        _notify_patrol_manual_order_for_team(unit,order_point)
        _set_tactical_team(saved_tactical)

func _notify_patrol_manual_order_for_team(unit:Node2D,order_point:Vector2)->void:
        if active_patrol.is_empty():return
        var participants:Array=active_patrol.get("participants",[])
        if not participants.has(unit):return
        if order_point.distance_to(unit.patrol_waypoint)<=24.0:return
        detach_unit_from_patrol_route(unit)
        if is_instance_valid(help_label):help_label.text=I18NScript.t("patrol_cancelled_manual")

func cancel_patrol_route(message:String="")->void:
        var release_list:Array=active_patrol.get("roster",active_patrol.get("participants",[]))
        for unit in release_list:
                if not is_instance_valid(unit):continue
                unit.end_patrol()
        active_patrol.clear()
        patrol_target_mode=false
        patrol_point_a_set=false
        update_patrol_route_overlay()
        refresh_patrol_button()
        if message!="" and is_instance_valid(help_label):help_label.text=message

func process_active_patrol_route(delta:float)->void:
        for team in [0,1]:
                if (_active_patrol_by_team.get(team,{})).is_empty():continue
                _set_tactical_team(team)
                _process_active_patrol_route_for_team(delta)
        _set_tactical_team(local_player_team)

func _process_active_patrol_route_for_team(delta:float)->void:
        if active_patrol.is_empty():return
        var participants:Array=active_patrol.get("participants",[])
        var alive:Array=[]
        for unit in participants:
                if is_instance_valid(unit) and unit.health>0 and unit.patrol_active:alive.append(unit)
        if alive.size()!=participants.size():active_patrol["participants"]=alive
        if alive.is_empty():
                cancel_patrol_route(I18NScript.t("patrol_all_released"))
                return
        # Roster changed (death, detachment): repack the survivors into rows
        # of three and refresh the unified speed from the remaining members.
        if alive.size()!=int(active_patrol.get("slot_count",-1)):
                assign_patrol_slots(alive)
                var refreshed:=INF
                for unit in alive:
                        refreshed=minf(refreshed,float(unit.speed))
                if refreshed<INF and refreshed>0.0:active_patrol["group_speed"]=refreshed
        # Advance the shared march progress along the current leg's arc at the
        # unified group speed. The pin hold parks the file exactly on the pin
        # for one beat, then flips onto the opposite arc - the two curved legs
        # connect at A and B, so the turn reads as one continuous oval route.
        var hold:float=float(active_patrol.get("march_hold",0.0))
        if hold>0.0:
                hold-=delta
                if hold<=0.0:
                        var next_leg:=int(active_patrol.get("march_leg",0))+1
                        active_patrol["march_leg"]=next_leg
                        active_patrol["march_t"]=0.0
                        active_patrol["march_hold"]=0.0
                        active_patrol["leg_len"]=UnitScript.patrol_leg_length(active_patrol.get("point_a",Vector2.ZERO),active_patrol.get("point_b",Vector2.ZERO),next_leg)
                else:
                        active_patrol["march_hold"]=hold
                return
        var leg_len:float=maxf(float(active_patrol.get("leg_len",1.0)),1.0)
        var speed:float=maxf(0.0,float(active_patrol.get("group_speed",120.0)))
        # The file's pace follows the terrain under the marching body itself,
        # exactly like the marchers' own ground factor does. The pace samples
        # the route point plus its lane cross-section and along-route
        # neighbours, taking the SLOWEST patch: mud under any column slows
        # the whole oval together instead of the progress line running away
        # from soldiers that are wading through it.
        var leg:int=int(active_patrol.get("march_leg",0))
        var march_now:float=float(active_patrol.get("march_t",0.0))
        var arc_pos:Vector2=UnitScript.patrol_arc_point(active_patrol.get("point_a",Vector2.ZERO),active_patrol.get("point_b",Vector2.ZERO),leg,march_now)
        var tangent:Vector2=UnitScript.patrol_arc_tangent(active_patrol.get("point_a",Vector2.ZERO),active_patrol.get("point_b",Vector2.ZERO),leg,march_now)
        var normal:Vector2=Vector2(-tangent.y,tangent.x)
        var pace:float=speed
        for probe in [arc_pos,arc_pos+normal*26.0,arc_pos-normal*26.0,arc_pos+tangent*40.0,arc_pos-tangent*40.0]:
                pace=minf(pace,speed*terrain_speed_factor_at(probe))
        var march_t:float=march_now+pace*delta/leg_len
        if march_t>=1.0:
                active_patrol["march_t"]=1.0
                active_patrol["march_hold"]=PATROL_PIN_HOLD
        else:
                active_patrol["march_t"]=march_t

func update_patrol_route_overlay()->void:
        _set_tactical_team(local_player_team)
        if not is_instance_valid(patrol_route_overlay):return
        if not active_patrol.is_empty():
                var route_a:Vector2=active_patrol.get("point_a",Vector2.ZERO)
                var route_b:Vector2=active_patrol.get("point_b",Vector2.ZERO)
                # The route is the oval: two opposite arcs sharing the pins.
                patrol_route_overlay.call("show_route",route_a,route_b,
                        UnitScript.patrol_arc_polyline(route_a,route_b,0),
                        UnitScript.patrol_arc_polyline(route_a,route_b,1))
        elif patrol_target_mode and patrol_point_a_set:
                patrol_route_overlay.call("show_pending",patrol_point_a)
        else:
                patrol_route_overlay.call("clear_route")


func get_selected_shielded_advance_units()->Dictionary:
        var shields:Array[Node2D]=[]
        var ranged:Array[Node2D]=[]
        for unit in selected:
                if not is_instance_valid(unit) or unit.team!=local_player_team or unit.health<=0 or unit.soldier_data==null:
                        continue
                if unit.soldier_data.unit_id=="large_shield_bearer":
                        shields.append(unit)
                elif unit.soldier_data.unit_id in ["archer","crossbowman"]:
                        ranged.append(unit)
        return {"shields":shields,"ranged":ranged}

func refresh_shielded_advance_button()->void:
        _set_tactical_team(local_player_team)
        if not is_instance_valid(shielded_advance_button):return
        var composition:=get_selected_shielded_advance_units()
        var shields:Array=composition["shields"]
        var ranged:Array=composition["ranged"]
        var has_valid_selection:=shields.size()>=2 and ranged.size()>=2
        shielded_advance_button.visible=has_valid_selection or shielded_advance_enabled
        if shielded_advance_target_mode:
                shielded_advance_button.text="Shielded Advance: SELECT POINT"
        else:
                shielded_advance_button.text="Shielded Advance: ON" if shielded_advance_enabled else "Shielded Advance: OFF"
        refresh_pincer_flank_button()

func get_selected_pincer_flank_composition()->Dictionary:
        var definition:Dictionary=TacticDefinitionsScript.get_definition("pincer_flank")
        var validation:Dictionary=TacticRequirementValidatorScript.validate(definition,selected,0)
        if not bool(validation.get("valid",false)):return {}
        var groups:Dictionary=validation.get("group_matches",{})
        var center:Array=groups.get("infantry_center",[])
        var left:Array=groups.get("left_cavalry_wing",[])
        var right:Array=groups.get("right_cavalry_wing",[])
        if center.size()<2 or left.size()<2 or right.size()<2:return {}
        var participants:Array=validation.get("participants",[])
        for unit in participants:
                if tactic_manager.is_unit_reserved(unit):return {}
        return {"center":center,"left":left,"right":right,"participants":participants}


func refresh_pincer_flank_button()->void:
        _set_tactical_team(local_player_team)
        if is_instance_valid(pincer_flank_button):
                var composition:=get_selected_pincer_flank_composition()
                pincer_flank_button.visible=not composition.is_empty() or not active_pincer_flank.is_empty() or not pending_pincer_flank.is_empty()
                if not active_pincer_flank.is_empty():pincer_flank_button.text="Pincer Flank: ON"
                elif not pending_pincer_flank.is_empty():pincer_flank_button.text="Pincer Flank: FORMING"
                else:pincer_flank_button.text="Pincer Flank: OFF"
        if is_instance_valid(pincer_attack_area_button):
                pincer_attack_area_button.visible=not active_pincer_flank.is_empty() and pending_pincer_flank.is_empty()
                if pincer_area_target_mode:pincer_attack_area_button.text="Pincer Area: TAP MAP"
                elif not pincer_area_targets.is_empty():pincer_attack_area_button.text="Pincer Area: ACTIVE"
                else:pincer_attack_area_button.text="Pincer Area: SELECT"
        refresh_volley_focus_button()


func toggle_pincer_flank()->void:
        if mp_client_command("formation",{"kind":"pincer_flank"}):return
        if not active_pincer_flank.is_empty() or not pending_pincer_flank.is_empty():
                cancel_pincer_flank()
                help_label.text="Pincer Flank OFF: normal unit control restored."
                return
        var composition:=get_selected_pincer_flank_composition()
        if composition.is_empty():
                help_label.text="Select at least 2 infantry and 2 cavalry on each wing."
                return
        var participants:Array=composition["participants"]
        var center:Array=composition["center"]
        var all_cavalry:Array=[]
        all_cavalry.append_array(composition["left"])
        all_cavalry.append_array(composition["right"])
        var anchor:=Vector2.ZERO
        for unit in participants:anchor+=unit.position
        anchor/=float(participants.size())
        var forward:=Vector2.RIGHT
        var wings:Dictionary=PincerFlankFormationScript.split_cavalry_wings(all_cavalry,anchor,forward)
        if wings.is_empty():
                help_label.text="Pincer Flank requires at least two cavalry on each wing."
                return
        var left:Array=wings["left"]
        var right:Array=wings["right"]
        var layout:Dictionary=PincerFlankFormationScript.build_layout(center,left,right,anchor,forward)
        if layout.is_empty():
                help_label.text="Pincer Flank could not arrange the selected units."
                return
        var positions:Dictionary=layout["positions"]
        var safe_positions:Dictionary={}
        for unit in participants:
                if not is_instance_valid(unit) or unit.health<=0 or not positions.has(unit):
                        help_label.text="Pincer Flank could not use a selected unit."
                        return
                safe_positions[unit]=unit.get_free_destination(positions[unit])
        if not PincerFlankFormationScript.positions_are_separated(safe_positions):
                help_label.text="Pincer Flank slots overlap. Move the army to open ground first."
                return
        var group_id:=next_formation_group_id
        next_formation_group_id+=1
        var destinations:Dictionary={}
        for unit in participants:
                unit.move_to_formation(safe_positions[unit],group_id)
                destinations[unit]=unit.destination
        pending_pincer_flank={"center":center.duplicate(),"left":layout["left_cavalry"].duplicate(),"right":layout["right_cavalry"].duplicate(),"participants":participants.duplicate(),"destinations":destinations,"forward":forward,"group_id":group_id,"elapsed":0.0}
        help_label.text="Pincer Flank ON: infantry center, cavalry on both wings. Issue a move or attack order."
        refresh_pincer_flank_button()


func begin_pincer_area_targeting()->void:
        if active_pincer_flank.is_empty() or not pending_pincer_flank.is_empty():
                help_label.text="Pincer Flank must be fully assembled first."
                return
        if not pincer_area_targets.is_empty():
                help_label.text="The current Pincer attack-area order is still running."
                return
        # A new selection starts with no visible area; the map tap chooses its center.
        pincer_area_visible=false
        update_pincer_attack_area_overlay()
        pincer_area_target_mode=true
        refresh_pincer_flank_button()
        help_label.text="Tap the map to choose the center of the Pincer attack area (radius 220)."


func issue_pincer_area_attack(center:Vector2)->void:
        pincer_area_target_mode=false
        var targets:Array[Node2D]=PincerAttackAreaScript.collect_enemy_units_in_radius(units,local_player_team,center,PINCER_AREA_RADIUS)
        if targets.is_empty():
                pincer_area_visible=false
                pincer_area_targets.clear()
                pincer_area_target_index=0
                update_pincer_attack_area_overlay()
                refresh_pincer_flank_button()
                help_label.text="No enemy soldiers inside this area. The formation did not move."
                return
        pincer_area_center=center
        pincer_area_targets=targets
        pincer_area_target_index=0
        pincer_area_visible=true
        update_pincer_attack_area_overlay()
        refresh_pincer_flank_button()
        help_label.text="Pincer area selected: %d enemy soldiers queued." % targets.size()
        process_pincer_area_queue()


func process_pincer_area_queue()->void:
        for team in [0,1]:
                var pending_state:Variant=_pending_pincer_flank_by_team.get(team,{})
                if (pending_state if pending_state is Dictionary else {}).is_empty():continue
                _set_tactical_team(team)
                _process_pincer_area_queue_for_team()
        _set_tactical_team(local_player_team)

func _process_pincer_area_queue_for_team()->void:
        if pincer_area_targets.is_empty():return
        if active_pincer_flank.is_empty():
                clear_pincer_attack_area()
                return
        var current_target:Node2D=active_pincer_flank.get("target")
        if is_instance_valid(current_target) and current_target.health>0:return
        if tactic_manager.is_tactic_active("pincer_flank",_tactical_team) or pincer_tactic_group_id>=0:return
        while pincer_area_target_index<pincer_area_targets.size():
                var next_target:Node2D=pincer_area_targets[pincer_area_target_index]
                pincer_area_target_index+=1
                if not is_instance_valid(next_target) or next_target.health<=0:continue
                if issue_pincer_formation_attack(next_target):
                        help_label.text="Pincer area attack: engaging enemy %d of %d." % [pincer_area_target_index,pincer_area_targets.size()]
                        return
                help_label.text="Could not approach one enemy in the selected area; continuing to the next target."
        clear_pincer_attack_area()


func clear_pincer_attack_area()->void:
        pincer_area_target_mode=false
        pincer_area_targets.clear()
        pincer_area_target_index=0
        pincer_area_visible=false
        update_pincer_attack_area_overlay()
        refresh_pincer_flank_button()


func issue_pincer_formation_move(target_pos:Vector2)->bool:
        if active_pincer_flank.is_empty():return false
        var participants:Array=active_pincer_flank.get("participants",[])
        var center:Array=active_pincer_flank.get("center",[])
        var left:Array=active_pincer_flank.get("left",[])
        var right:Array=active_pincer_flank.get("right",[])
        var group_id:=int(active_pincer_flank.get("group_id",-1))
        if participants.is_empty() or group_id<0:return false
        var current_center:=Vector2.ZERO
        for unit in participants:
                if not is_instance_valid(unit) or unit.health<=0:return false
                current_center+=unit.position
        current_center/=float(participants.size())
        var forward:Vector2=(target_pos-current_center).normalized()
        if forward.length()<0.1:forward=active_pincer_flank.get("forward",Vector2.RIGHT)
        var layout:Dictionary=PincerFlankFormationScript.build_layout(center,left,right,target_pos,forward)
        if layout.is_empty():return false
        var positions:Dictionary=layout["positions"]
        var safe_positions:Dictionary={}
        for unit in participants:
                if not positions.has(unit):return false
                safe_positions[unit]=unit.get_free_destination(positions[unit])
        if not PincerFlankFormationScript.positions_are_separated(safe_positions):return false
        var destinations:Dictionary={}
        for unit in participants:
                unit.target=null
                unit.move_to_formation(safe_positions[unit],group_id)
                destinations[unit]=unit.destination
        active_pincer_flank["destinations"]=destinations
        active_pincer_flank["forward"]=forward
        active_pincer_flank["target"]=null
        active_pincer_flank["cavalry_release_timer"]=-1.0
        pincer_flank_monitor.clear()
        help_label.text="Pincer Flank moving: center and both wings are keeping formation."
        return true


func issue_pincer_formation_attack(enemy:Node2D)->bool:
        if active_pincer_flank.is_empty() or not is_instance_valid(enemy) or enemy.health<=0:return false
        var participants:Array=active_pincer_flank.get("participants",[])
        var center:Array=active_pincer_flank.get("center",[])
        var left:Array=active_pincer_flank.get("left",[])
        var right:Array=active_pincer_flank.get("right",[])
        var group_id:=int(active_pincer_flank.get("group_id",-1))
        if center.size()<2 or participants.is_empty() or group_id<0:return false
        var current_center:=Vector2.ZERO
        for unit in participants:
                if not is_instance_valid(unit) or unit.health<=0:return false
                current_center+=unit.position
        current_center/=float(participants.size())
        var forward:Vector2=(enemy.position-current_center).normalized()
        if forward.length()<0.1:forward=active_pincer_flank.get("forward",Vector2.RIGHT)
        var layout:Dictionary=PincerFlankFormationScript.build_layout(center,left,right,enemy.position,forward)
        if layout.is_empty():return false
        var positions:Dictionary=layout["positions"]
        var safe_positions:Dictionary={}
        for unit in participants:
                if not positions.has(unit):return false
                safe_positions[unit]=unit.get_free_destination(positions[unit])
        if not PincerFlankFormationScript.positions_are_separated(safe_positions):return false
        var destinations:Dictionary={}
        for unit in participants:
                unit.target=null
                unit.move_to_formation(safe_positions[unit],group_id)
                destinations[unit]=unit.destination
        pincer_flank_monitor.clear()
        if not pincer_flank_monitor.begin_formation(_tactical_team,center,left,right):return false
        active_pincer_flank["destinations"]=destinations
        active_pincer_flank["forward"]=forward
        active_pincer_flank["target"]=enemy
        active_pincer_flank["attack_pending"]=true
        active_pincer_flank["cavalry_release_timer"]=-1.0
        help_label.text="Pincer attack approach: the whole formation is taking its positions before infantry engages."
        return true


func process_pending_pincer_flank(delta:float)->void:
        for team in [0,1]:
                var pending_state:Variant=_pending_pincer_flank_by_team.get(team,{})
                var active_state:Variant=_active_pincer_flank_by_team.get(team,{})
                if (pending_state if pending_state is Dictionary else {}).is_empty() and (active_state if active_state is Dictionary else {}).is_empty():continue
                _set_tactical_team(team)
                _process_pending_pincer_flank_for_team(delta)
        _set_tactical_team(local_player_team)

func _process_pending_pincer_flank_for_team(delta:float)->void:
        if not pending_pincer_flank.is_empty():
                pending_pincer_flank["elapsed"]=float(pending_pincer_flank.get("elapsed",0.0))+delta
                var participants:Array=pending_pincer_flank.get("participants",[])
                var destinations:Dictionary=pending_pincer_flank.get("destinations",{})
                var invalid:=false
                for unit in participants:
                        if not is_instance_valid(unit) or unit.health<=0 or not destinations.has(unit) or unit.destination.distance_to(destinations[unit])>1.0:
                                invalid=true
                                break
                if invalid or float(pending_pincer_flank["elapsed"])>=30.0:
                        cancel_pincer_flank()
                        help_label.text="Pincer Flank cancelled: a participant was lost or the formation failed to assemble."
                elif PincerFlankFormationScript.all_units_arrived(participants,destinations):
                        active_pincer_flank=pending_pincer_flank.duplicate(true)
                        active_pincer_flank["target"]=null
                        active_pincer_flank["cavalry_release_timer"]=-1.0
                        pending_pincer_flank.clear()
                        help_label.text="Pincer Flank ready. Move the formation or order an attack."
                refresh_pincer_flank_button()
        if active_pincer_flank.is_empty():return
        var participants:Array=active_pincer_flank.get("participants",[])
        var group_id:=int(active_pincer_flank.get("group_id",-1))
        for participant in participants:
                if not is_instance_valid(participant) or participant.health<=0 or participant.formation_group_id!=group_id:
                        cancel_pincer_flank()
                        help_label.text="Pincer Flank OFF: a formation unit is no longer available."
                        return
        var target:Node2D=active_pincer_flank.get("target")
        if is_instance_valid(target) and target.health>0:
                if bool(active_pincer_flank.get("attack_pending",false)):
                        var destinations:Dictionary=active_pincer_flank.get("destinations",{})
                        if PincerFlankFormationScript.all_units_arrived(participants,destinations):
                                active_pincer_flank["attack_pending"]=false
                                for infantry in active_pincer_flank.get("center",[]):
                                        if is_instance_valid(infantry):infantry.attack_target(target)
                                help_label.text="Infantry has engaged. Cavalry will launch one second after the first confirmed hit."
                pincer_flank_monitor.process(delta)
                var release_timer:=float(active_pincer_flank.get("cavalry_release_timer",-1.0))
                if release_timer>0.0:
                        release_timer=maxf(0.0,release_timer-delta)
                        active_pincer_flank["cavalry_release_timer"]=release_timer
                        if release_timer<=0.0:
                                for cavalry in active_pincer_flank.get("left",[])+active_pincer_flank.get("right",[]):
                                        if is_instance_valid(cavalry) and cavalry.health>0:cavalry.attack_target(target)
                                help_label.text="Pincer launched: both cavalry wings are attacking the infantry's target."
        else:
                if target!=null:
                        active_pincer_flank["target"]=null
                        active_pincer_flank["cavalry_release_timer"]=-1.0
                        pincer_flank_monitor.clear()
        if pincer_tactic_group_id>=0 and not tactic_manager.is_tactic_active("pincer_flank",_tactical_team):
                pincer_tactic_group_id=-1
                pincer_tactic_group_units.clear()


func notify_tactical_attack_hit(attacker:Node,target:Node)->void:
        resolve_heavy_lancer_hit(attacker,target)
        enemy_orders.on_hit(self,attacker,target)
        if not pending_bait_flank.is_empty():
                var hammer:Array=bait_flank.hammer_candidates(attacker)
                if not hammer.is_empty():
                        var bait_candidates:Array=pending_bait_flank.get("bait",[]).duplicate()
                        bait_candidates.append_array(hammer)
                        var bait_modifiers:Dictionary={}
                        for bait_unit in bait_candidates:bait_modifiers[bait_unit]=bait_flank.modifiers_for(bait_unit)
                        var bait_definition:Dictionary=TacticDefinitionsScript.get_definition("bait_and_flank_hammer")
                        if tactic_manager.start_tactic_with_requirements("bait_and_flank_hammer",bait_definition,0,bait_candidates,float(bait_definition.get("duration",8.0)),bait_modifiers):
                                pending_bait_flank={}
                                help_label.text="Bait & Flank Hammer! The exposed enemy is crushed."
                                return
        # FINAL VERIFICATION (Area E/F): the pincer state belongs to the team
        # whose active formation is attacking THIS target - not to whichever
        # team the frame context happens to point at. Resolving the team here
        # is what lets a team-1 pincer (issued through a validated remote
        # command) complete its opening hit, cavalry release and tactic
        # activation on the host.
        var pincer_team:=int(attacker.get("team"))
        if pincer_team!=0 and pincer_team!=1:return
        var pincer_state_variant:Variant=_active_pincer_flank_by_team.get(pincer_team,{})
        var pincer_state:Dictionary=pincer_state_variant if pincer_state_variant is Dictionary else {}
        if pincer_state.is_empty() or target!=pincer_state.get("target"):return
        var saved_tactical:=_tactical_team
        _set_tactical_team(pincer_team)
        var result:Dictionary=pincer_flank_monitor.record_hit(attacker,target)
        if not bool(result.get("accepted",false)):
                _set_tactical_team(saved_tactical)
                return
        if active_pincer_flank.get("center",[]).has(attacker) and float(active_pincer_flank.get("cavalry_release_timer",-1.0))<0.0:
                active_pincer_flank["cavalry_release_timer"]=PINCER_CAVALRY_DELAY
                help_label.text="First infantry hit confirmed. Cavalry attack begins in one second."
        if bool(result.get("completed",false)):
                var effect_target:Node=result.get("effect_target")
                var target_modifiers:Dictionary={"incoming_damage_multiplier":{"mode":"multiplicative","value":1.15}}
                var definition:Dictionary=TacticDefinitionsScript.get_definition("pincer_flank")
                var activated:=tactic_manager.start_tactic("pincer_flank",pincer_team,result.get("participants",[]),float(definition.get("duration",8.0)),{}, {effect_target:target_modifiers})
                if activated:
                        pincer_tactic_group_id=int(active_pincer_flank.get("group_id",-1))
                        pincer_tactic_group_units=[]
                        for unit in active_pincer_flank.get("participants",[]):
                                if is_instance_valid(unit):pincer_tactic_group_units.append(unit)
                        active_pincer_flank["target"]=null
                        active_pincer_flank["cavalry_release_timer"]=-1.0
                        pincer_flank_monitor.clear()
                        help_label.text="Pincer successful: both wings struck the same target from the flank or rear."
                else:
                        active_pincer_flank["target"]=null
                        active_pincer_flank["cavalry_release_timer"]=-1.0
                        pincer_flank_monitor.clear()
                        help_label.text="Pincer conditions met, but the tactic could not activate."
        _set_tactical_team(saved_tactical)
        refresh_pincer_flank_button()


func process_breach_and_storm(delta:float)->void:
        for breach in breach_storm.update(enemy_buildings,units,delta):
                var definition:Dictionary=TacticDefinitionsScript.get_definition("breach_and_storm")
                var candidates:Array=breach_storm.collect_candidates(breach,units)
                var modifiers_by_unit:Dictionary={}
                for unit in candidates:
                        if str(unit.soldier_data.unit_id)==breach_storm.INFANTRY_ID:modifiers_by_unit[unit]=breach_storm.infantry_modifiers()
                if tactic_manager.start_tactic_with_requirements("breach_and_storm",definition,0,candidates,float(definition.get("duration",8.0)),modifiers_by_unit):
                        # Deployment drawing 4: the siege engines press the breach while
                        # the heavy infantry rank up behind them and rush the gap.
                        var storm_siege:Array=[]
                        var storm_infantry:Array=[]
                        for unit in candidates:
                                if breach_storm.SIEGE_IDS.has(str(unit.soldier_data.unit_id)):storm_siege.append(unit)
                                elif str(unit.soldier_data.unit_id)==breach_storm.INFANTRY_ID:storm_infantry.append(unit)
                        var slots:Dictionary=FormationLayoutsScript.breach_storm_layout(storm_siege,storm_infantry,breach.get("pos",Vector2.ZERO))
                        for unit in slots:unit.move_to(slots[unit],false)
                        help_label.text="Breach & Storm: the wall fell and the infantry rank up behind the engines to rush the gap!"

func make_enemy_lancers()->Variant:
        var lancers=HeavyLancersScript.new()
        lancers.own_team=1
        return lancers

# The AI uses the same automatic tactics as the player, evaluated for team 1 by mirrored detectors.
var enemy_detectors:Dictionary={}
var enemy_tactic_timer:=0.0
var enemy_orders=EnemyOrdersScript.new()

func enemy_detector(key:String,script:Script)->Variant:
        if not enemy_detectors.has(key):
                var detector=script.new()
                detector.own_team=1
                enemy_detectors[key]=detector
        return enemy_detectors[key]

func start_enemy_tactic(tactic_id:String,candidates:Array,modifiers_by_unit:Dictionary,fallback_duration:float)->bool:
        if candidates.is_empty() or tactic_manager.is_tactic_active(tactic_id,1):return false
        # D5 (phase 13): enemy tactic decisions join the in-memory replay log.
        decision_log.append({"t":snappedf(sim_time,0.1),"type":"enemy_tactic","id":tactic_id,"size":candidates.size()})
        var definition:Dictionary=TacticDefinitionsScript.get_definition(tactic_id)
        return tactic_manager.start_tactic_with_requirements(tactic_id,definition,1,candidates,float(definition.get("duration",fallback_duration)),modifiers_by_unit)

func process_enemy_tactics(delta:float)->void:
        enemy_orders.process(self,delta)
        # H4: the enemy ambush detector must accumulate stationary time every
        # frame exactly like the player-side ambush_cover instance does. Its
        # is_hidden() reads _stationary, which only update() fills; without this
        # call the map stayed empty forever and team 1 could never trigger
        # ambush_cover no matter how long it waited beside a forest edge.
        # Phase 14: the setup window follows team 1's leadership (Shadow Archer
        # leading Ambush Cover sets up 2s faster).
        var enemy_ambush_detector:Variant=enemy_detector("ambush",AmbushCoverScript)
        enemy_ambush_detector.setup_time=general_leadership.ambush_setup_time(1,AmbushCoverScript.SETUP_TIME)
        enemy_ambush_detector.update(units,tree_positions,delta,tree_bucket)
        # Siege breach detection tracks per-frame attackers, so it runs every frame.
        var breach=enemy_detector("breach",BreachStormScript)
        for breach_event in breach.update(buildings,units,delta):
                var storm_units:Array=breach.collect_candidates(breach_event,units)
                var storm_modifiers:Dictionary={}
                for unit in storm_units:
                        if str(unit.soldier_data.unit_id)==breach.INFANTRY_ID:storm_modifiers[unit]=breach.infantry_modifiers()
                start_enemy_tactic("breach_and_storm",storm_units,storm_modifiers,8.0)
        enemy_tactic_timer-=delta
        if enemy_tactic_timer>0.0:return
        enemy_tactic_timer=0.5
        var raiders:Array=enemy_detector("raid",DeepRaidScript).detect(units)
        var raid_modifiers:Dictionary={}
        for unit in raiders:raid_modifiers[unit]=DeepRaidScript.raider_modifiers()
        start_enemy_tactic("deep_raid",raiders,raid_modifiers,10.0)
        var support=enemy_detector("tower_support",TowerSupportScript)
        var supporters:Array=support.detect(enemy_buildings,units)
        var support_modifiers:Dictionary={}
        for unit in supporters:support_modifiers[unit]=TowerSupportScript.defender_modifiers()
        start_enemy_tactic("tower_support_defense",supporters,support_modifiers,10.0)
        var stand=enemy_detector("last_stand",LastStandScript)
        var gate_defenders:Array=stand.detect(enemy_buildings,units)
        var stand_modifiers:Dictionary={}
        for unit in gate_defenders:stand_modifiers[unit]=LastStandScript.modifiers_for(unit)
        start_enemy_tactic("last_stand_at_the_gate",gate_defenders,stand_modifiers,10.0)
        var bastion=enemy_detector("bastion",CitadelBastionScript)
        var keep_defenders:Array=bastion.detect(enemy_buildings,units)
        var bastion_modifiers:Dictionary={}
        for unit in keep_defenders:bastion_modifiers[unit]=CitadelBastionScript.modifiers_for(unit)
        start_enemy_tactic("citadel_last_bastion",keep_defenders,bastion_modifiers,12.0)
        var fronts:Array=enemy_detector("double_front",DoubleFrontScript).detect(units)
        if not fronts.is_empty():
                var front_units:Array=fronts[0]+fronts[1]
                var front_modifiers:Dictionary={}
                for unit in front_units:front_modifiers[unit]=DoubleFrontScript.group_modifiers()
                start_enemy_tactic("double_front_pressure",front_units,front_modifiers,10.0)
        if not tactic_manager.is_tactic_active("ambush_cover",1):
                var ambushers:Array=enemy_detector("ambush",AmbushCoverScript).detect(units,tree_positions)
                if not ambushers.is_empty():
                        var ambush_definition:Dictionary=TacticDefinitionsScript.get_definition("ambush_cover")
                        var validation:Dictionary=TacticRequirementValidatorScript.validate(ambush_definition,ambushers,1)
                        if bool(validation.get("valid",false)):
                                var participants:Array=validation.get("participants",[])
                                if tactic_manager.start_tactic("ambush_cover",1,participants,float(ambush_definition.get("duration",6.0)),{}):
                                        for unit in participants:ambush_first_strike[unit.get_instance_id()]=true

func process_deep_raid(delta:float)->void:
        deep_raid_check_timer-=delta
        if deep_raid_check_timer>0.0:return
        deep_raid_check_timer=0.4
        if tactic_manager.is_tactic_active("deep_raid",0):return
        var raiders:Array=deep_raid.detect(units)
        if raiders.is_empty():return
        var definition:Dictionary=TacticDefinitionsScript.get_definition("deep_raid")
        var modifiers_by_unit:Dictionary={}
        for unit in raiders:modifiers_by_unit[unit]=deep_raid.raider_modifiers()
        if tactic_manager.start_tactic_with_requirements("deep_raid",definition,0,raiders,float(definition.get("duration",10.0)),modifiers_by_unit):
                help_label.text="Deep Raid: light cavalry are striking isolated enemies (+20% speed)."

# ---- tactic formation arrangement helpers ----
# Every tactic below marches its participants into the deployment drawing of the
# 16-tactic field guide (scripts/formation_layouts.gd). move_to_formation gives the
# player's units formation discipline, so they settle on their slot and fight from
# the ranks; the discipline is released automatically when the tactic ends.

func living_enemy_units() -> Array:
        # D3 (phase 13): one scan per frame, shared by every consumer. The cache
        # is rebuilt at the top of _process and again after the roster filter;
        # direct callers outside _process (tests) trigger a rebuild on demand.
        if frame_living_enemies.is_empty():
                for unit in units:
                        if is_instance_valid(unit) and unit.team == 1 and unit.health > 0 and unit.soldier_data != null:
                                frame_living_enemies.append(unit)
        return frame_living_enemies

func arrange_tactic_units(tactic_id: String, slots: Dictionary) -> void:
        if slots.is_empty():
                return
        var group_id := next_formation_group_id
        next_formation_group_id += 1
        for unit in slots:
                if is_instance_valid(unit):
                        unit.move_to_formation(slots[unit], group_id)
        var tracked: Array = arranged_tactic_units.get(tactic_id, [])
        for unit in slots.keys():
                if not tracked.has(unit):
                        tracked.append(unit)
        arranged_tactic_units[tactic_id] = tracked

func process_formation_arrangement_cleanup() -> void:
        if arranged_tactic_units.is_empty():
                return
        for tactic_id in arranged_tactic_units.keys():
                if not tactic_manager.is_tactic_active(str(tactic_id), 0):
                        for unit in arranged_tactic_units[tactic_id]:
                                if is_instance_valid(unit):
                                        unit.formation_hold = false
                                        if not bool(unit.get("moving")) and not bool(unit.get("path_pending")):
                                                unit.formation_group_id = -1
                                # M4: a dead tactic's slot must never pull its old
                                # holder back; drop the book entry with the tactic.
                                formation_slot_book.erase(unit)
                        arranged_tactic_units.erase(tactic_id)

# M4: formation slot bookkeeping. unit.move_to_formation records every slot it
# is given, whatever flow issued it.
func record_formation_slot(unit:Node2D,slot:Vector2,group_id:int)->void:
        formation_slot_book[unit]={"slot":slot,"group":group_id}

func process_formation_maintenance(delta:float)->void:
        if formation_slot_book.is_empty():
                return
        formation_maintenance_timer-=delta
        if formation_maintenance_timer>0.0:
                return
        formation_maintenance_timer=1.0
        # Pass 0: drop freed/dead keys first. Units die between sweeps, and a
        # freed object must never be touched as a dictionary key (its address
        # can be reused by a new unit) nor queried (.get() returns null and
        # int(null) throws "Nonexistent 'int' constructor").
        var gone:Array=[]
        for unit in formation_slot_book:
                if not is_instance_valid(unit) or int(unit.get("health"))<=0:
                        gone.append(unit)
        for unit in gone:
                formation_slot_book.erase(unit)
        if formation_slot_book.is_empty():
                return
        # Re-issue pass: a settled formation soldier that was shoved
        # (separation, crowd jam, obstacle) more than 20px away from its
        # recorded slot walks back into rank, and a unit whose march was just
        # abandoned by the unit watchdog resumes its slot march. Previously
        # such drift was permanent until a brand new order was issued, which
        # is the structural root of "formations do not keep their arrangement"
        # in crowded bot battles.
        for unit in formation_slot_book:
                if int(unit.get("formation_group_id"))<0:continue
                if bool(unit.get("moving")) or bool(unit.get("path_pending")):continue
                if unit.target!=null:continue
                if bool(unit.get("sheltered")) or bool(unit.get("shelter_pending")) or bool(unit.get("volley_focus_managed")):continue
                if bool(unit.get("hold_position")):continue
                if unit.build_target_site!=null or unit.harvest_target_node!=null or unit.storage_target!=null or unit.upgrade_target_building!=null or unit.production_target_building!=null:continue
                var entry:Dictionary=formation_slot_book[unit]
                var slot:Vector2=entry["slot"]
                if unit.position.distance_to(slot)<=20.0:continue
                unit.move_to_formation(slot,int(entry["group"]))
        # Prune pass: entries that no longer represent a live formation hold.
        # A unit that arrived after its tactic was cleaned up (formation_hold
        # cleared, group kept for the march) drops out here instead of being
        # recalled to a dead tactic's slot later; a manual order clears the
        # group and drops out the same way.
        var stale:Array=[]
        for unit in formation_slot_book:
                if not bool(unit.get("formation_hold")) and not bool(unit.get("moving")) and not bool(unit.get("path_pending")):
                        stale.append(unit)
        for unit in stale:
                formation_slot_book.erase(unit)

func nearest_tower_for_defenders(defenders:Array,team:int=0) -> Vector2:
        var anchor: Vector2 = FormationLayoutsScript.centroid(defenders)
        var best := INF
        var best_pos: Vector2 = anchor
        for structure in team_buildings(team):
                if not is_instance_valid(structure) or structure.team != team or structure.health <= 0 or not structure.is_complete:
                        continue
                if not TowerSupportScript.TOWER_TYPES.has(str(structure.building_type)):
                        continue
                var distance: float = structure.position.distance_to(anchor)
                if distance < best:
                        best = distance
                        best_pos = structure.position
        return best_pos

func nearest_damaged_gate_for_defenders(defenders:Array,team:int=0) -> Vector2:
        var anchor: Vector2 = FormationLayoutsScript.centroid(defenders)
        var best := INF
        var best_pos: Vector2 = anchor
        for structure in team_buildings(team):
                if not is_instance_valid(structure) or structure.health <= 0:
                        continue
                if not last_stand.is_damaged_gate(structure):
                        continue
                var distance: float = structure.position.distance_to(anchor)
                if distance < best:
                        best = distance
                        best_pos = structure.position
        return best_pos

func nearest_keep_for_defenders(defenders:Array,team:int=0) -> Vector2:
        var anchor: Vector2 = FormationLayoutsScript.centroid(defenders)
        var best := INF
        var best_pos: Vector2 = anchor
        for structure in team_buildings(team):
                if not is_instance_valid(structure) or structure.team != team or structure.health <= 0 or not structure.is_complete:
                        continue
                if str(structure.building_type) != CitadelBastionScript.KEEP_TYPE:
                        continue
                var distance: float = structure.position.distance_to(anchor)
                if distance < best:
                        best = distance
                        best_pos = structure.position
        return best_pos

func _update_tactic_own_teams()->void:
        # The player-side tactic monitors are per-team detectors; keep their
        # own_team in sync with the locally controlled team.
        last_stand.own_team=local_player_team
        citadel_bastion.own_team=local_player_team
        ambush_cover.own_team=local_player_team
        double_front_pressure.own_team=local_player_team

func activate_unbreakable_phalanx()->void:
        if mp_client_command("formation",{"kind":"phalanx"}):return
        if not phalanx_units.is_empty():return
        var own:=local_player_team
        var members:Array=PhalanxScript.collect_members(selected,own)
        if not PhalanxScript.can_brace(members):
                help_label.text="Phalanx needs selected Spearmen and Large Shield Bearers."
                return
        if PhalanxScript.cavalry_too_close(members,units,hostile_team_of(own)):
                help_label.text="Too late: enemy cavalry are already on the formation."
                return
        var definition:Dictionary=TacticDefinitionsScript.get_definition("unbreakable_phalanx")
        if not tactic_manager.start_tactic_with_requirements("unbreakable_phalanx",definition,own,members,float(definition.get("duration",10.0)),{}):
                help_label.text="Phalanx could not form (units are busy with another tactic)."
                return
        phalanx_units=members
        # Deployment drawing 7: spearmen are the front rank facing the enemy,
        # shield bearers hold the second rank behind them.
        var spearmen:Array=[]
        var shield_wall:Array=[]
        for unit in members:
                if str(unit.soldier_data.unit_id)==PhalanxScript.SPEARMAN_ID:spearmen.append(unit)
                else:shield_wall.append(unit)
        var slots:Dictionary=FormationLayoutsScript.phalanx_layout(spearmen,shield_wall,living_hostile_soldiers(own))
        arrange_tactic_units("unbreakable_phalanx",slots)
        for unit in members:
                unit.hold_position=true
                unit.target=null
                unit.auto_engaged=false
        help_label.text="Phalanx braced: spearmen form the front rank, shields hold the second rank (+50% vs cavalry)."
        refresh_command_buttons()

func process_tower_support(delta:float)->void:
        tower_support_timer-=delta
        if tower_support_timer>0.0:return
        tower_support_timer=0.5
        var own:=local_player_team
        if tactic_manager.is_tactic_active("tower_support_defense",own):return
        var defenders:Array=tower_support.detect(team_buildings(own),units)
        if defenders.is_empty():return
        var definition:Dictionary=TacticDefinitionsScript.get_definition("tower_support_defense")
        var modifiers_by_unit:Dictionary={}
        for unit in defenders:modifiers_by_unit[unit]=tower_support.defender_modifiers()
        if tactic_manager.start_tactic_with_requirements("tower_support_defense",definition,own,defenders,float(definition.get("duration",10.0)),modifiers_by_unit):
                # Deployment drawing 8: spearmen and heavy infantry hold the line in
                # front of the tower, archers split on both sides of it.
                var tower_line:Array=[]
                var tower_archers:Array=[]
                for unit in defenders:
                        if str(unit.soldier_data.unit_id)=="archer":tower_archers.append(unit)
                        else:tower_line.append(unit)
                var slots:Dictionary=FormationLayoutsScript.tower_support_layout(tower_line,tower_archers,living_hostile_soldiers(own),nearest_tower_for_defenders(defenders,own))
                arrange_tactic_units("tower_support_defense",slots)
                help_label.text="Tower Support: the line holds in front of the tower while the archers flank it (+15% damage reduction, +10% attack speed)."

func process_last_stand(delta:float)->void:
        last_stand_timer-=delta
        if last_stand_timer>0.0:return
        last_stand_timer=0.5
        var own:=local_player_team
        if tactic_manager.is_tactic_active("last_stand_at_the_gate",own):return
        var defenders:Array=last_stand.detect(team_buildings(own),units)
        if defenders.is_empty():return
        var definition:Dictionary=TacticDefinitionsScript.get_definition("last_stand_at_the_gate")
        var modifiers_by_unit:Dictionary={}
        for unit in defenders:modifiers_by_unit[unit]=last_stand.modifiers_for(unit)
        if tactic_manager.start_tactic_with_requirements("last_stand_at_the_gate",definition,own,defenders,float(definition.get("duration",10.0)),modifiers_by_unit):
                # Deployment drawing 9: shield bearers lock the gate line, heavy
                # infantry rank up right behind them.
                var stand_shields:Array=[]
                var stand_infantry:Array=[]
                for unit in defenders:
                        if str(unit.soldier_data.unit_id)==LastStandScript.SHIELD_ID:stand_shields.append(unit)
                        elif str(unit.soldier_data.unit_id)==LastStandScript.INFANTRY_ID:stand_infantry.append(unit)
                var slots:Dictionary=FormationLayoutsScript.last_stand_layout(stand_shields,stand_infantry,living_hostile_soldiers(own),nearest_damaged_gate_for_defenders(defenders,own))
                arrange_tactic_units("last_stand_at_the_gate",slots)
                help_label.text="Last Stand: shields lock the gate line, heavy infantry hold the second rank (+30% attack speed, +20% damage reduction)."

func process_citadel_bastion(delta:float)->void:
        citadel_bastion_timer-=delta
        if citadel_bastion_timer>0.0:return
        citadel_bastion_timer=0.5
        var own:=local_player_team
        if tactic_manager.is_tactic_active("citadel_last_bastion",own):return
        var defenders:Array=citadel_bastion.detect(team_buildings(own),units)
        if defenders.is_empty():return
        var definition:Dictionary=TacticDefinitionsScript.get_definition("citadel_last_bastion")
        var modifiers_by_unit:Dictionary={}
        for unit in defenders:modifiers_by_unit[unit]=citadel_bastion.modifiers_for(unit)
        if tactic_manager.start_tactic_with_requirements("citadel_last_bastion",definition,own,defenders,float(definition.get("duration",12.0)),modifiers_by_unit):
                # Deployment drawing 10: infantry and spearmen hold the front line
                # toward the enemy, archers split on both sides of the keep.
                var keep_front:Array=[]
                var keep_archers:Array=[]
                for unit in defenders:
                        if str(unit.soldier_data.unit_id)=="archer":keep_archers.append(unit)
                        else:keep_front.append(unit)
                var slots:Dictionary=FormationLayoutsScript.citadel_layout(keep_front,keep_archers,living_hostile_soldiers(own),nearest_keep_for_defenders(defenders,own))
                arrange_tactic_units("citadel_last_bastion",slots)
                help_label.text="Citadel Last Bastion: the front line faces the enemy while archers flank the keep (+25% archer speed, temporary shield)."

func process_ambush_cover(delta:float)->void:
        if not ambush_first_strike.is_empty() and not tactic_manager.is_tactic_active("ambush_cover",local_player_team):
                ambush_first_strike={}
        ambush_check_timer-=delta
        if ambush_check_timer>0.0:return
        ambush_check_timer=0.4
        if tactic_manager.is_tactic_active("ambush_cover",local_player_team):return
        var ambushers:Array=ambush_cover.detect(units,tree_positions)
        if ambushers.is_empty():return
        var definition:Dictionary=TacticDefinitionsScript.get_definition("ambush_cover")
        var validation:Dictionary=TacticRequirementValidatorScript.validate(definition,ambushers,local_player_team)
        if not bool(validation.get("valid",false)):return
        var participants:Array=validation.get("participants",[])
        if tactic_manager.start_tactic("ambush_cover",local_player_team,participants,float(definition.get("duration",6.0)),{}):
                for unit in participants:ambush_first_strike[unit.get_instance_id()]=true
                # Deployment drawing 11: the infantry ambush line waits in front,
                # the archer line stands behind them at the forest edge.
                var ambush_infantry:Array=[]
                var ambush_archers:Array=[]
                for unit in participants:
                        if str(unit.soldier_data.unit_id)=="archer":ambush_archers.append(unit)
                        else:ambush_infantry.append(unit)
                var anchor:Vector2=FormationLayoutsScript.centroid(participants)
                var slots:Dictionary=FormationLayoutsScript.ambush_layout(ambush_infantry,ambush_archers,living_hostile_soldiers(local_player_team),anchor)
                arrange_tactic_units("ambush_cover",slots)
                help_label.text="Ambush sprung! The infantry line strikes first while the archers cover from behind."

func process_bait_flank(delta:float)->void:
        if pending_bait_flank.is_empty():return
        var remaining:=float(pending_bait_flank.get("window",0.0))-delta
        if remaining<=0.0:
                pending_bait_flank={}
                help_label.text="The bait window expired before the cavalry struck."
                return
        pending_bait_flank["window"]=remaining

func arm_bait_flank_from_selection(target_pos:Vector2)->void:
        var own:=local_player_team
        if tactic_manager.is_tactic_active("bait_and_flank_hammer",own) or not pending_bait_flank.is_empty():return
        var bait:Array=[]
        var retreating_shield:=false
        for unit in selected:
                if not bait_flank.is_bait_unit(unit,own):continue
                var target:Variant=unit.get("target")
                if target==null or not is_instance_valid(target) or not (target is Node2D) or int(target.get("team"))!=hostile_team_of(own):continue
                if bait_flank.is_retreat_order(unit,target_pos):
                        bait.append(unit)
                        if str(unit.soldier_data.unit_id)=="large_shield_bearer":retreating_shield=true
        if not retreating_shield or bait.is_empty():return
        pending_bait_flank={"bait":bait,"window":bait_flank.WINDOW}
        # Deployment drawing 12: selected light cavalry hold a reserve position on
        # the flank instead of retreating with the bait line.
        var hammer:Array=[]
        for unit in selected:
                if is_instance_valid(unit) and str(unit.soldier_data.unit_id)==bait_flank.HAMMER_ID:hammer.append(unit)
        if not hammer.is_empty():
                var bait_center:Vector2=FormationLayoutsScript.centroid(bait)
                var forward:Vector2=Vector2.RIGHT
                var threat:Variant=bait[0].get("target")
                if threat!=null and is_instance_valid(threat):
                        var to_threat:Vector2=(threat.position-bait_center).normalized()
                        if to_threat.length()>=0.1:forward=to_threat
                var reserve:Dictionary=FormationLayoutsScript.bait_reserve_slot(hammer,bait_center,forward)
                if not reserve.is_empty():
                        pending_bait_flank["reserve"]=reserve
                        for unit in reserve:unit.move_to(reserve[unit],false)
        help_label.text="The bait pulls back! Strike the exposed enemy with light cavalry within 5 seconds."

func process_vanguard_hold(delta:float)->void:
        var own:=local_player_team
        if tactic_manager.is_tactic_active("vanguard_perimeter_hold",own):
                if vanguard_hold_units.is_empty():return
                vanguard_regen_timer+=delta
                if vanguard_regen_timer<2.0:return
                vanguard_regen_timer=0.0
                for unit in vanguard_hold_units:
                        if is_instance_valid(unit) and int(unit.get("health"))>0 and unit.get("soldier_data")!=null:
                                var max_hp:int=int(unit.get("max_health"))
                                if int(unit.get("health"))<max_hp:
                                        unit.set("health",mini(max_hp,int(unit.get("health"))+maxi(1,roundi(float(max_hp)*VanguardHoldScript.REGEN_FRACTION_PER_TICK))))
                return
        vanguard_hold_units=[]
        var holders:Array=vanguard_hold.holding_group(units,map_center(),own)
        if holders.is_empty() or not vanguard_hold.under_combat(holders,units,hostile_team_of(own)):
                vanguard_hold_progress=0.0
                return
        vanguard_hold_progress+=delta
        if vanguard_hold_progress<VanguardHoldScript.HOLD_TIME:return
        vanguard_hold_progress=0.0
        var definition:Dictionary=TacticDefinitionsScript.get_definition("vanguard_perimeter_hold")
        var validation:Dictionary=TacticRequirementValidatorScript.validate(definition,holders,own)
        if not bool(validation.get("valid",false)):return
        var participants:Array=validation.get("participants",[])
        var modifiers_by_unit:Dictionary={}
        for unit in participants:modifiers_by_unit[unit]=vanguard_hold.perimeter_modifiers()
        if tactic_manager.start_tactic("vanguard_perimeter_hold",own,participants,float(definition.get("duration",10.0)),modifiers_by_unit):
                vanguard_hold_units=participants.duplicate()
                vanguard_regen_timer=0.0
                # Deployment drawing 13: three defensive ranks — shields in front,
                # spearmen in the middle, archers in the rear — around the held point.
                var hold_shields:Array=[]
                var hold_spears:Array=[]
                var hold_archers:Array=[]
                for unit in participants:
                        var holder_id:=str(unit.soldier_data.unit_id)
                        if holder_id=="large_shield_bearer":hold_shields.append(unit)
                        elif holder_id=="spearman":hold_spears.append(unit)
                        else:hold_archers.append(unit)
                var slots:Dictionary=FormationLayoutsScript.vanguard_layout(hold_shields,hold_spears,hold_archers,living_hostile_soldiers(own))
                arrange_tactic_units("vanguard_perimeter_hold",slots)
                for unit in participants:unit.hold_position=true
                help_label.text="Vanguard perimeter held! Shields front the line, spearmen and archers rank behind it."

func map_center()->Vector2:
        return grid_to_screen(Vector2i(GRID.x/2,GRID.y/2))

func activate_fighting_retreat()->void:
        if mp_client_command("formation",{"kind":"fighting_retreat"}):return
        var own:=local_player_team
        if tactic_manager.is_tactic_active("fighting_retreat",own):return
        var archers:Array=[]
        var shields:Array=[]
        for unit in selected:
                if not is_instance_valid(unit) or unit.team!=own or unit.health<=0 or unit.soldier_data==null:continue
                var unit_id:String=str(unit.soldier_data.unit_id)
                if unit_id==FightingRetreatScript.ARCHER_ID:archers.append(unit)
                elif unit_id==FightingRetreatScript.SHIELD_ID:shields.append(unit)
        if archers.is_empty() or shields.is_empty():
                help_label.text="Fighting Retreat needs archers and shield bearers together."
                return
        var candidates:Array=archers+shields
        if not FightingRetreatScript.in_combat(candidates,units,hostile_team_of(own)):
                help_label.text="Fighting Retreat can only be ordered during combat."
                return
        var pressing:Array=FightingRetreatScript.nearby_enemies(candidates,units,hostile_team_of(own))
        var destination:Vector2=FightingRetreatScript.retreat_destination(candidates,pressing)
        var group_center:Vector2=Vector2.ZERO
        for unit in candidates:group_center+=unit.position
        group_center/=float(candidates.size())
        var forward:Vector2=Vector2(0,1)
        if not pressing.is_empty():
                var threat:Vector2=Vector2.ZERO
                for enemy in pressing:threat+=enemy.position
                threat/=float(pressing.size())
                var to_enemy:Vector2=(threat-group_center).normalized()
                if to_enemy.length()>=0.1:forward=to_enemy
        var modifiers_by_unit:Dictionary={}
        for unit in archers:modifiers_by_unit[unit]=FightingRetreatScript.archer_modifiers()
        for unit in shields:modifiers_by_unit[unit]=FightingRetreatScript.rearguard_modifiers()
        var definition:Dictionary=TacticDefinitionsScript.get_definition("fighting_retreat")
        if not tactic_manager.start_tactic_with_requirements("fighting_retreat",definition,own,candidates,float(definition.get("duration",8.0)),modifiers_by_unit):
                help_label.text="Fighting Retreat could not start (units busy with another tactic)."
                return
        # Deployment drawing 14: shields form the covering rear-guard line facing the
        # enemy; the archers line up at the retreat point behind them.
        var slots:Dictionary=FormationLayoutsScript.fighting_retreat_layout(archers,shields,destination,forward)
        arrange_tactic_units("fighting_retreat",slots)
        for unit in shields:unit.hold_position=true
        fighting_retreat_shields=shields.duplicate()
        help_label.text="Fighting Retreat! Archers fall back behind the shield cover line."

func process_fighting_retreat()->void:
        if fighting_retreat_shields.is_empty() or tactic_manager.is_tactic_active("fighting_retreat",local_player_team):return
        for unit in fighting_retreat_shields:
                if is_instance_valid(unit):unit.hold_position=false
        fighting_retreat_shields=[]

func refresh_fighting_retreat_button()->void:
        if not is_instance_valid(fighting_retreat_button):return
        var has_archer:=false
        var has_shield:=false
        for unit in selected:
                if not is_instance_valid(unit) or unit.team!=local_player_team or unit.health<=0 or unit.soldier_data==null:continue
                var unit_id:String=str(unit.soldier_data.unit_id)
                if unit_id==FightingRetreatScript.ARCHER_ID:has_archer=true
                elif unit_id==FightingRetreatScript.SHIELD_ID:has_shield=true
        fighting_retreat_button.visible=has_archer and has_shield

func activate_siege_escort()->void:
        if mp_client_command("formation",{"kind":"siege_escort"}):return
        var own:=local_player_team
        if tactic_manager.is_tactic_active("siege_escort",own):return
        var siege_units:Array=[]
        var spearmen:Array=[]
        var shields:Array=[]
        for unit in selected:
                if not is_instance_valid(unit) or unit.team!=own or unit.health<=0 or unit.soldier_data==null:continue
                var unit_id:String=str(unit.soldier_data.unit_id)
                if SiegeEscortScript.SIEGE_IDS.has(unit_id):siege_units.append(unit)
                elif unit_id==SiegeEscortScript.SPEARMAN_ID:spearmen.append(unit)
                elif unit_id==SiegeEscortScript.SHIELD_ID:shields.append(unit)
        if siege_units.is_empty() or spearmen.is_empty() or shields.is_empty():
                help_label.text="Siege Escort needs a siege engine, spearmen and shield bearers."
                return
        var siege:Node2D=siege_units[0]
        if not SiegeEscortScript.has_hostile_target(siege,hostile_team_of(own)):
                help_label.text="Order the siege engine toward a hostile target before forming the escort."
                return
        var escorts:Array=spearmen+shields
        var candidates:Array=[siege]
        candidates.append_array(escorts)
        var modifiers_by_unit:Dictionary={}
        modifiers_by_unit[siege]=SiegeEscortScript.siege_modifiers()
        var definition:Dictionary=TacticDefinitionsScript.get_definition("siege_escort")
        if not tactic_manager.start_tactic_with_requirements("siege_escort",definition,own,candidates,float(definition.get("duration",10.0)),modifiers_by_unit):
                help_label.text="Siege Escort could not form (units busy with another tactic)."
                return
        # Deployment drawing 15: shield bearers form the front rank toward the
        # siege engine's target, spearmen flank the engine on both sides.
        var escort_forward:Vector2=Vector2.RIGHT
        var siege_target:Variant=siege.get("target")
        if siege_target!=null and is_instance_valid(siege_target):
                var to_target:Vector2=(siege_target.position-siege.position).normalized()
                if to_target.length()>=0.1:escort_forward=to_target
        var escort_slots:Dictionary=FormationLayoutsScript.siege_escort_slots(shields,spearmen,escort_forward,SiegeEscortScript.ESCORT_RING)
        siege_escort_slots={}
        for escort in escort_slots:
                siege_escort_slots[escort]=escort_slots[escort]
                escort.move_to(siege.position+escort_slots[escort],false)
        siege_escort_unit=siege
        siege_escort_last_pos=siege.position
        siege_escort_follow_timer=1.0
        help_label.text="Siege formation! Shields lead toward the target, spearmen flank the engine."

func process_siege_escort(delta:float)->void:
        if not tactic_manager.is_tactic_active("siege_escort",local_player_team):
                siege_escort_slots={}
                siege_escort_unit=null
                return
        if not is_instance_valid(siege_escort_unit) or siege_escort_slots.is_empty():return
        siege_escort_follow_timer-=delta
        if siege_escort_follow_timer>0.0:return
        siege_escort_follow_timer=1.0
        if siege_escort_unit.position.distance_to(siege_escort_last_pos)<SiegeEscortScript.FOLLOW_DISTANCE:return
        siege_escort_last_pos=siege_escort_unit.position
        for escort in siege_escort_slots.keys():
                if not is_instance_valid(escort) or int(escort.get("health"))<=0:continue
                if bool(escort.get("moving")) or bool(escort.get("path_pending")):continue
                if escort.get("target")!=null:continue
                escort.move_to(siege_escort_unit.position+siege_escort_slots[escort],false)

func refresh_siege_escort_button()->void:
        if not is_instance_valid(siege_escort_button):return
        var has_siege:=false
        var has_spear:=false
        var has_shield:=false
        for unit in selected:
                if not is_instance_valid(unit) or unit.team!=local_player_team or unit.health<=0 or unit.soldier_data==null:continue
                var unit_id:String=str(unit.soldier_data.unit_id)
                if SiegeEscortScript.SIEGE_IDS.has(unit_id):has_siege=true
                elif unit_id==SiegeEscortScript.SPEARMAN_ID:has_spear=true
                elif unit_id==SiegeEscortScript.SHIELD_ID:has_shield=true
        siege_escort_button.visible=has_siege and has_spear and has_shield

func process_double_front_pressure(delta:float)->void:
        double_front_check_timer-=delta
        if double_front_check_timer>0.0:return
        double_front_check_timer=0.5
        var own:=local_player_team
        if tactic_manager.is_tactic_active("double_front_pressure",own):return
        var fronts:Array=double_front_pressure.detect(units)
        if fronts.is_empty():return
        var candidates:Array=fronts[0]+fronts[1]
        var modifiers_by_unit:Dictionary={}
        for unit in candidates:modifiers_by_unit[unit]=double_front_pressure.group_modifiers()
        var definition:Dictionary=TacticDefinitionsScript.get_definition("double_front_pressure")
        if tactic_manager.start_tactic_with_requirements("double_front_pressure",definition,own,candidates,float(definition.get("duration",10.0)),modifiers_by_unit):
                # Deployment drawing 16: each front keeps its own internal shape —
                # the infantry front ranks up, the cavalry front rides abreast.
                for front in fronts:
                        var slots:Dictionary=FormationLayoutsScript.double_front_layout(front,living_hostile_soldiers(own))
                        arrange_tactic_units("double_front_pressure",slots)
                help_label.text="Double-Front Pressure! Both fronts rank up while the enemy defense is split in two."

func process_phalanx()->void:
        if phalanx_units.is_empty() or tactic_manager.is_tactic_active("unbreakable_phalanx",local_player_team):return
        for unit in phalanx_units:
                if is_instance_valid(unit):unit.hold_position=false
        phalanx_units=[]
        refresh_command_buttons()

func get_tactical_attack_damage_multiplier(attacker:Node,target:Node)->float:
        var multiplier:=1.0
        if PhalanxScript.is_spearman(attacker) and tactic_manager.get_active_tactic_for_unit(attacker)=="unbreakable_phalanx" and is_instance_valid(target) and target.get("soldier_data")!=null and str(target.soldier_data.unit_class)=="cavalry":
                multiplier*=PhalanxScript.SPEARMAN_VS_CAVALRY
        if is_instance_valid(attacker) and is_instance_valid(target) and target.get("soldier_data")!=null and int(target.get("team"))==1-int(attacker.get("team")) and lancers_for(attacker).is_charged(attacker):
                multiplier*=heavy_lancers.DAMAGE_MULTIPLIER
        if is_instance_valid(attacker) and ambush_first_strike.has(attacker.get_instance_id()):
                ambush_first_strike.erase(attacker.get_instance_id())
                multiplier*=AmbushCoverScript.FIRST_STRIKE_MULTIPLIER
                # Phase 14: Shadow Archer leading Ambush Cover sharpens the first
                # strike with his critical_damage_percent general bonus.
                multiplier*=1.0+general_leadership.effect_value(int(attacker.get("team")),"ambush_cover","critical_damage_percent")
        multiplier*=enemy_orders.pincer_multiplier(attacker,target)
        # B1 (phase 13): general presence - aura within 160px, mastery bonus for
        # the general's troop types, rally cry window. All team-aware, and all
        # zero for matches without recruited generals (tests untouched).
        multiplier*=general_damage_multiplier(attacker)
        # E2 (phase 17): Shrines held by the attacker's team add +8% each.
        multiplier*=landmark_damage_multiplier(int(attacker.get("team")))
        # Phase 14: general leadership - the leading general's attack-time
        # general_bonus (flank/rear, armor piercing, vs unarmored, vs cavalry)
        # applies through one central, team-aware query.
        multiplier*=general_leadership.attack_damage_multiplier(attacker,target)
        # FIX 3: the closing pincer multiplier reads the ATTACKER'S team
        # pincer state, not whichever team the current tactical context
        # happens to point at.
        var pincer_team:int=int(attacker.get("team")) if is_instance_valid(attacker) else 0
        var saved_tactical:=_tactical_team
        _set_tactical_team(pincer_team)
        var pincer_empty:bool=active_pincer_flank.is_empty()
        var pincer_result:float=multiplier
        if not pincer_empty:
                pincer_result=multiplier*pincer_flank_monitor.get_attack_damage_multiplier(attacker,target)
        _set_tactical_team(saved_tactical)
        return pincer_result

func lancers_for(unit:Node)->Variant:
        return heavy_lancers if int(unit.get("team"))==0 else enemy_lancers

func resolve_heavy_lancer_hit(attacker:Node,target:Node)->void:
        if not is_instance_valid(attacker) or not is_instance_valid(target) or target.get("soldier_data")==null:return
        var side:int=int(attacker.get("team"))
        var lancers:Variant=lancers_for(attacker)
        if int(target.get("team"))!=1-side or not lancers.is_charged(attacker):return
        var charged:Array=lancers.charged_units(units)
        var definition:Dictionary=TacticDefinitionsScript.get_definition("heavy_lancers_charge")
        if tactic_manager.start_tactic_with_requirements("heavy_lancers_charge",definition,side,charged,float(definition.get("duration",6.0)),{}) and side==0:
                help_label.text="Heavy Lancers Charge: the charge crashes into the enemy line!"
        lancers.apply_slow(target)
        lancers.spend_charge(attacker)


func cancel_pincer_flank()->void:
        pincer_area_target_mode=false
        pincer_area_targets.clear()
        pincer_area_target_index=0
        pincer_area_visible=false
        update_pincer_attack_area_overlay()
        var affected:Array=[]
        affected.append_array(pending_pincer_flank.get("participants",[]))
        affected.append_array(active_pincer_flank.get("participants",[]))
        for unit in affected:
                if is_instance_valid(unit):
                        unit.target=null
                        unit.moving=false
                        unit.path_pending=false
                        unit.route=PackedVector2Array()
                        unit.route_index=0
                        unit.destination=unit.position
                        unit.formation_group_id=-1
        pending_pincer_flank.clear()
        active_pincer_flank.clear()
        pincer_flank_monitor.clear()
        refresh_pincer_flank_button()


func begin_shielded_advance_targeting()->void:
        if shielded_advance_enabled:
                disable_shielded_advance()
                return
        var composition:=get_selected_shielded_advance_units()
        var shields:Array=composition["shields"]
        var ranged:Array=composition["ranged"]
        if shields.size()<2 or ranged.size()<2:
                help_label.text="Select at least 2 Large Shield Bearers and 2 Archers/Crossbowmen"
                return
        for unit in shields+ranged:
                if tactic_manager.is_unit_reserved(unit):
                        help_label.text="A selected unit is already committed to another tactic"
                        return
        shielded_advance_enabled=true
        shielded_advance_target_mode=true
        refresh_shielded_advance_button()
        help_label.text="Shielded Advance ON: tap the first destination. Later move orders will preserve the ranks."

func disable_shielded_advance()->void:
        if mp_client_command("formation",{"kind":"shielded_advance_off"}):return
        shielded_advance_enabled=false
        shielded_advance_target_mode=false
        for unit in active_shielded_formation.get("participants",[]):
                if is_instance_valid(unit):
                        unit.formation_group_id=-1
        active_shielded_formation.clear()
        pending_shielded_advance.clear()
        refresh_shielded_advance_button()
        help_label.text="Shielded Advance OFF: normal movement restored."

func get_active_shielded_formation_for_selection()->Dictionary:
        if not shielded_advance_enabled or active_shielded_formation.is_empty():
                return {}
        var participants:Array=active_shielded_formation.get("participants",[])
        if selected.size()!=participants.size():
                return {}
        for unit in participants:
                if not selected.has(unit):
                        return {}
        return active_shielded_formation

func issue_shielded_advance(target_pos:Vector2)->void:
        if mp_client_command("formation",{"kind":"shielded_advance","pos":target_pos}):return
        shielded_advance_target_mode=false
        var target_cell:=world_to_grid(target_pos)
        if target_cell.x<0 or target_cell.y<0 or target_cell.x>=GRID.x or target_cell.y>=GRID.y:
                help_label.text="Shielded Advance destination is outside the map."
                shielded_advance_enabled=false
                refresh_shielded_advance_button()
                return
        target_pos=grid_to_screen(target_cell)
        var composition:=get_selected_shielded_advance_units()
        var shields:Array=composition["shields"]
        var ranged:Array=composition["ranged"]
        if shields.size()<2 or ranged.size()<2:
                help_label.text="Shielded Advance cancelled: the required 2+2 formation is no longer selected"
                refresh_shielded_advance_button()
                return
        var all_units:Array=[]
        all_units.append_array(shields)
        all_units.append_array(ranged)
        var formation_group_id:=next_formation_group_id
        next_formation_group_id+=1
        var formation_center:=Vector2.ZERO
        for unit in all_units:formation_center+=unit.position
        formation_center/=float(all_units.size())
        var initial_forward:Vector2=(target_pos-formation_center).normalized()
        if initial_forward.length()<0.1:initial_forward=Vector2.RIGHT
        var destinations:=issue_shielded_formation_move(target_pos,shields,ranged,formation_group_id)
        if destinations.is_empty():
                disable_shielded_advance()
                return
        active_shielded_formation={
                "shields":shields.duplicate(),
                "ranged":ranged.duplicate(),
                "participants":all_units.duplicate(),
                "group_id":formation_group_id,
                "destinations":destinations
        }
        pending_shielded_advance={
                "shields":shields.duplicate(),
                "ranged":ranged.duplicate(),
                "participants":all_units.duplicate(),
                "destinations":destinations,
                "forward":initial_forward,
                "elapsed":0.0
        }
        help_label.text="Shielded Advance order issued: shield bearers leading, ranged units behind."
        refresh_shielded_advance_button()

func issue_shielded_formation_move(target_pos:Vector2,shields:Array,ranged:Array,group_id:int)->Dictionary:
        var all_units:Array=[]
        all_units.append_array(shields)
        all_units.append_array(ranged)
        if all_units.is_empty():return {}
        var center:=Vector2.ZERO
        for unit in all_units:
                if not is_instance_valid(unit) or unit.health<=0:return {}
                center+=unit.position
        center/=float(all_units.size())
        var forward:Vector2=(target_pos-center).normalized()
        if forward.length()<0.1:forward=Vector2.RIGHT
        shields=ShieldedAdvanceFormationScript.sort_units_for_row(shields,forward)
        ranged=ShieldedAdvanceFormationScript.sort_units_for_row(ranged,forward)
        var shield_slots:=ShieldedAdvanceFormationScript.make_row_positions(target_pos,forward,shields.size(),24.0)
        var ranged_slots:=ShieldedAdvanceFormationScript.make_row_positions(target_pos,forward,ranged.size(),66.0)
        var destinations:Dictionary={}
        for index in range(shields.size()):
                shields[index].set_shield_wall_active(true)
                shields[index].move_to_formation(shield_slots[index],group_id)
                destinations[shields[index]]=shields[index].destination
        for index in range(ranged.size()):
                ranged[index].move_to_formation(ranged_slots[index],group_id)
                destinations[ranged[index]]=ranged[index].destination
        return destinations

func issue_active_shielded_formation_move(target_pos:Vector2)->bool:
        var formation:=get_active_shielded_formation_for_selection()
        if formation.is_empty():return false
        var shields:Array=formation.get("shields",[])
        var ranged:Array=formation.get("ranged",[])
        var group_id:int=int(formation.get("group_id",-1))
        var destinations:=issue_shielded_formation_move(target_pos,shields,ranged,group_id)
        if destinations.is_empty():return false
        formation["destinations"]=destinations
        formation["forward"]=(target_pos-(shields[0].position+ranged[0].position)*0.5).normalized()
        active_shielded_formation=formation
        return true

func process_pending_shielded_advance(delta:float)->void:
        for team in [0,1]:
                if (_active_shielded_formation_by_team.get(team,{})).is_empty():continue
                _set_tactical_team(team)
                _process_pending_shielded_advance_for_team(delta)
        _set_tactical_team(local_player_team)

func _process_pending_shielded_advance_for_team(delta:float)->void:
        if pending_shielded_advance.is_empty():return
        pending_shielded_advance["elapsed"]=float(pending_shielded_advance.get("elapsed",0.0))+delta
        var shields:Array=pending_shielded_advance.get("shields",[])
        var ranged:Array=pending_shielded_advance.get("ranged",[])
        var participants:Array=pending_shielded_advance.get("participants",[])
        var destinations:Dictionary=pending_shielded_advance.get("destinations",{})
        var forward:Vector2=pending_shielded_advance.get("forward",Vector2.RIGHT)
        for unit in participants:
                if not is_instance_valid(unit) or unit.health<=0 or not destinations.has(unit) or unit.destination.distance_to(destinations[unit])>1.0:
                        for participant in participants:
                                if is_instance_valid(participant):participant.formation_group_id=-1
                        pending_shielded_advance.clear()
                        active_shielded_formation.clear()
                        shielded_advance_enabled=false
                        help_label.text="Shielded Advance cancelled because a participant was lost or received another order."
                        refresh_shielded_advance_button()
                        return
        if ShieldedAdvanceFormationScript.row_is_organized(shields,destinations,forward) and ShieldedAdvanceFormationScript.row_is_organized(ranged,destinations,forward) and ShieldedAdvanceFormationScript.shield_row_is_forward(shields,ranged,forward):
                var definition:Dictionary=TacticDefinitionsScript.get_definition("shielded_advance")
                var modifiers_by_unit:Dictionary={}
                var ranged_bonus:Dictionary={
                        "projectile_damage_taken_multiplier":{"mode":"multiplicative","value":0.35},
                        "attack_cooldown":{"mode":"multiplicative","value":1.0/1.15}
                }
                for unit in ranged:
                        modifiers_by_unit[unit]=ranged_bonus
                var activated:=tactic_manager.start_tactic_with_requirements("shielded_advance",definition,0,participants,float(definition.get("duration",10.0)),modifiers_by_unit)
                if activated:
                        help_label.text="Shielded Advance active: ranged units gain projectile protection and 15% faster attacks for 10 seconds."
                else:
                        help_label.text="Formation reached, but the tactic could not activate. Check unit availability."
                pending_shielded_advance.clear()
                refresh_shielded_advance_button()
                return
        if float(pending_shielded_advance["elapsed"])>=30.0:
                for participant in participants:
                        if is_instance_valid(participant):participant.formation_group_id=-1
                for shield in shields:
                        if is_instance_valid(shield):shield.set_shield_wall_active(false)
                pending_shielded_advance.clear()
                help_label.text="Shielded Advance cancelled: the formation did not assemble within 30 seconds."
                disable_shielded_advance()

func apply_rally_point(unit:Node2D,source:Node2D)->void:
        if is_instance_valid(source) and source.has_rally and is_instance_valid(unit):
                unit.move_to(source.rally_point,false)

func begin_setting_rally_point(structure:Node2D)->void:
        rally_setting_building=structure
        close_building_action_window()
        help_label.text="Tap the map to set the rally point for new units from this building"

func finish_setting_rally_point(pos:Vector2)->void:
        var structure:=rally_setting_building
        rally_setting_building=null
        if mp_client_command("set_rally",{"building":mp_entity_id(structure),"pos":pos}):return
        mp_show_operation_result(set_rally_for_team(local_player_team,structure,pos,false))

func clear_building_rally_point(structure:Node2D)->void:
        if mp_client_command("clear_rally",{"building":mp_entity_id(structure)}):return
        mp_show_operation_result(set_rally_for_team(local_player_team,structure,Vector2.ZERO,true))

func set_rally_for_team(team:int,structure:Node2D,pos:Vector2,clear:bool)->Dictionary:
        if mp_client_world or not mp_valid_building(structure,team):return mp_operation_result(false,"Production building unavailable.")
        if structure.building_type not in ["Barracks","Archery Range","Stable","Siege Workshop","Healing Center","Town Center"]:return mp_operation_result(false,"Not a production building.")
        if not clear and not mp_valid_position(pos):return mp_operation_result(false,"Rally point is outside the map.")
        if clear:structure.clear_rally_point()
        else:structure.set_rally_point(pos)
        return mp_operation_result(true,"Rally point cleared." if clear else "Rally point set — new units from this building walk there")

func selected_combat_units()->Array[Node2D]:
        var result:Array[Node2D]=[]
        for unit in selected:
                if is_instance_valid(unit) and unit.team==local_player_team and unit.health>0 and unit.soldier_data!=null and unit.soldier_data.unit_id not in ["siege_tower","battering_ram"]:
                        result.append(unit)
        return result

func refresh_command_buttons()->void:
        if not is_instance_valid(hold_button):return
        if is_instance_valid(phalanx_button):
                var members:Array=PhalanxScript.collect_members(selected,local_player_team)
                phalanx_button.visible=PhalanxScript.can_brace(members) or not phalanx_units.is_empty()
                phalanx_button.text="Phalanx: BRACED" if not phalanx_units.is_empty() else "Phalanx (Brace)"
        var combat:=selected_combat_units()
        hold_button.visible=not combat.is_empty()
        if combat.is_empty():return
        var all_holding:=true
        for unit in combat:
                if not unit.hold_position:
                        all_holding=false
                        break
        hold_button.text="Release Hold" if all_holding else "Hold Position"

func toggle_selected_hold()->void:
        if mp_client_command("hold",{}):return
        var combat:=selected_combat_units()
        if combat.is_empty():return
        var enable:=false
        for unit in combat:
                if not unit.hold_position:
                        enable=true
                        break
        for unit in combat:
                if enable:
                        unit.hold_position=true
                        unit.target=null
                        unit.moving=false
                        unit.auto_engaged=false
                else:
                        unit.hold_position=false
        refresh_command_buttons()
        help_label.text="Holding position: units stay put and only fire at enemies in range" if enable else "Hold released"

func refresh_shield_wall_button()->void:
        refresh_command_buttons()
        if not is_instance_valid(shield_wall_button):return
        var shield_units:Array[Node2D]=[]
        for unit in selected:
                if is_instance_valid(unit) and unit.team==local_player_team and unit.health>0 and unit.has_method("is_large_shield_bearer") and unit.is_large_shield_bearer():
                        shield_units.append(unit)
        shield_wall_button.visible=not shield_units.is_empty()
        if shield_units.is_empty():return
        var all_active:=true
        for unit in shield_units:
                if not unit.shield_wall_active:
                        all_active=false
                        break
        shield_wall_button.text="Cancel Shield Wall" if all_active else "Activate Shield Wall"

func toggle_selected_shield_wall()->void:
        if mp_client_command("shield_wall",{}):return
        var shield_units:Array[Node2D]=[]
        for unit in selected:
                if is_instance_valid(unit) and unit.team==local_player_team and unit.health>0 and unit.has_method("is_large_shield_bearer") and unit.is_large_shield_bearer():
                        shield_units.append(unit)
        if shield_units.is_empty():return
        var activate:=false
        for unit in shield_units:
                if not unit.shield_wall_active:
                        activate=true
                        break
        for unit in shield_units:
                unit.set_shield_wall_active(activate)
        refresh_shield_wall_button()
        help_label.text="Shield Wall activated" if activate else "Shield Wall cancelled"

func get_selected_siege_tower()->Node2D:
        var found:Node2D=null
        for unit in selected:
                if not is_instance_valid(unit) or unit.soldier_data==null or unit.soldier_data.unit_id!="siege_tower":continue
                if found!=null:return null
                found=unit
        return found

func refresh_siege_tower_buttons()->void:
        if not is_instance_valid(siege_tower_load_button) or not is_instance_valid(siege_tower_unload_button):return
        var tower:=get_selected_siege_tower()
        var selected_infantry:=0
        if tower!=null:
                for unit in selected:
                        if unit==tower or not is_instance_valid(unit) or unit.soldier_data==null:continue
                        if unit.soldier_data.role_ids.has("infantry") and unit.team==tower.team and not unit.sheltered and not unit.shelter_pending:
                                selected_infantry+=1
        siege_tower_load_button.visible=tower!=null and selected_infantry>0 and tower.transported_units.size()<SIEGE_TOWER_CAPACITY
        siege_tower_unload_button.visible=tower!=null and not tower.transported_units.is_empty()
        if tower!=null:
                siege_tower_unload_button.text="Choose Landing Point (%d)" % tower.transported_units.size()

func load_selected_soldiers_into_siege_tower()->void:
        var tower:=get_selected_siege_tower()
        if not is_instance_valid(tower) or tower.team!=local_player_team:return
        var loaded:=0
        for unit in selected.duplicate():
                if unit==tower or not is_instance_valid(unit) or unit.team!=tower.team or unit.health<=0 or unit.soldier_data==null:continue
                if not unit.soldier_data.role_ids.has("infantry"):continue
                if unit.sheltered or unit.shelter_pending or unit.position.distance_to(tower.position)>80.0:continue
                if tower.transported_units.size()>=SIEGE_TOWER_CAPACITY:break
                unit.clear_production_assignment()
                if unit.has_method("set_shield_wall_active") and unit.shield_wall_active:unit.set_shield_wall_active(false)
                unit.target=null
                unit.harvest_target_node=null
                unit.resume_harvest_node=null
                unit.storage_target=null
                unit.build_target_site=null
                unit.upgrade_target_building=null
                unit.moving=false
                unit.path_pending=false
                unit.route=PackedVector2Array()
                unit.route_index=0
                unit.sheltered=true
                unit.shelter_pending=false
                unit.shelter_tc=tower
                unit.visible=false
                tower.transported_units.append(unit)
                loaded+=1
        clear_selection()
        help_label.text="Loaded %d infantry into Siege Tower (%d/%d)." % [loaded,tower.transported_units.size(),SIEGE_TOWER_CAPACITY] if loaded>0 else "Move eligible infantry within 80 of the Siege Tower first."
        refresh_siege_tower_buttons()
        update_status()

func begin_siege_tower_unload()->void:
        var tower:=get_selected_siege_tower()
        if not is_instance_valid(tower) or tower.transported_units.is_empty():return
        active_siege_tower=tower
        siege_tower_unload_mode=true
        help_label.text="Tap a landing point across an enemy wall (within 260). Press Escape to cancel."

func siege_tower_crosses_enemy_wall(start_pos:Vector2,end_pos:Vector2)->bool:
        return siege_tower_crosses_wall_of_team(start_pos,end_pos,1)

# defender_team = the side whose walls/gates must be crossed (1 for the player, 0 for the AI).
func siege_tower_crosses_wall_of_team(start_pos:Vector2,end_pos:Vector2,defender_team:int)->bool:
        var structures:Array=enemy_buildings if defender_team==1 else buildings
        for structure in structures:
                if not is_instance_valid(structure) or structure.health<=0:continue
                if structure.building_type!="Wall" and not structure.is_gate:continue
                if structure.is_gate and structure.gate_is_open:continue
                var closest:=Geometry2D.get_closest_point_to_segment(structure.position,start_pos,end_pos)
                if closest.distance_to(structure.position)<38.0:return true
        return false

func unload_siege_tower_at(landing_pos:Vector2)->void:
        var tower:=active_siege_tower
        if not is_instance_valid(tower) or tower.health<=0 or tower.transported_units.is_empty():
                siege_tower_unload_mode=false
                active_siege_tower=null
                return
        if not is_position_inside_map(landing_pos) or tower.position.distance_to(landing_pos)>SIEGE_TOWER_MAX_UNLOAD_DISTANCE:
                help_label.text="Landing point must be on the map and within 260 of the Siege Tower."
                return
        var defender_team:=hostile_team_of(tower.team)
        if not siege_tower_crosses_wall_of_team(tower.position,landing_pos,defender_team):
                help_label.text="Choose a landing point on the other side of an enemy wall or closed gate."
                return
        unload_siege_tower_passengers_for_team(tower,landing_pos,defender_team)
        siege_tower_unload_mode=false
        active_siege_tower=null
        help_label.text="Unloaded %d soldier(s) beyond the wall. %d remain aboard." % [_last_siege_unload_count,tower.transported_units.size()]
        refresh_siege_tower_buttons()
        update_status()

var _last_siege_unload_count:=0

# Shared unload mechanics for both teams; the AI drops infantry behind the player's wall.
func unload_siege_tower_passengers_for_team(tower:Node2D,landing_pos:Vector2,defender_team:int)->int:
        if not is_instance_valid(tower) or tower.health<=0:return 0
        var offsets:Array[Vector2]=[Vector2(42,0),Vector2(-42,0),Vector2(0,42),Vector2(0,-42),Vector2(30,30),Vector2(-30,-30),Vector2(30,-30),Vector2(-30,30)]
        var unloaded:=0
        for passenger in tower.transported_units.duplicate():
                if not is_instance_valid(passenger):
                        tower.transported_units.erase(passenger)
                        continue
                for offset in offsets:
                        var candidate:=landing_pos+offset
                        if not is_position_inside_map(candidate) or is_unit_position_blocked(candidate,passenger):continue
                        passenger.position=candidate
                        passenger.sheltered=false
                        passenger.shelter_pending=false
                        passenger.shelter_tc=null
                        passenger.visible=true
                        passenger.destination=candidate
                        passenger.moving=false
                        passenger.path_pending=false
                        passenger.route=PackedVector2Array()
                        passenger.route_index=0
                        passenger.target=null
                        tower.transported_units.erase(passenger)
                        unloaded+=1
                        break
        _last_siege_unload_count=unloaded
        return unloaded

# AI mirror of load_selected_soldiers_into_siege_tower: boards nearby team-1 infantry.
func load_enemy_soldiers_into_siege_tower(tower:Node2D)->int:
        if not is_instance_valid(tower) or tower.health<=0 or tower.team!=1:return 0
        var loaded:=0
        for unit in units:
                if not is_instance_valid(unit) or unit.team!=1 or unit.health<=0 or unit.soldier_data==null:continue
                if unit.sheltered or unit.shelter_pending or unit.position.distance_to(tower.position)>80.0:continue
                if not unit.soldier_data.role_ids.has("infantry"):continue
                if tower.transported_units.size()>=SIEGE_TOWER_CAPACITY:break
                unit.clear_production_assignment()
                if unit.has_method("set_shield_wall_active") and unit.shield_wall_active:unit.set_shield_wall_active(false)
                unit.target=null
                unit.harvest_target_node=null
                unit.resume_harvest_node=null
                unit.storage_target=null
                unit.build_target_site=null
                unit.upgrade_target_building=null
                unit.moving=false
                unit.path_pending=false
                unit.route=PackedVector2Array()
                unit.route_index=0
                unit.sheltered=true
                unit.shelter_pending=false
                unit.shelter_tc=tower
                unit.visible=false
                tower.transported_units.append(unit)
                loaded+=1
        return loaded

# Drops the tower's infantry beyond the player's wall line, marching toward the wave target.
func enemy_siege_tower_unload_step(tower:Node2D,target_pos:Vector2)->int:
        if not is_instance_valid(tower) or tower.health<=0 or tower.transported_units.is_empty():return 0
        if tower.position.distance_to(target_pos)>SIEGE_TOWER_MAX_UNLOAD_DISTANCE:return 0
        var direction:Vector2=(target_pos-tower.position).normalized()
        for dist in [220.0,180.0,140.0,100.0]:
                var landing:Vector2=tower.position+direction*dist
                if not is_position_inside_map(landing):continue
                if not siege_tower_crosses_wall_of_team(tower.position,landing,0):continue
                var passengers:Array=tower.transported_units.duplicate()
                var unloaded:=unload_siege_tower_passengers_for_team(tower,landing,0)
                for passenger in passengers:
                        if is_instance_valid(passenger) and is_instance_valid(enemy_wave_target):
                                passenger.attack_target(enemy_wave_target)
                return unloaded
        return 0

func release_siege_tower_passengers(tower:Node2D)->void:
        if not is_instance_valid(tower) or tower.transported_units.is_empty():return
        var offsets:Array[Vector2]=[Vector2(48,0),Vector2(-48,0),Vector2(0,48),Vector2(0,-48),Vector2(48,48),Vector2(-48,-48),Vector2(48,-48),Vector2(-48,48)]
        var index:=0
        for passenger in tower.transported_units.duplicate():
                if not is_instance_valid(passenger):continue
                var candidate:=tower.position+offsets[index%offsets.size()]
                if not is_position_inside_map(candidate) or is_unit_position_blocked(candidate,passenger):
                        candidate=snap_to_map_cell(tower.position+offsets[(index+1)%offsets.size()])
                passenger.sheltered=false
                passenger.shelter_pending=false
                passenger.shelter_tc=null
                passenger.visible=true
                passenger.position=candidate
                passenger.destination=candidate
                passenger.moving=false
                passenger.path_pending=false
                passenger.route=PackedVector2Array()
                passenger.route_index=0
                tower.transported_units.erase(passenger)
                index+=1
        if active_siege_tower==tower:
                active_siege_tower=null
                siege_tower_unload_mode=false

func assign_worker_to_resource_production(worker:Node2D,resource_type:String)->void:
        if mp_client_command("assign_worker",{"worker":int(worker.get("net_id")) if is_instance_valid(worker) else -1,"resource":resource_type}):return
        if not is_instance_valid(worker):return
        var building_type={"wood":"Lumber Mill","food":"Mill","gold":"Gold Mine","stone":"Quarry"}.get(resource_type,"")
        if building_type=="":
                worker.clear_production_assignment()
                return
        if is_instance_valid(worker.production_target_building) and worker.production_target_building.building_type==building_type:
                return
        worker.clear_production_assignment()
        var nearest:Node2D=null
        var best_distance:=INF
        for building in team_buildings(worker.team):
                if is_instance_valid(building) and building.team==worker.team and building.is_complete and building.building_type==building_type and not is_instance_valid(building.production_worker):
                        var distance=worker.position.distance_to(building.position)
                        if distance<best_distance:
                                best_distance=distance
                                nearest=building
        if nearest!=null and nearest.register_production_worker(worker):
                worker.production_target_building=nearest

func attack_or_move(target_pos:Vector2) -> bool:
        if is_instance_valid(rally_setting_building):
                finish_setting_rally_point(target_pos)
                return not mp_client_world
        if mp_client_command("order",mp_order_params(target_pos)):return false
        if selected.is_empty(): return false
        if not active_pincer_flank.is_empty():
                var controls_formation:=false
                for chosen in selected:
                        if active_pincer_flank.get("participants",[]).has(chosen):controls_formation=true;break
                if controls_formation:
                        var commanded_enemy:Node2D=null
                        var enemy_distance:=55.0
                        for candidate in units:
                                if is_instance_valid(candidate) and candidate.team==hostile_team_of(local_player_team) and candidate.health>0:
                                        var distance:=candidate.position.distance_to(target_pos)
                                        if distance<enemy_distance:enemy_distance=distance;commanded_enemy=candidate
                        if commanded_enemy!=null:
                                var accepted:=issue_pincer_formation_attack(commanded_enemy)
                                if not accepted:help_label.text="Pincer attack could not start. Check that the formation is ready."
                                return accepted
                        else:
                                var accepted:=issue_pincer_formation_move(target_pos)
                                if not accepted:help_label.text="Pincer movement failed. Move to open ground and try again."
                                return accepted
        var resource_node:Node2D=null
        var resource_distance:=55.0
        for node in resource_nodes:
                if is_instance_valid(node) and node.amount>0:
                        var rd=node.position.distance_to(target_pos)
                        if rd<resource_distance:
                                resource_distance=rd
                                resource_node=node
        if resource_node!=null:
                var has_selected_worker:=false
                for worker in selected:
                        if is_instance_valid(worker) and worker.team==local_player_team and worker.soldier_data==null:
                                worker.harvest_target(resource_node)
                                has_selected_worker=true
                if has_selected_worker:
                        help_label.text="Harvest order issued!"
                        return true
        var site:Node2D=null
        var site_distance:=55.0
        for b in construction_sites:
                if is_instance_valid(b) and not b.is_complete:
                        var sd=b.position.distance_to(target_pos)
                        if sd<site_distance:
                                site_distance=sd
                                site=b
        if site!=null:
                var builders_assigned:=false
                for worker in selected:
                        if is_instance_valid(worker) and (worker.soldier_data==null or worker.soldier_data.unit_id!="medic"):
                                worker.build_target(site)
                                builders_assigned=true
                if builders_assigned:
                        help_label.text="Builders assigned!"
                        return true
        var enemy:Node2D=null
        var best_distance:=55.0
        var hostile_team:=hostile_team_of(local_player_team)
        for u in units:
                if is_instance_valid(u) and u.team==hostile_team:
                        var d=u.position.distance_to(target_pos)
                        if d<best_distance:
                                best_distance=d
                                enemy=u
        if enemy==null:
                for structure in team_buildings(hostile_team):
                        if is_instance_valid(structure) and structure.health>0:
                                var d=structure.position.distance_to(target_pos)
                                if d<best_distance:
                                        best_distance=d
                                        enemy=structure
        if enemy!=null:
                if not pending_pincer_flank.is_empty():
                        var pending_members:Array=pending_pincer_flank.get("participants",[])
                        for selected_unit in selected:
                                if pending_members.has(selected_unit):
                                        cancel_pincer_flank()
                                        break
                if not active_pincer_flank.is_empty():
                        if enemy==active_pincer_flank.get("target"):
                                var central_units:Array=active_pincer_flank.get("center",[])
                                for central_unit in selected:
                                        if central_units.has(central_unit) and is_instance_valid(central_unit):
                                                central_unit.attack_target(enemy)
                                help_label.text="Central infantry are assigned first; the cavalry wings will follow after the opening hit."
                                return true
                        cancel_pincer_flank()
                var attackable:=false
                for soldier in selected:
                        if is_instance_valid(soldier) and soldier.soldier_data!=null and soldier.soldier_data.unit_id!="medic":
                                soldier.hold_position=false
                                soldier.attack_target(enemy)
                                attackable=true
                if attackable:
                        help_label.text="Attack order issued!"
                else:
                        for medic in selected:
                                if is_instance_valid(medic):medic.move_to(target_pos,false)
                        help_label.text="Move order issued."
        else:
                if not pending_pincer_flank.is_empty():
                        var pending_members:Array=pending_pincer_flank.get("participants",[])
                        for unit in selected:
                                if pending_members.has(unit):
                                        cancel_pincer_flank()
                                        break
                if not active_pincer_flank.is_empty():
                        var active_members:Array=active_pincer_flank.get("participants",[])
                        for unit in selected:
                                if active_members.has(unit):
                                        cancel_pincer_flank()
                                        break
                if shielded_advance_enabled and not active_shielded_formation.is_empty():
                        var active_members:Array=active_shielded_formation.get("participants",[])
                        var selected_active_count:=0
                        for unit in selected:
                                if active_members.has(unit):selected_active_count+=1
                        if selected_active_count>0 and not issue_active_shielded_formation_move(target_pos):
                                help_label.text="Select all members of the active formation to move it, or switch formation OFF."
                                return false
                        if selected_active_count>0:
                                help_label.text="Shielded formation move order issued; ranks preserved."
                                return true
                arm_bait_flank_from_selection(target_pos)
                var reserve:Dictionary=pending_bait_flank.get("reserve",{}) if not pending_bait_flank.is_empty() else {}
                var movers:Array=[]
                for unit in selected:
                        if reserve.has(unit):
                                unit.move_to(reserve[unit],false)
                        else:
                                movers.append(unit)
                if movers.size()==1:
                        # A single unit should move to the exact point the player clicked.
                        movers[0].move_to(target_pos,false)
                elif not movers.is_empty():
                        var cavalry_ranks:Dictionary=FormationLayoutsScript.cavalry_move_rows(movers,target_pos)
                        if not cavalry_ranks.is_empty():
                                # Deployment drawings 5 and 6: pure cavalry ride in ranks —
                                # light cavalry abreast, heavy cavalry in two ranks.
                                for unit in cavalry_ranks:unit.move_to(cavalry_ranks[unit],false)
                        else:
                                # Assign randomized, obstacle-aware arrival positions around the order point.
                                var arrival_slots:=find_random_formation_positions(world_to_grid(target_pos),movers.size())
                                for i in range(movers.size()):
                                        if i<arrival_slots.size():
                                                movers[i].move_to(arrival_slots[i])
                                        else:
                                                # Safe fallback when the nearby area has too few free cells.
                                                movers[i].move_to(snap_to_map_cell(target_pos))
                if pending_bait_flank.is_empty():
                        help_label.text="Move order issued."
        return true

func find_random_formation_positions(center_cell:Vector2i,unit_count:int)->Array[Vector2]:
        var chosen:Array[Vector2]=[]
        # Expand the search area only when nearby terrain cannot fit the whole group.
        for radius in [3,5,7,10]:
                var candidates:Array[Vector2i]=[]
                for x in range(-radius,radius+1):
                        for y in range(-radius,radius+1):
                                var cell:=center_cell+Vector2i(x,y)
                                if cell.x<0 or cell.y<0 or cell.x>=GRID.x or cell.y>=GRID.y:
                                        continue
                                if not is_cell_blocked(cell,null):
                                        candidates.append(cell)
                candidates.shuffle()
                chosen.clear()
                for cell in candidates:
                        var candidate_pos:=grid_to_screen(cell)
                        var separated:=true
                        for existing_pos in chosen:
                                if candidate_pos.distance_to(existing_pos)<28.0:
                                        separated=false
                                        break
                        if separated:
                                chosen.append(candidate_pos)
                                if chosen.size()>=unit_count:
                                        return chosen
        return chosen

func update_view() -> void:
        position=camera_offset
        scale=Vector2(zoom_level,zoom_level)
        queue_redraw()


func update_pincer_attack_area_overlay()->void:
        if not is_instance_valid(pincer_area_overlay):return
        if pincer_area_visible:
                pincer_area_overlay.call("show_area",pincer_area_center,PINCER_AREA_RADIUS)
        else:
                pincer_area_overlay.call("clear_area")

# ==================== HUD redesign (layout-only) ====================
# The interface is reorganized to match the reference layout:
#   * full-width top bar: resource/population/selection chips, recruit
#     buttons and the game-control buttons (pause, save, load, replay,
#     settings, tech, language, collapse);
#   * bottom-left cluster: play toggles grid, zoom row and the minimap;
#   * an idle-units button next to the minimap with a collapsible list;
#   * a centered army command bar (Patrol / Protect / Defend / Hold /
#     Add Units | Shield Activate / Formations);
#   * a collapsible formations panel above the command bar that only lists
#     the tactic buttons currently eligible for the selection;
#   * a tabbed building panel (Economy / Military / Tech) bottom-right;
#   * a contextual action stack on the left for building/siege commands.
# Every button keeps its original variable, signal connection and visibility
# logic - only presentation and placement changed. No gameplay code moved.

var hud_hit_panels:Array[Control]=[]
var top_bar_row:HBoxContainer=null
var chip_wood_label:Label=null
var chip_food_label:Label=null
var chip_gold_label:Label=null
var chip_stone_label:Label=null
var chip_pop_label:Label=null
var chip_selected_label:Label=null
var chip_enemies_label:Label=null
var help_strip:PanelContainer=null
var bottom_left_panel:VBoxContainer=null
var unit_panel:VBoxContainer=null
var idle_menu_scroll:ScrollContainer=null
var command_bar_panel:PanelContainer=null
var building_panel_root:PanelContainer=null
var building_panel_box:VBoxContainer=null
var building_tab_buttons:Array=[]
var context_stack:VBoxContainer=null
var formations_button:Button=null
var formations_header_label:Label=null
var formations_panel:PanelContainer=null
var formations_row:GridContainer=null
var formations_empty_label:Label=null
var formations_panel_open:bool=false

func create_hud() -> void:
        hud=CanvasLayer.new()
        hud.process_mode=Node.PROCESS_MODE_ALWAYS
        add_child(hud)
        hud_hit_panels=[]
        _build_top_bar()
        # E9 (phase 20): the live army-balance bar sits top-center below the
        # top bar, refreshed every 0.5 simulated seconds by _process.
        power_bar=PowerBarScript.new()
        power_bar.name="PowerBar"
        power_bar.setup()
        power_bar.anchor_left=0.0
        power_bar.anchor_right=0.0
        power_bar.offset_left=8.0
        power_bar.offset_right=348.0
        power_bar.offset_top=48.0
        power_bar.offset_bottom=82.0
        hud.add_child(power_bar)
        _build_help_strip()
        _build_bottom_left()
        _build_unit_panel()
        _build_command_bar()
        _build_formations_panel()
        _build_building_panel()
        _build_context_stack()
        show_building_category("economy")

# --- HUD redesign helpers: shared styles for the reorganized panels ---
func make_hud_panel_style() -> StyleBoxFlat:
        var s:=StyleBoxFlat.new()
        s.bg_color=Color(0.10,0.10,0.11,0.93)
        s.border_color=Color(0.72,0.56,0.24,0.95)
        s.set_border_width_all(2)
        s.set_corner_radius_all(10)
        s.content_margin_left=6
        s.content_margin_right=6
        s.content_margin_top=5
        s.content_margin_bottom=5
        return s

func make_chip_style() -> StyleBoxFlat:
        var s:=StyleBoxFlat.new()
        s.bg_color=Color(0.15,0.14,0.13,0.92)
        s.border_color=Color(0.55,0.45,0.22,0.85)
        s.set_border_width_all(1)
        s.set_corner_radius_all(9)
        s.content_margin_left=8
        s.content_margin_right=8
        s.content_margin_top=3
        s.content_margin_bottom=3
        return s

func make_gold_button_style(bg:Color=Color(0.15,0.15,0.16,0.96),border:Color=Color(0.68,0.54,0.24,0.95)) -> StyleBoxFlat:
        var s:=StyleBoxFlat.new()
        s.bg_color=bg
        s.border_color=border
        s.set_border_width_all(1)
        s.set_corner_radius_all(8)
        s.content_margin_left=7
        s.content_margin_right=7
        s.content_margin_top=3
        s.content_margin_bottom=3
        return s

func polish_hud_button(b:Button,font_size:int=12) -> void:
        b.add_theme_font_size_override("font_size",font_size)
        b.add_theme_color_override("font_color",Color(0.95,0.91,0.80))
        b.add_theme_color_override("font_hover_color",Color(1.0,0.97,0.86))
        b.add_theme_color_override("font_pressed_color",Color(1.0,0.85,0.40))
        b.add_theme_color_override("font_disabled_color",Color(0.62,0.60,0.54))
        b.add_theme_stylebox_override("normal",make_gold_button_style())
        b.add_theme_stylebox_override("hover",make_gold_button_style(Color(0.20,0.19,0.16)))
        b.add_theme_stylebox_override("pressed",make_gold_button_style(Color(0.30,0.24,0.11),Color(0.95,0.78,0.30)))
        b.add_theme_stylebox_override("focus",StyleBoxEmpty.new())

func make_dot_icon(color:Color) -> ImageTexture:
        var img:=Image.create(10,10,false,Image.FORMAT_RGBA8)
        img.fill(color)
        return ImageTexture.create_from_image(img)

func _make_chip(row:HBoxContainer,icon_color:Color,key:String) -> Label:
        var chip:=PanelContainer.new()
        chip.add_theme_stylebox_override("panel",make_chip_style())
        row.add_child(chip)
        var box:=HBoxContainer.new()
        box.add_theme_constant_override("separation",5)
        chip.add_child(box)
        var dot:=ColorRect.new()
        dot.color=icon_color
        dot.custom_minimum_size=Vector2(10,10)
        dot.size_flags_vertical=Control.SIZE_SHRINK_CENTER
        box.add_child(dot)
        var lbl:=Label.new()
        lbl.text=I18NScript.t(key)
        lbl.add_theme_font_size_override("font_size",10)
        box.add_child(lbl)
        return lbl

# --- A. top bar: resources, counters, recruit and game controls ---
func _build_top_bar() -> void:
        var bar:=PanelContainer.new()
        bar.name="TopBar"
        bar.add_theme_stylebox_override("panel",make_hud_panel_style())
        bar.anchor_left=0.0
        bar.anchor_right=1.0
        bar.offset_left=6.0
        bar.offset_right=-6.0
        bar.offset_top=6.0
        bar.offset_bottom=52.0
        hud.add_child(bar)
        hud_hit_panels.append(bar)
        top_bar_row=HBoxContainer.new()
        top_bar_row.add_theme_constant_override("separation",4)
        bar.add_child(top_bar_row)
        # Resource and population chips: values stay wired to update_status().
        chip_wood_label=_make_chip(top_bar_row,Color(0.55,0.38,0.16),"chip_wood")
        chip_food_label=_make_chip(top_bar_row,Color(0.85,0.36,0.30),"chip_food")
        chip_gold_label=_make_chip(top_bar_row,Color(0.94,0.78,0.25),"chip_gold")
        chip_stone_label=_make_chip(top_bar_row,Color(0.62,0.66,0.70),"chip_stone")
        chip_pop_label=_make_chip(top_bar_row,Color(0.35,0.72,1.0),"chip_pop")
        chip_selected_label=_make_chip(top_bar_row,Color(0.40,0.90,0.55),"chip_selected")
        chip_enemies_label=_make_chip(top_bar_row,Color(0.90,0.25,0.20),"chip_enemies")
        # The recruit buttons keep their original handlers inside the top bar.
        recruit_worker_button=Button.new()
        recruit_worker_button.text="Worker (50 Food)"
        recruit_worker_button.custom_minimum_size=Vector2(98,34)
        recruit_worker_button.pressed.connect(start_worker_training)
        polish_hud_button(recruit_worker_button,9)
        top_bar_row.add_child(recruit_worker_button)
        var scout_button:=Button.new()
        scout_button.text="Scout (40 Food)"
        scout_button.custom_minimum_size=Vector2(94,34)
        scout_button.pressed.connect(recruit_scout)
        polish_hud_button(scout_button,9)
        top_bar_row.add_child(scout_button)
        var mid_spacer:=Control.new()
        mid_spacer.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        top_bar_row.add_child(mid_spacer)
        # The full live status text stays available to debug/tests (kept hidden
        # from the layout; the chips above are its compact presentation).
        status_label=Label.new()
        status_label.visible=false
        hud.add_child(status_label)
        var end_spacer:=Control.new()
        end_spacer.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        top_bar_row.add_child(end_spacer)
        var collapse:=Button.new()
        collapse.text="−"
        collapse.custom_minimum_size=Vector2(32,34)
        collapse.pressed.connect(toggle_hud)
        polish_hud_button(collapse,13)
        top_bar_row.add_child(collapse)
        pause_toggle_button=Button.new()
        pause_toggle_button.text=I18NScript.t("pause")
        pause_toggle_button.custom_minimum_size=Vector2(64,34)
        pause_toggle_button.pressed.connect(toggle_pause)
        polish_hud_button(pause_toggle_button,10)
        top_bar_row.add_child(pause_toggle_button)
        var save_btn:=Button.new()
        save_btn.text=I18NScript.t("btn_save")
        save_btn.custom_minimum_size=Vector2(46,34)
        save_btn.pressed.connect(ui_save_game)
        polish_hud_button(save_btn,10)
        top_bar_row.add_child(save_btn)
        var load_btn:=Button.new()
        load_btn.text=I18NScript.t("btn_load")
        load_btn.custom_minimum_size=Vector2(52,34)
        load_btn.pressed.connect(ui_load_game)
        polish_hud_button(load_btn,10)
        top_bar_row.add_child(load_btn)
        var replay_btn:=Button.new()
        replay_btn.text=I18NScript.t("btn_replay")
        replay_btn.custom_minimum_size=Vector2(60,34)
        replay_btn.pressed.connect(replay_last_match)
        polish_hud_button(replay_btn,10)
        top_bar_row.add_child(replay_btn)
        var settings_btn:=Button.new()
        settings_btn.text=I18NScript.t("settings")
        settings_btn.custom_minimum_size=Vector2(68,34)
        settings_btn.pressed.connect(toggle_settings)
        polish_hud_button(settings_btn,10)
        top_bar_row.add_child(settings_btn)
        tech_button=Button.new()
        tech_button.text=I18NScript.t("btn_tech")
        tech_button.custom_minimum_size=Vector2(48,34)
        tech_button.pressed.connect(toggle_tech_panel)
        polish_hud_button(tech_button,10)
        top_bar_row.add_child(tech_button)
        lang_button=Button.new()
        lang_button.text=I18NScript.t("lang_toggle")
        lang_button.custom_minimum_size=Vector2(74,34)
        lang_button.pressed.connect(func():
                I18NScript.toggle_language()
                lang_button.text=I18NScript.t("lang_toggle")
                refresh_phase13_texts())
        polish_hud_button(lang_button,10)
        top_bar_row.add_child(lang_button)

# Compact centered feedback strip for help_label (same variable, same uses).
func _build_help_strip() -> void:
        help_strip=PanelContainer.new()
        help_strip.name="HelpStrip"
        help_strip.add_theme_stylebox_override("panel",make_chip_style())
        help_strip.anchor_left=0.0
        help_strip.anchor_right=0.0
        help_strip.offset_left=6.0
        help_strip.offset_right=440.0
        help_strip.offset_top=86.0
        help_strip.offset_bottom=110.0
        help_strip.grow_horizontal=Control.GROW_DIRECTION_END
        hud.add_child(help_strip)
        hud_hit_panels.append(help_strip)
        help_label=Label.new()
        help_label.text="Tap unit, then tap destination. Drag empty map to pan."
        help_label.add_theme_font_size_override("font_size",11)
        help_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
        help_strip.add_child(help_label)

# --- C. bottom-left: toggles, zoom and the minimap ---
func _build_bottom_left() -> void:
        bottom_left_panel=VBoxContainer.new()
        bottom_left_panel.name="MinimapCluster"
        bottom_left_panel.anchor_left=0.0
        bottom_left_panel.anchor_right=0.0
        bottom_left_panel.anchor_top=1.0
        bottom_left_panel.anchor_bottom=1.0
        bottom_left_panel.offset_left=8.0
        bottom_left_panel.offset_right=232.0
        bottom_left_panel.offset_top=-266.0
        bottom_left_panel.offset_bottom=-8.0
        bottom_left_panel.add_theme_constant_override("separation",4)
        hud.add_child(bottom_left_panel)
        hud_hit_panels.append(bottom_left_panel)
        var toggles:=GridContainer.new()
        toggles.name="PlayToggles"
        toggles.columns=2
        toggles.add_theme_constant_override("h_separation",4)
        toggles.add_theme_constant_override("v_separation",4)
        bottom_left_panel.add_child(toggles)
        enemy_toggle_button=Button.new()
        enemy_toggle_button.text="Enemy: ON"
        enemy_toggle_button.custom_minimum_size=Vector2(110,32)
        enemy_toggle_button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        enemy_toggle_button.pressed.connect(toggle_enemy)
        polish_hud_button(enemy_toggle_button,11)
        toggles.add_child(enemy_toggle_button)
        enemy_difficulty_button=Button.new()
        enemy_difficulty_button.text="Difficulty: "+enemy_difficulty
        enemy_difficulty_button.custom_minimum_size=Vector2(110,32)
        enemy_difficulty_button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        enemy_difficulty_button.pressed.connect(cycle_enemy_difficulty)
        polish_hud_button(enemy_difficulty_button,11)
        toggles.add_child(enemy_difficulty_button)
        auto_attack_button=Button.new()
        auto_attack_button.text="Auto-Attack: ON"
        auto_attack_button.custom_minimum_size=Vector2(110,32)
        auto_attack_button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        auto_attack_button.pressed.connect(toggle_player_auto_attack)
        polish_hud_button(auto_attack_button,11)
        toggles.add_child(auto_attack_button)
        fog_button=Button.new()
        fog_button.text="Fog: ON"
        fog_button.custom_minimum_size=Vector2(110,32)
        fog_button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        fog_button.pressed.connect(toggle_fog)
        polish_hud_button(fog_button,11)
        toggles.add_child(fog_button)
        drag_select_button=Button.new()
        drag_select_button.text=I18NScript.t("drag_select_off")
        drag_select_button.custom_minimum_size=Vector2(224,32)
        drag_select_button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        drag_select_button.pressed.connect(toggle_drag_select)
        polish_hud_button(drag_select_button,11)
        toggles.add_child(drag_select_button)
        var zoom_row:=HBoxContainer.new()
        zoom_row.add_theme_constant_override("separation",4)
        bottom_left_panel.add_child(zoom_row)
        var zoom_in:=Button.new()
        zoom_in.text="+"
        zoom_in.custom_minimum_size=Vector2(42,30)
        zoom_in.pressed.connect(func(): change_zoom(1.15))
        polish_hud_button(zoom_in,14)
        zoom_row.add_child(zoom_in)
        var zoom_out:=Button.new()
        zoom_out.text="−"
        zoom_out.custom_minimum_size=Vector2(42,30)
        zoom_out.pressed.connect(func(): change_zoom(0.87))
        polish_hud_button(zoom_out,14)
        zoom_row.add_child(zoom_out)
        var flex:=Control.new()
        flex.size_flags_vertical=Control.SIZE_EXPAND_FILL
        bottom_left_panel.add_child(flex)
        minimap=Control.new()
        minimap.set_script(MinimapScript)
        bottom_left_panel.add_child(minimap)
        minimap.setup(self)

# --- C. unit selection: idle-units button with a collapsible list ---
func _build_unit_panel() -> void:
        unit_panel=VBoxContainer.new()
        unit_panel.name="UnitSelectPanel"
        unit_panel.anchor_left=0.0
        unit_panel.anchor_right=0.0
        unit_panel.anchor_top=1.0
        unit_panel.anchor_bottom=1.0
        unit_panel.offset_left=236.0
        unit_panel.offset_right=430.0
        unit_panel.offset_top=-56.0
        unit_panel.offset_bottom=-8.0
        hud.add_child(unit_panel)
        hud_hit_panels.append(unit_panel)
        var select_idle_button:=Button.new()
        select_idle_button.text=I18NScript.t("select_idle")
        select_idle_button.custom_minimum_size=Vector2(188,44)
        select_idle_button.pressed.connect(toggle_idle_unit_menu)
        polish_hud_button(select_idle_button,12)
        unit_panel.add_child(select_idle_button)
        # The unit-type list opens as a floating scroll ABOVE its button so it
        # never permanently covers the battlefield.
        idle_menu_scroll=ScrollContainer.new()
        idle_menu_scroll.name="IdleMenuScroll"
        idle_menu_scroll.visible=false
        idle_menu_scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
        idle_menu_scroll.add_theme_stylebox_override("panel",make_hud_panel_style())
        idle_menu_scroll.anchor_left=0.0
        idle_menu_scroll.anchor_right=0.0
        idle_menu_scroll.anchor_top=1.0
        idle_menu_scroll.anchor_bottom=1.0
        idle_menu_scroll.offset_left=236.0
        idle_menu_scroll.offset_right=430.0
        idle_menu_scroll.offset_top=-282.0
        idle_menu_scroll.offset_bottom=-58.0
        hud.add_child(idle_menu_scroll)
        hud_hit_panels.append(idle_menu_scroll)
        idle_unit_menu=VBoxContainer.new()
        idle_unit_menu.name="IdleUnitMenu"
        idle_unit_menu.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        idle_unit_menu.add_theme_constant_override("separation",3)
        idle_menu_scroll.add_child(idle_unit_menu)
        for entry in [["All Soldiers","all"],["Infantry","light_infantry"],["Heavy Infantry","heavy_infantry"],["Large Shield Bearers","large_shield_bearer"],["Spearmen","spearman"],["Archers","archer"],["Crossbowmen","crossbowman"],["Cavalry","cavalry"],["Light Cavalry","light_cavalry"],["Scouts","scout"],["Heavy Cavalry","heavy_cavalry"],["Medics","medic"],["Catapults","catapult"],["Battering Rams","battering_ram"],["Siege Towers","siege_tower"],["Idle Workers","workers"]]:
                var idle_type_button:=Button.new()
                idle_type_button.text=entry[0]
                idle_type_button.custom_minimum_size=Vector2(178,36)
                idle_type_button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
                idle_type_button.pressed.connect(select_idle_units.bind(entry[1]))
                polish_hud_button(idle_type_button,12)
                idle_unit_menu.add_child(idle_type_button)

# --- E. bottom-center: the main army command bar ---
func _build_command_bar() -> void:
        command_bar_panel=PanelContainer.new()
        command_bar_panel.name="CommandBar"
        command_bar_panel.add_theme_stylebox_override("panel",make_hud_panel_style())
        command_bar_panel.anchor_left=0.5
        command_bar_panel.anchor_right=0.5
        command_bar_panel.anchor_top=1.0
        command_bar_panel.anchor_bottom=1.0
        command_bar_panel.offset_left=-208.0
        command_bar_panel.offset_right=+358.0
        command_bar_panel.offset_top=-72.0
        command_bar_panel.offset_bottom=-8.0
        command_bar_panel.grow_vertical=Control.GROW_DIRECTION_BEGIN
        hud.add_child(command_bar_panel)
        hud_hit_panels.append(command_bar_panel)
        var row:=HBoxContainer.new()
        row.name="CommandRow"
        row.alignment=BoxContainer.ALIGNMENT_CENTER
        row.add_theme_constant_override("separation",4)
        command_bar_panel.add_child(row)
        patrol_button=Button.new()
        patrol_button.text=I18NScript.t("patrol_btn")
        patrol_button.custom_minimum_size=Vector2(74,54)
        patrol_button.icon=make_dot_icon(Color(0.35,0.80,0.95))
        patrol_button.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
        patrol_button.visible=false
        patrol_button.pressed.connect(begin_patrol_targeting)
        polish_hud_button(patrol_button,10)
        row.add_child(patrol_button)
        protect_building_button=Button.new()
        protect_building_button.text=I18NScript.t("protect_building_btn")
        protect_building_button.custom_minimum_size=Vector2(74,54)
        protect_building_button.icon=make_dot_icon(Color(1.0,0.78,0.25))
        protect_building_button.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
        protect_building_button.visible=false
        protect_building_button.pressed.connect(begin_protect_building_targeting)
        polish_hud_button(protect_building_button,10)
        row.add_child(protect_building_button)
        defend_zone_button=Button.new()
        defend_zone_button.text=I18NScript.t("defend_zone_btn")
        defend_zone_button.custom_minimum_size=Vector2(74,54)
        defend_zone_button.icon=make_dot_icon(Color(0.45,0.85,0.40))
        defend_zone_button.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
        defend_zone_button.visible=false
        defend_zone_button.pressed.connect(begin_defend_zone_targeting)
        polish_hud_button(defend_zone_button,10)
        row.add_child(defend_zone_button)
        hold_button=Button.new()
        hold_button.text="Hold Position"
        hold_button.custom_minimum_size=Vector2(74,54)
        hold_button.icon=make_dot_icon(Color(0.95,0.60,0.20))
        hold_button.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
        hold_button.visible=false
        hold_button.pressed.connect(toggle_selected_hold)
        polish_hud_button(hold_button,10)
        row.add_child(hold_button)
        add_selection_mode_button=Button.new()
        add_selection_mode_button.text="Add Units: OFF"
        add_selection_mode_button.custom_minimum_size=Vector2(74,54)
        add_selection_mode_button.icon=make_dot_icon(Color(0.90,0.90,0.90))
        add_selection_mode_button.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
        add_selection_mode_button.pressed.connect(toggle_add_selection_mode)
        polish_hud_button(add_selection_mode_button,10)
        row.add_child(add_selection_mode_button)
        var sep:=ColorRect.new()
        sep.color=Color(0.72,0.56,0.24,0.70)
        sep.custom_minimum_size=Vector2(2,50)
        sep.size_flags_vertical=Control.SIZE_SHRINK_CENTER
        row.add_child(sep)
        shield_wall_button=Button.new()
        shield_wall_button.text="Activate Shield Wall"
        shield_wall_button.custom_minimum_size=Vector2(74,54)
        shield_wall_button.icon=make_dot_icon(Color(0.35,0.60,1.0))
        shield_wall_button.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
        shield_wall_button.visible=false
        shield_wall_button.pressed.connect(toggle_selected_shield_wall)
        polish_hud_button(shield_wall_button,10)
        row.add_child(shield_wall_button)
        # UI-only entry point: reveals the tactic buttons that are currently
        # eligible for the selection (existing buttons, existing logic). No
        # dot icon here so the single-word label always fits without breaks.
        formations_button=Button.new()
        formations_button.text=I18NScript.t("formations_btn")
        formations_button.custom_minimum_size=Vector2(74,54)
        formations_button.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
        formations_button.pressed.connect(toggle_formations_panel)
        polish_hud_button(formations_button,10)
        row.add_child(formations_button)

# --- F. dynamic formations panel above the command bar ---
func _build_formations_panel() -> void:
        formations_panel=PanelContainer.new()
        formations_panel.name="FormationsPanel"
        formations_panel.add_theme_stylebox_override("panel",make_hud_panel_style())
        formations_panel.anchor_left=0.5
        formations_panel.anchor_right=0.5
        formations_panel.anchor_top=1.0
        formations_panel.anchor_bottom=1.0
        formations_panel.offset_left=-208.0
        formations_panel.offset_right=+358.0
        formations_panel.offset_top=-238.0
        formations_panel.offset_bottom=-76.0
        formations_panel.grow_vertical=Control.GROW_DIRECTION_BEGIN
        # The panel stays in the tree (visible) so its grid always lays out
        # its buttons; closing parks it just above the viewport instead of
        # hiding it, which keeps every button rect valid for the layout
        # regression test and for tap hit-testing.
        hud.add_child(formations_panel)
        hud_hit_panels.append(formations_panel)
        var box:=VBoxContainer.new()
        box.add_theme_constant_override("separation",4)
        formations_panel.add_child(box)
        formations_header_label=Label.new()
        formations_header_label.text=I18NScript.t("formations_title")
        formations_header_label.add_theme_font_size_override("font_size",12)
        box.add_child(formations_header_label)
        formations_row=GridContainer.new()
        formations_row.name="FormationsRow"
        formations_row.columns=3
        formations_row.add_theme_constant_override("h_separation",5)
        formations_row.add_theme_constant_override("v_separation",5)
        box.add_child(formations_row)
        phalanx_button=Button.new()
        phalanx_button.text="Phalanx (Brace)"
        phalanx_button.custom_minimum_size=Vector2(160,42)
        phalanx_button.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
        phalanx_button.visible=false
        phalanx_button.pressed.connect(activate_unbreakable_phalanx)
        polish_hud_button(phalanx_button,11)
        formations_row.add_child(phalanx_button)
        pincer_flank_button=Button.new()
        pincer_flank_button.text="Pincer Flank: OFF"
        pincer_flank_button.custom_minimum_size=Vector2(160,42)
        pincer_flank_button.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
        pincer_flank_button.visible=false
        pincer_flank_button.pressed.connect(toggle_pincer_flank)
        polish_hud_button(pincer_flank_button,11)
        formations_row.add_child(pincer_flank_button)
        pincer_attack_area_button=Button.new()
        pincer_attack_area_button.text="Pincer Area: SELECT"
        pincer_attack_area_button.custom_minimum_size=Vector2(160,42)
        pincer_attack_area_button.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
        pincer_attack_area_button.visible=false
        pincer_attack_area_button.pressed.connect(begin_pincer_area_targeting)
        polish_hud_button(pincer_attack_area_button,11)
        formations_row.add_child(pincer_attack_area_button)
        volley_focus_button=Button.new()
        volley_focus_button.text="Volley Focus (6+)"
        volley_focus_button.custom_minimum_size=Vector2(160,42)
        volley_focus_button.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
        volley_focus_button.visible=false
        volley_focus_button.pressed.connect(begin_volley_focus_targeting)
        polish_hud_button(volley_focus_button,11)
        formations_row.add_child(volley_focus_button)
        shielded_advance_button=Button.new()
        shielded_advance_button.text="Shielded Advance (2+2)"
        shielded_advance_button.custom_minimum_size=Vector2(160,42)
        shielded_advance_button.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
        shielded_advance_button.visible=false
        shielded_advance_button.pressed.connect(begin_shielded_advance_targeting)
        polish_hud_button(shielded_advance_button,11)
        formations_row.add_child(shielded_advance_button)
        fighting_retreat_button=Button.new()
        fighting_retreat_button.text="Fighting Retreat"
        fighting_retreat_button.custom_minimum_size=Vector2(160,42)
        fighting_retreat_button.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
        fighting_retreat_button.visible=false
        fighting_retreat_button.pressed.connect(activate_fighting_retreat)
        polish_hud_button(fighting_retreat_button,11)
        formations_row.add_child(fighting_retreat_button)
        siege_escort_button=Button.new()
        siege_escort_button.text="Siege Escort"
        siege_escort_button.custom_minimum_size=Vector2(160,42)
        siege_escort_button.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
        siege_escort_button.visible=false
        siege_escort_button.pressed.connect(activate_siege_escort)
        polish_hud_button(siege_escort_button,11)
        formations_row.add_child(siege_escort_button)
        formations_empty_label=Label.new()
        formations_empty_label.text=I18NScript.t("no_formations")
        formations_empty_label.add_theme_font_size_override("font_size",11)
        formations_empty_label.visible=false
        box.add_child(formations_empty_label)
        _set_formations_panel_docked(false)

# Park/dock the formations panel. Docked: right above the command bar.
# Parked: fully above the viewport (the design space is always 1280x720
# under the canvas_items stretch, so -720 clears every window size).
func _set_formations_panel_docked(open:bool) -> void:
        if not is_instance_valid(formations_panel):return
        if open:
                formations_panel.offset_top=-238.0
                formations_panel.offset_bottom=-76.0
        else:
                formations_panel.offset_top=-1560.0
                formations_panel.offset_bottom=-1440.0

func toggle_formations_panel() -> void:
        formations_panel_open=not formations_panel_open
        _set_formations_panel_docked(formations_panel_open)
        refresh_formations_panel()

# Keeps the formations panel in sync with the per-frame eligibility
# refreshers: when open it lists only the tactic buttons that are currently
# eligible and shows a hint when none are. When closed the panel is parked
# off-screen without touching the buttons' own visibility logic (active
# tactics keep their existing states). The contextual action stack collapses
# to zero height while none of its buttons is visible.
func refresh_formations_panel() -> void:
        if not is_instance_valid(formations_panel):return
        if formations_panel_open:
                var any:=false
                if is_instance_valid(formations_row):
                        for child in formations_row.get_children():
                                if child is Control and child.visible:any=true
                if is_instance_valid(formations_empty_label):formations_empty_label.visible=not any
        if is_instance_valid(context_stack):
                var context_any:=false
                for child in context_stack.get_children():
                        if child is Control and child.visible:context_any=true
                context_stack.visible=context_any

# --- D. bottom-right: tabbed building construction panel ---
func _build_building_panel() -> void:
        building_panel_root=PanelContainer.new()
        building_panel_root.name="BuildingPanel"
        building_panel_root.add_theme_stylebox_override("panel",make_hud_panel_style())
        building_panel_root.anchor_left=1.0
        building_panel_root.anchor_right=1.0
        building_panel_root.anchor_top=1.0
        building_panel_root.anchor_bottom=1.0
        building_panel_root.offset_left=-276.0
        building_panel_root.offset_right=-8.0
        building_panel_root.offset_top=-246.0
        building_panel_root.offset_bottom=-8.0
        building_panel_root.grow_vertical=Control.GROW_DIRECTION_BEGIN
        hud.add_child(building_panel_root)
        hud_hit_panels.append(building_panel_root)
        building_panel_box=VBoxContainer.new()
        building_panel_box.add_theme_constant_override("separation",4)
        building_panel_root.add_child(building_panel_box)
        var tab_row:=HBoxContainer.new()
        tab_row.name="BuildingTabs"
        tab_row.add_theme_constant_override("separation",4)
        building_panel_box.add_child(tab_row)
        var economy_tab:=Button.new()
        economy_tab.text=I18NScript.t("tab_economy")
        economy_tab.toggle_mode=true
        economy_tab.custom_minimum_size=Vector2(80,34)
        economy_tab.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        economy_tab.pressed.connect(show_building_category.bind("economy"))
        polish_hud_button(economy_tab,12)
        tab_row.add_child(economy_tab)
        var military_tab:=Button.new()
        military_tab.text=I18NScript.t("tab_military")
        military_tab.toggle_mode=true
        military_tab.custom_minimum_size=Vector2(80,34)
        military_tab.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        military_tab.pressed.connect(show_building_category.bind("military"))
        polish_hud_button(military_tab,12)
        tab_row.add_child(military_tab)
        var tech_tab:=Button.new()
        tech_tab.text=I18NScript.t("tab_tech")
        tech_tab.toggle_mode=true
        tech_tab.custom_minimum_size=Vector2(80,34)
        tech_tab.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        tech_tab.pressed.connect(show_building_category.bind("science"))
        polish_hud_button(tech_tab,12)
        tab_row.add_child(tech_tab)
        building_tab_buttons=[[economy_tab,"economy","tab_economy"],[military_tab,"military","tab_military"],[tech_tab,"science","tab_tech"]]
        var scroll:=ScrollContainer.new()
        scroll.name="BuildingGridScroll"
        scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
        scroll.custom_minimum_size=Vector2(252,168)
        building_panel_box.add_child(scroll)
        building_category_panel=VBoxContainer.new()
        building_category_panel.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        building_category_panel.add_theme_constant_override("separation",4)
        scroll.add_child(building_category_panel)

func refresh_building_tabs() -> void:
        for entry in building_tab_buttons:
                var tab:Button=entry[0]
                if not is_instance_valid(tab):continue
                tab.button_pressed=str(entry[1])==current_building_category
                tab.text=I18NScript.t(str(entry[2]))

# --- G. contextual actions (building site / siege tower) on the left ---
func _build_context_stack() -> void:
        context_stack=VBoxContainer.new()
        context_stack.name="ContextStack"
        context_stack.anchor_left=0.0
        context_stack.anchor_right=0.0
        context_stack.anchor_top=0.0
        context_stack.anchor_bottom=0.0
        context_stack.offset_left=8.0
        context_stack.offset_right=250.0
        context_stack.offset_top=156.0
        context_stack.offset_bottom=560.0
        context_stack.add_theme_constant_override("separation",4)
        context_stack.visible=false
        hud.add_child(context_stack)
        hud_hit_panels.append(context_stack)
        cancel_build_button=Button.new()
        cancel_build_button.text=I18NScript.t("cancel_build")
        cancel_build_button.custom_minimum_size=Vector2(200,40)
        cancel_build_button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        cancel_build_button.visible=false
        cancel_build_button.pressed.connect(cancel_selected_construction)
        polish_hud_button(cancel_build_button,12)
        context_stack.add_child(cancel_build_button)
        demolish_building_button=Button.new()
        demolish_building_button.text=I18NScript.t("demolish")
        demolish_building_button.custom_minimum_size=Vector2(200,40)
        demolish_building_button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        demolish_building_button.visible=false
        demolish_building_button.pressed.connect(demolish_selected_building)
        polish_hud_button(demolish_building_button,12)
        context_stack.add_child(demolish_building_button)
        upgrade_town_center_button=Button.new()
        upgrade_town_center_button.text=I18NScript.t("upgrade_tc")
        upgrade_town_center_button.custom_minimum_size=Vector2(200,40)
        upgrade_town_center_button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        upgrade_town_center_button.visible=false
        upgrade_town_center_button.pressed.connect(upgrade_selected_town_center)
        polish_hud_button(upgrade_town_center_button,12)
        context_stack.add_child(upgrade_town_center_button)
        upgrade_building_button=Button.new()
        upgrade_building_button.text=I18NScript.t("upgrade_building")
        upgrade_building_button.custom_minimum_size=Vector2(200,40)
        upgrade_building_button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        upgrade_building_button.visible=false
        upgrade_building_button.pressed.connect(upgrade_selected_building)
        polish_hud_button(upgrade_building_button,12)
        context_stack.add_child(upgrade_building_button)
        recall_workers_button=Button.new()
        recall_workers_button.text=I18NScript.t("recall_workers")
        recall_workers_button.custom_minimum_size=Vector2(200,40)
        recall_workers_button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        recall_workers_button.visible=false
        recall_workers_button.pressed.connect(toggle_recall_workers)
        polish_hud_button(recall_workers_button,12)
        context_stack.add_child(recall_workers_button)
        siege_tower_load_button=Button.new()
        siege_tower_load_button.text="Load Selected Infantry"
        siege_tower_load_button.custom_minimum_size=Vector2(200,44)
        siege_tower_load_button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        siege_tower_load_button.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
        siege_tower_load_button.visible=false
        siege_tower_load_button.pressed.connect(load_selected_soldiers_into_siege_tower)
        polish_hud_button(siege_tower_load_button,12)
        context_stack.add_child(siege_tower_load_button)
        siege_tower_unload_button=Button.new()
        siege_tower_unload_button.text="Choose Landing Point"
        siege_tower_unload_button.custom_minimum_size=Vector2(200,44)
        siege_tower_unload_button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        siege_tower_unload_button.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
        siege_tower_unload_button.visible=false
        siege_tower_unload_button.pressed.connect(begin_siege_tower_unload)
        polish_hud_button(siege_tower_unload_button,12)
        context_stack.add_child(siege_tower_unload_button)

var building_category_panel:VBoxContainer
var current_building_category: String = ""

func show_building_category(category:String)->void:
        if not is_instance_valid(building_category_panel):return
        current_building_category=category
        for child in building_category_panel.get_children():child.queue_free()
        building_category_panel.visible=true
        var title:=Label.new()
        title.text=I18NScript.t("economy_cat") if category=="economy" else I18NScript.t("military_cat") if category=="military" else I18NScript.t("science_cat")
        title.add_theme_font_size_override("font_size",12)
        building_category_panel.add_child(title)
        var names:Array[String]=[]
        if category=="economy":
                names=["Farm","House","Wall","Store","Lumber","Quarry","Gold","Mill","Market","Motivation"]
        elif category=="military":
                names=["Barracks","Tower","Watchtower","Archery","Stable","Siege","Blacksmith","Keep","Generals Hall","Trench","Bridge","Spike Trap","Pit Trap","Archers","Cannon","Beacon"]
        else:
                names=["Healing Center","University"]
        # The building list lives in the tabbed bottom-right panel: one clean
        # 3-column grid per category, same buttons, same placement handler.
        var grid:=GridContainer.new()
        grid.columns=3
        grid.add_theme_constant_override("h_separation",4)
        grid.add_theme_constant_override("v_separation",4)
        building_category_panel.add_child(grid)
        for display_name in names:
                var button:=Button.new()
                button.text=display_name
                button.custom_minimum_size=Vector2(78,48)
                button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
                button.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
                button.pressed.connect(begin_placement.bind(resolve_building_name(display_name)))
                polish_hud_button(button,11)
                grid.add_child(button)
        refresh_building_tabs()

func resolve_building_name(display_name:String)->String:
        return {"Tower":"Guard Tower","Store":"Warehouse","Lumber":"Lumber Mill","Gold":"Gold Mine","Motivation":"Motivation Center","Archery":"Archery Range","Siege":"Siege Workshop","Archers":"Archer Tower","Cannon":"Cannon Tower","Beacon":"Beacon Tower"}.get(display_name,display_name)

func close_building_category()->void:
        current_building_category=""
        if is_instance_valid(building_category_panel):
                building_category_panel.visible=false
                for child in building_category_panel.get_children():child.queue_free()

func toggle_hud()->void:
        hud_collapsed=not hud_collapsed
        # Master switch for the playfield furniture: everything except the
        # top bar (and the always-contextual action stack) folds away.
        if is_instance_valid(bottom_left_panel):bottom_left_panel.visible=not hud_collapsed
        if is_instance_valid(unit_panel):unit_panel.visible=not hud_collapsed
        if is_instance_valid(command_bar_panel):command_bar_panel.visible=not hud_collapsed
        if is_instance_valid(building_panel_root):building_panel_root.visible=not hud_collapsed
        if is_instance_valid(help_strip):help_strip.visible=not hud_collapsed
        if hud_collapsed:
                if is_instance_valid(idle_menu_scroll):idle_menu_scroll.visible=false
                formations_panel_open=false
                _set_formations_panel_docked(false)

func change_zoom(factor:float)->void:
        zoom_level=clamp(zoom_level*factor,0.35,2.2)
        update_view()

func make_panel_style() -> StyleBoxFlat:
        var s:=StyleBoxFlat.new()
        s.bg_color=Color(0.07,0.09,0.07,0.88)
        s.border_color=Color(0.55,0.48,0.3,0.9)
        s.set_border_width_all(2)
        s.set_corner_radius_all(6)
        s.content_margin_left=6
        s.content_margin_right=6
        s.content_margin_top=4
        s.content_margin_bottom=4
        return s

# Production uses the building the player selected when it matches the required type;
# otherwise it falls back to the first matching building of the given team.
func find_production_building(building_type:String,require_complete:bool=true,team:int=-1)->Node2D:
        var owner_team:=local_player_team if team<0 else team
        var chosen:=selected_building
        if is_instance_valid(chosen) and chosen.team==owner_team and chosen.building_type==building_type and chosen.health>0 and (chosen.is_complete or not require_complete):
                return chosen
        for b in team_buildings(owner_team):
                if is_instance_valid(b) and b.team==owner_team and b.building_type==building_type and b.health>0 and (b.is_complete or not require_complete):
                        return b
        return null

var worker_training_center:Node2D=null

func start_worker_training(team:int=-1)->void:
        if team<0 and mp_client_command("train_worker",{}):return
        var owner_team:=local_player_team if team<0 else team
        if float(team_worker_training_remaining.get(owner_team,0.0))>0.0:
                return
        if team_population(owner_team)>=team_population_cap(owner_team):
                help_label.text="Population limit reached — build Houses"
                return
        if int(team_resources(owner_team).get("food",0))<50:
                help_label.text="Worker recruitment costs 50 Food"
                return
        var tc:Node2D=find_production_building("Town Center",false,owner_team)
        if tc==null:
                help_label.text="Town Center unavailable"
                return
        team_worker_training_center[owner_team]=tc
        team_resources(owner_team)["food"]=int(team_resources(owner_team)["food"])-50;economy_ledger_spend(owner_team,"food",50)
        team_worker_training_remaining[owner_team]=WORKER_TRAINING_TIME
        if is_instance_valid(recruit_worker_button):
                recruit_worker_button.disabled=true
                recruit_worker_button.text="Training: 10s"
        help_label.text="Worker training started (10 seconds)"
        update_status()

func complete_worker_training(team:int=-1)->void:
        var owner_team:=local_player_team if team<0 else team
        var tc:Node2D=team_worker_training_center.get(owner_team)
        if not is_instance_valid(tc) or tc.health<=0:
                tc=find_production_building("Town Center",false,owner_team)
        team_worker_training_center[owner_team]=null
        team_worker_training_remaining[owner_team]=0.0
        if tc==null:
                help_label.text="Worker training cancelled — Town Center destroyed"
                if is_instance_valid(recruit_worker_button):
                        recruit_worker_button.disabled=false
                        recruit_worker_button.text="Worker (50 Food)"
                return
        var worker:Node2D=UnitScene.instantiate()
        add_child(worker)
        worker.set_team(owner_team)
        worker.position=find_spawn_position(tc.position)
        units.append(worker)
        team_add_population(owner_team,1)
        if is_instance_valid(recruit_worker_button):
                recruit_worker_button.disabled=false
                recruit_worker_button.text="Worker (50 Food)"
        help_label.text="Worker recruited!"
        update_status()

const LIGHT_INFANTRY_DATA:Resource=preload("res://resources/soldiers/light_infantry.tres")
const ARCHER_DATA:Resource=preload("res://resources/soldiers/archer.tres")
const CAVALRY_DATA:Resource=preload("res://resources/soldiers/cavalry.tres")
const LIGHT_CAVALRY_DATA:Resource=preload("res://resources/soldiers/light_cavalry.tres")
const HEAVY_CAVALRY_DATA:Resource=preload("res://resources/soldiers/heavy_cavalry.tres")
const HEAVY_INFANTRY_DATA:Resource=preload("res://resources/soldiers/heavy_infantry.tres")
const CATAPULT_DATA:Resource=preload("res://resources/soldiers/catapult.tres")
const BATTERING_RAM_DATA:Resource=preload("res://resources/soldiers/battering_ram.tres")
const SIEGE_TOWER_DATA:Resource=preload("res://resources/soldiers/siege_tower.tres")
const MEDIC_DATA:Resource=preload("res://resources/soldiers/medic.tres")
const SCOUT_DATA:Resource=preload("res://resources/soldiers/scout.tres")
const SPEARMAN_DATA:Resource=preload("res://resources/soldiers/spearman.tres")
const CROSSBOWMAN_DATA:Resource=preload("res://resources/soldiers/crossbowman.tres")
const LARGE_SHIELD_BEARER_DATA:Resource=preload("res://resources/soldiers/large_shield_bearer.tres")

const BLACKSMITH_GROUP_BY_UNIT:Dictionary={
        "light_infantry":"barracks","heavy_infantry":"barracks","spearman":"barracks","large_shield_bearer":"barracks",
        "archer":"archery","crossbowman":"archery",
        "cavalry":"stable","light_cavalry":"stable","heavy_cavalry":"stable"
}

func apply_blacksmith_bonuses(unit:Node2D, group:String)->void:
        if not is_instance_valid(unit) or unit.soldier_data==null:return
        if group not in ["barracks","archery","stable"]:return
        unit.blacksmith_group=group
        var source_id="blacksmith:"+group
        # Replace this group's complete Blacksmith contribution from its current tier.
        # This keeps recruitment and upgrades on the same idempotent path.
        unit.remove_unit_modifiers_by_source(source_id)
        var tiers:Dictionary=blacksmith_upgrades if unit.team==0 else enemy_blacksmith_upgrades
        var attack_tier=int(tiers.get(group+"_attack",0))
        var defense_tier=int(tiers.get(group+"_defense",0))
        if attack_tier>=1:
                unit.add_unit_modifier(source_id+":attack",source_id,{
                        "attack_damage":{"mode":"additive_percent","value":1.0 if attack_tier>=2 else 0.5}
                })
        if defense_tier>=1:
                unit.add_unit_modifier(source_id+":defense",source_id,{
                        "damage_reduction":{"mode":"reduction","value":0.5 if defense_tier>=2 else 0.25}
                })

# The AI buys Blacksmith upgrades with its own stock: one permanent path, level 1 until its Blacksmith is upgraded.
func enemy_blacksmith_level()->int:
        for b in enemy_buildings:
                if is_instance_valid(b) and b.building_type=="Blacksmith" and b.is_complete and b.health>0:return b.building_upgrade_level
        return 0

func purchase_enemy_blacksmith_upgrade(key:String)->bool:
        return bool(purchase_blacksmith_for_team(1,find_production_building("Blacksmith",true,1),key).ok)

func find_blacksmith_level(team:int=-1)->int:
        var owner_team:=local_player_team if team<0 else team
        for b in team_buildings(owner_team):
                if is_instance_valid(b) and b.team==owner_team and b.building_type=="Blacksmith" and b.is_complete and b.health>0:return b.building_upgrade_level
        # Same rule for both teams (PvP prep): no completed Blacksmith means
        # level 0, so no upgrade tier can be bought (parity with the AI rule).
        return 0

func team_blacksmith_path(team:int)->String:
        return blacksmith_path if team==0 else enemy_blacksmith_path

func set_team_blacksmith_path(team:int,path:String)->void:
        if mp_client_world:return
        if team==0:blacksmith_path=path
        else:enemy_blacksmith_path=path

func activate_blacksmith_upgrade(key:String)->void:
        var smith:=selected_building
        if mp==null and not mp_client_world:smith=find_production_building("Blacksmith",true,local_player_team)
        if mp_client_command("blacksmith",{"building":mp_entity_id(smith),"key":key}):return
        mp_show_operation_result(purchase_blacksmith_for_team(local_player_team,smith,key))

const BLACKSMITH_KEYS: Array[String] = ["barracks_attack","archery_attack","stable_attack","barracks_defense","archery_defense","stable_defense"]

func choose_blacksmith_path(path:String,smith:Node2D)->void:
        if mp_client_command("blacksmith_path",{"building":mp_entity_id(smith),"path":path}):return
        mp_show_operation_result(select_blacksmith_path_for_team(local_player_team,smith,path))
        refresh_blacksmith_window()

func select_blacksmith_path_for_team(team:int,smith:Node2D,path:String)->Dictionary:
        if mp_client_world or not mp_valid_building(smith,team,"Blacksmith"):return mp_operation_result(false,"Blacksmith unavailable.")
        if path not in ["attack","defense"]:return mp_operation_result(false,"Unknown specialization.")
        if team_blacksmith_path(team)!="":return mp_operation_result(false,"Permanent path already locked.")
        set_team_blacksmith_path(team,path)
        return mp_operation_result(true,"Permanent path locked: "+path.capitalize())

func purchase_blacksmith_for_team(owner_team:int,smith:Node2D,key:String)->Dictionary:
        if mp_client_world or not mp_valid_building(smith,owner_team,"Blacksmith"):return mp_operation_result(false,"Blacksmith unavailable.")
        if key not in BLACKSMITH_KEYS:return mp_operation_result(false,"Unknown Blacksmith upgrade.")
        var tiers:Dictionary=blacksmith_upgrades if owner_team==0 else enemy_blacksmith_upgrades
        var current_tier=int(tiers.get(key,0))
        if current_tier>=2:return mp_operation_result(false,"Fully upgraded.")
        # ONE permanent specialization path per team, identical rule both sides
        # (PvP prep): once locked, only that path's attack/defense keys can be
        # bought (the troop group stays free within the locked path).
        var locked_path:=team_blacksmith_path(owner_team)
        var key_path:="attack" if key.ends_with("_attack") else "defense"
        if locked_path!="" and key_path!=locked_path:
                return mp_operation_result(false,"Permanent path locked: %s upgrades only" % locked_path.capitalize())
        var smith_level:int=smith.building_upgrade_level
        if current_tier==1 and smith_level<2:
                return mp_operation_result(false,"Upgrade Blacksmith to Level 2 first")
        if smith_level<1:return mp_operation_result(false,"Blacksmith unavailable.")
        var cost_gold:=100
        var cost_stone:=80
        var stock:Dictionary=team_resources(owner_team)
        if int(stock.get("gold",0))<cost_gold or int(stock.get("stone",0))<cost_stone:
                return mp_operation_result(false,"Upgrade requires 100 gold and 80 stone")
        # Lock the first purchase only after every prerequisite has passed.
        set_team_blacksmith_path(owner_team,key_path)
        stock["gold"]=int(stock["gold"])-cost_gold;economy_ledger_spend(owner_team,"gold",cost_gold)
        stock["stone"]=int(stock["stone"])-cost_stone;economy_ledger_spend(owner_team,"stone",cost_stone)
        tiers[key]=current_tier+1
        var group=key.trim_suffix("_attack").trim_suffix("_defense")
        for unit in units:
                if not is_instance_valid(unit) or unit.team!=owner_team or unit.soldier_data==null:continue
                var unit_group:String=str(BLACKSMITH_GROUP_BY_UNIT.get(unit.soldier_data.unit_id,""))
                if unit_group!=group:continue
                apply_blacksmith_bonuses(unit,group)
        update_status()
        return mp_operation_result(true,"Blacksmith upgrade purchased.")

func refresh_blacksmith_window()->void:
        close_building_action_window()
        open_blacksmith_window()

func open_blacksmith_window()->void:
        if is_instance_valid(building_action_panel) or not is_instance_valid(selected_building):return
        var owner_team:=local_player_team
        var tiers:Dictionary=blacksmith_upgrades if owner_team==0 else enemy_blacksmith_upgrades
        var smith_level=find_blacksmith_level(owner_team)
        building_action_panel=PanelContainer.new()
        building_action_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
        building_action_panel.position=Vector2(-190,-215)
        building_action_panel.size=Vector2(380,430)
        building_action_panel.custom_minimum_size=Vector2(380,430)
        building_action_panel.z_index=200
        building_action_panel.add_theme_stylebox_override("panel",make_panel_style())
        hud.add_child(building_action_panel)
        var v:=VBoxContainer.new()
        v.add_theme_constant_override("separation",7)
        building_action_panel.add_child(v)
        var title:=Label.new()
        title.text="BLACKSMITH — LEVEL %d" % smith_level
        title.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
        v.add_child(title)
        var note:=Label.new()
        note.text="Level 1: +50% / Level 2: +100% upgrade strength"
        note.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
        v.add_child(note)
        # PvP prep: identical UI rules for both teams - pick ONE permanent path
        # when none is locked, then only that path's keys are offered.
        var locked_path:=team_blacksmith_path(owner_team)
        if locked_path=="":
                var choice_note:=Label.new()
                choice_note.text="Choose ONE permanent upgrade path:"
                choice_note.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
                v.add_child(choice_note)
                for path in ["attack","defense"]:
                        var choice:=Button.new()
                        choice.text="Attack Upgrade" if path=="attack" else "Defense Upgrade"
                        choice.size_flags_horizontal=Control.SIZE_EXPAND_FILL
                        choice.pressed.connect(func():
                                choose_blacksmith_path(path,selected_building)
                        )
                        v.add_child(choice)
        else:
                var path_label:=Label.new()
                path_label.text="Permanent Path: %s" % locked_path.capitalize()
                path_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
                v.add_child(path_label)
                var keys=["barracks_%s" % locked_path,"archery_%s" % locked_path,"stable_%s" % locked_path]
                for key in keys:
                        var button:=Button.new()
                        var tier=int(tiers.get(key,0))
                        var can_upgrade_tier2=tier==1 and smith_level>=2
                        var upgrade_label="Upgrade Level 1 (100 Gold, 80 Stone)" if tier==0 else "Upgrade Level 2 (100 Gold, 80 Stone)" if can_upgrade_tier2 else "Level 2 requires Blacksmith Level 2" if tier==1 else "Fully Upgraded"
                        button.text=key.replace("_"," ").capitalize()+" — "+upgrade_label
                        button.disabled=tier>=2 or (tier==1 and smith_level<2) or int(team_resources(owner_team).get("gold",0))<100 or int(team_resources(owner_team).get("stone",0))<80
                        button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
                        button.pressed.connect(func():
                                activate_blacksmith_upgrade(key)
                                call_deferred("refresh_blacksmith_window")
                        )
                        v.add_child(button)
        var building_upgrade:=Button.new()
        building_upgrade.text="Upgrade Blacksmith to Level 2 — 120 Wood, 80 Gold, 60 Stone"
        building_upgrade.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        building_upgrade.visible=selected_building.is_complete and not selected_building.is_upgrading and selected_building.building_upgrade_level<2 and find_town_center_level()>=2
        building_upgrade.pressed.connect(func():
                close_building_action_window()
                upgrade_selected_building()
        )
        v.add_child(building_upgrade)
        var demolish:=Button.new()
        demolish.text="Demolish (15%)"
        demolish.pressed.connect(func():close_building_action_window();demolish_selected_building())
        v.add_child(demolish)
        var close_button:=Button.new()
        close_button.text="Close"
        close_button.pressed.connect(close_building_action_window)
        v.add_child(close_button)

func recruit_data_unit(data:Resource, required_building_type:String, blacksmith_group:String, label:String, team:int=-1)->void:
        if data==null:return
        if team<0 and mp_client_command("recruit",{"unit":str(data.unit_id)}):return
        var owner_team:=local_player_team if team<0 else team
        var source_building:Node2D=find_production_building(required_building_type,true,owner_team)
        if source_building==null:
                help_label.text="Build and complete a %s first" % required_building_type
                return
        if team_population(owner_team)+data.population_cost>team_population_cap(owner_team):
                help_label.text="Population limit reached"
                return
        var stock:Dictionary=team_resources(owner_team)
        if int(stock.get("food",0))<data.food_cost or int(stock.get("gold",0))<data.gold_cost:
                help_label.text="%s costs %d food and %d gold" % [label,data.food_cost,data.gold_cost]
                return
        stock["food"]=int(stock["food"])-data.food_cost;economy_ledger_spend(owner_team,"food",int(data.food_cost))
        stock["gold"]=int(stock["gold"])-data.gold_cost;economy_ledger_spend(owner_team,"gold",int(data.gold_cost))
        team_add_population(owner_team,data.population_cost)
        var unit:Node2D=UnitScene.instantiate()
        add_child(unit)
        unit.set_team(owner_team)
        unit.apply_soldier_data(data)
        unit.position=find_spawn_position(source_building.position)
        units.append(unit)
        # A1 stats + A2 audio (phase 13): every human recruit path funnels here.
        if owner_team==0:stat_recruits+=1
        else:stat_enemy_recruits+=1
        if audio!=null:audio.play("recruit")
        apply_rally_point(unit,source_building)
        if blacksmith_group!="":apply_blacksmith_bonuses(unit,blacksmith_group)
        update_status()
        help_label.text="%s recruited!" % label


func recruit_general(general_id:String,hall:Node2D,team:int=-1)->bool:
        if mp_client_command("general",{"general_id":general_id,"hall":mp_entity_id(hall)}):return false
        var owner_team:=local_player_team if team<0 else team
        var result:=recruit_general_for_team(general_id,hall,owner_team)
        mp_show_operation_result(result)
        if bool(result.ok) and is_instance_valid(hall) and selected_building==hall:
                close_building_action_window()
                open_building_action_window()
        return bool(result.ok)

func recruit_general_for_team(general_id:String,hall:Node2D,owner_team:int)->Dictionary:
        var pool=general_manager if owner_team==0 else enemy_general_manager
        if mp_client_world or not mp_valid_building(hall,owner_team,"Generals Hall"):
                return mp_operation_result(false,"Select a completed Generals Hall first")
        var data:Resource=pool.get_general(general_id)
        if data==null or pool.get_general_state(general_id)!=GeneralManagerScript.STATE_AVAILABLE:
                return mp_operation_result(false,"This general is no longer available")
        if team_population(owner_team)+int(data.population_cost)>team_population_cap(owner_team):
                return mp_operation_result(false,"Population limit reached — each general uses 1 population")
        var general:Node2D=UnitScene.instantiate()
        add_child(general)
        general.set_team(owner_team)
        if not general.apply_general_data(data):
                general.queue_free()
                return mp_operation_result(false,"General data is invalid")
        general.position=find_spawn_position(hall.position)
        if not pool.recruit_general(general_id):
                general.queue_free()
                return mp_operation_result(false,"This general has already been recruited")
        units.append(general)
        team_add_population(owner_team,int(data.population_cost))
        update_status()
        return mp_operation_result(true,data.display_name+" recruited! (1 population; free during testing)")

# AI mirror of recruit_general: the enemy recruits from its own pool, paying the same
# 1 population and the same free-of-resources rule used for the player during testing.
func recruit_enemy_general(general_id:String)->Node2D:
        var hall:Node2D=null
        for b in enemy_buildings:
                if is_instance_valid(b) and b.health>0 and b.is_complete and b.building_type=="Generals Hall":
                        hall=b
                        break
        if hall==null:return null
        var data:Resource=enemy_general_manager.get_general(general_id)
        if data==null or enemy_general_manager.get_general_state(general_id)!=GeneralManagerScript.STATE_AVAILABLE:
                return null
        if enemy_population+int(data.population_cost)>enemy_population_cap:
                return null
        if not enemy_general_manager.recruit_general(general_id):
                return null
        var general:Node2D=UnitScene.instantiate()
        add_child(general)
        general.set_team(1)
        if not general.apply_general_data(data):
                general.queue_free()
                enemy_general_manager.mark_general_dead(general_id)
                return null
        general.position=find_spawn_position(hall.position)
        units.append(general)
        enemy_population+=int(data.population_cost)
        update_status()
        return general

# Picks the general whose commanded/mastered units best match the current army.
func best_enemy_general()->String:
        var army_ids:Dictionary={}
        for u in units:
                if is_instance_valid(u) and u.team==1 and u.health>0 and u.soldier_data!=null:
                        army_ids[u.soldier_data.unit_id]=true
        var best_id:=""
        var best_score:=-1
        for general_id in enemy_general_manager.get_available_general_ids():
                var data:Resource=enemy_general_manager.get_general(general_id)
                if data==null:continue
                var score:int=0
                for unit_id in data.command_unit_ids:
                        if army_ids.has(unit_id):score+=2
                for unit_id in data.mastery_unit_ids:
                        if army_ids.has(unit_id):score+=1
                if score>best_score:
                        best_score=score
                        best_id=general_id
        if best_id=="":return ""
        return best_id

func populate_generals_hall(hall:Node2D,container:VBoxContainer)->void:
        # PvP prep: the hall's roster, availability and population read from the
        # HALL'S OWN team (the locally controlled team selects its own hall), never
        # hardcoded team 0 data.
        var hall_team:int=int(hall.team)
        var pool=team_general_manager(hall_team)
        var note:=Label.new()
        note.text="All 8 generals are available during testing. Each uses 1 population; recruitment has no resource cost for now."
        note.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
        note.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
        container.add_child(note)
        var population_note:=Label.new()
        population_note.text="Population: %d/%d" % [team_population(hall_team),team_population_cap(hall_team)]
        population_note.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
        container.add_child(population_note)
        var scroll:=ScrollContainer.new()
        scroll.custom_minimum_size=Vector2(0,250)
        scroll.size_flags_vertical=Control.SIZE_EXPAND_FILL
        container.add_child(scroll)
        var list:=VBoxContainer.new()
        list.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        scroll.add_child(list)
        for general_id in pool.get_registered_general_ids():
                var data:Resource=pool.get_general(general_id)
                if data==null:continue
                var state:=pool.get_general_state(general_id)
                var button:=Button.new()
                if state==GeneralManagerScript.STATE_AVAILABLE:
                        button.text="Recruit — "+data.display_name+" (1 Population)"
                elif state==GeneralManagerScript.STATE_RECRUITED:
                        button.text=data.display_name+" — Recruited"
                else:
                        button.text=data.display_name+" — Fallen"
                button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
                button.custom_minimum_size=Vector2(0,40)
                button.disabled=state!=GeneralManagerScript.STATE_AVAILABLE or not hall.is_complete or hall.health<=0 or team_population(hall_team)>=team_population_cap(hall_team)
                button.pressed.connect(recruit_general.bind(general_id,hall,hall_team))
                list.add_child(button)
                var specialization:=Label.new()
                specialization.text=data.specialization_description
                specialization.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
                list.add_child(specialization)
                # Phase 14: make the real general<->tactic link visible in the hall.
                var linked:=GeneralLeadershipScript.tactics_for_general(general_id)
                if not linked.is_empty():
                        var tactics_note:=Label.new()
                        var names:Array[String]=[]
                        for linked_id in linked:names.append(GeneralLeadershipScript.tactic_display_name(str(linked_id)))
                        tactics_note.text=I18NScript.t("sel_leads")+": "+", ".join(names)
                        tactics_note.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
                        list.add_child(tactics_note)

func recruit_scout()->void:
        recruit_data_unit(SCOUT_DATA,"Town Center","","Scout")

func recruit_spearman()->void:
        recruit_data_unit(SPEARMAN_DATA,"Barracks","barracks","Spearman")

func recruit_large_shield_bearer()->void:
        recruit_data_unit(LARGE_SHIELD_BEARER_DATA,"Barracks","barracks","Large Shield Bearer")

func recruit_crossbowman()->void:
        recruit_data_unit(CROSSBOWMAN_DATA,"Archery Range","archery","Crossbowman")

func recruit_medic(center:Node2D)->void:
        if mp_client_command("recruit",{"unit":"medic"}):return
        if not is_instance_valid(center) or center.team not in [0,1] or center.building_type!="Healing Center" or not center.is_complete or center.health<=0 or center.building_upgrade_level<2:
                help_label.text="Healing Center Level 2 required"
                return
        var owner_team:int=center.team
        if team_population(owner_team)+MEDIC_DATA.population_cost>team_population_cap(owner_team):
                help_label.text="Population limit reached"
                return
        var stock:Dictionary=team_resources(owner_team)
        if int(stock.get("food",0))<MEDIC_DATA.food_cost or int(stock.get("gold",0))<MEDIC_DATA.gold_cost:
                help_label.text="Medic costs %d food and %d gold" % [MEDIC_DATA.food_cost,MEDIC_DATA.gold_cost]
                return
        stock["food"]=int(stock["food"])-MEDIC_DATA.food_cost;economy_ledger_spend(owner_team,"food",int(MEDIC_DATA.food_cost))
        stock["gold"]=int(stock["gold"])-MEDIC_DATA.gold_cost;economy_ledger_spend(owner_team,"gold",int(MEDIC_DATA.gold_cost))
        team_add_population(owner_team,MEDIC_DATA.population_cost)
        var medic:Node2D=UnitScene.instantiate()
        add_child(medic)
        medic.set_team(owner_team)
        medic.apply_soldier_data(MEDIC_DATA)
        medic.position=find_spawn_position(center.position)
        units.append(medic)
        apply_rally_point(medic,center)
        update_status()
        help_label.text="Medic recruited!"

func recruit_soldier() -> void:
        if mp_client_command("recruit",{"unit":"light_infantry"}):return
        var data:Resource=LIGHT_INFANTRY_DATA
        var owner_team:=local_player_team
        var barracks:Node2D=find_production_building("Barracks",true,owner_team)
        if barracks==null:
                help_label.text="Build a Barracks first"
                return
        if team_population(owner_team)>=team_population_cap(owner_team):
                help_label.text="Population limit reached"
                return
        var stock:Dictionary=team_resources(owner_team)
        if int(stock.get("food",0))<data.food_cost or int(stock.get("gold",0))<data.gold_cost:
                help_label.text="Recruitment costs %d food and %d gold" % [data.food_cost,data.gold_cost]
                return
        stock["food"]=int(stock["food"])-data.food_cost;economy_ledger_spend(owner_team,"food",int(data.food_cost))
        stock["gold"]=int(stock["gold"])-data.gold_cost;economy_ledger_spend(owner_team,"gold",int(data.gold_cost))
        team_add_population(owner_team,1)
        var soldier:Node2D=UnitScene.instantiate()
        add_child(soldier)
        soldier.set_team(owner_team)
        soldier.apply_soldier_data(data)
        soldier.position=find_spawn_position(barracks.position)
        units.append(soldier)
        apply_rally_point(soldier,barracks)
        apply_blacksmith_bonuses(soldier,"barracks")
        update_status()
        help_label.text="Soldier recruited!"

func recruit_archer() -> void:
        if mp_client_command("recruit",{"unit":"archer"}):return
        var data:Resource=ARCHER_DATA
        var owner_team:=local_player_team
        var archery_range:Node2D=find_production_building("Archery Range",true,owner_team)
        if archery_range==null:
                help_label.text="Build and complete an Archery Range first"
                return
        if team_population(owner_team)+data.population_cost>team_population_cap(owner_team):
                help_label.text="Population limit reached"
                return
        var stock:Dictionary=team_resources(owner_team)
        if int(stock.get("food",0))<data.food_cost or int(stock.get("gold",0))<data.gold_cost:
                help_label.text="Archer costs %d food and %d gold" % [data.food_cost,data.gold_cost]
                return
        stock["food"]=int(stock["food"])-data.food_cost;economy_ledger_spend(owner_team,"food",int(data.food_cost))
        stock["gold"]=int(stock["gold"])-data.gold_cost;economy_ledger_spend(owner_team,"gold",int(data.gold_cost))
        team_add_population(owner_team,data.population_cost)
        var archer:Node2D=UnitScene.instantiate()
        add_child(archer)
        archer.set_team(owner_team)
        archer.apply_soldier_data(data)
        archer.position=find_spawn_position(archery_range.position)
        units.append(archer)
        apply_rally_point(archer,archery_range)
        apply_blacksmith_bonuses(archer,"archery")
        update_status()
        help_label.text="Archer recruited!"

func recruit_cavalry() -> void:
        if mp_client_command("recruit",{"unit":"cavalry"}):return
        var data:Resource=CAVALRY_DATA
        var owner_team:=local_player_team
        var stable:Node2D=find_production_building("Stable",true,owner_team)
        if stable==null:
                help_label.text="Build and complete a Stable first"
                return
        if team_population(owner_team)+data.population_cost>team_population_cap(owner_team):
                help_label.text="Population limit reached"
                return
        var stock:Dictionary=team_resources(owner_team)
        if int(stock.get("food",0))<data.food_cost or int(stock.get("gold",0))<data.gold_cost:
                help_label.text="Cavalry costs %d food and %d gold" % [data.food_cost,data.gold_cost]
                return
        stock["food"]=int(stock["food"])-data.food_cost;economy_ledger_spend(owner_team,"food",int(data.food_cost))
        stock["gold"]=int(stock["gold"])-data.gold_cost;economy_ledger_spend(owner_team,"gold",int(data.gold_cost))
        team_add_population(owner_team,data.population_cost)
        var cavalry:Node2D=UnitScene.instantiate()
        add_child(cavalry)
        cavalry.set_team(owner_team)
        cavalry.apply_soldier_data(data)
        cavalry.position=find_spawn_position(stable.position)
        units.append(cavalry)
        apply_rally_point(cavalry,stable)
        apply_blacksmith_bonuses(cavalry,"stable")
        update_status()
        help_label.text="Cavalry recruited!"

func recruit_light_cavalry()->void:
        recruit_data_unit(LIGHT_CAVALRY_DATA,"Stable","stable","Light Cavalry")

func recruit_heavy_cavalry()->void:
        recruit_data_unit(HEAVY_CAVALRY_DATA,"Stable","stable","Heavy Cavalry")

func recruit_heavy_infantry() -> void:
        if mp_client_command("recruit",{"unit":"heavy_infantry"}):return
        var data:Resource=HEAVY_INFANTRY_DATA
        var owner_team:=local_player_team
        var barracks:Node2D=find_production_building("Barracks",true,owner_team)
        if barracks==null:
                help_label.text="Build and complete a Barracks first"
                return
        if team_population(owner_team)+data.population_cost>team_population_cap(owner_team):
                help_label.text="Population limit reached"
                return
        var stock:Dictionary=team_resources(owner_team)
        if int(stock.get("food",0))<data.food_cost or int(stock.get("gold",0))<data.gold_cost:
                help_label.text="Heavy Infantry costs %d food and %d gold" % [data.food_cost,data.gold_cost]
                return
        stock["food"]=int(stock["food"])-data.food_cost;economy_ledger_spend(owner_team,"food",int(data.food_cost))
        stock["gold"]=int(stock["gold"])-data.gold_cost;economy_ledger_spend(owner_team,"gold",int(data.gold_cost))
        team_add_population(owner_team,data.population_cost)
        var heavy_infantry:Node2D=UnitScene.instantiate()
        add_child(heavy_infantry)
        heavy_infantry.set_team(owner_team)
        heavy_infantry.apply_soldier_data(data)
        heavy_infantry.position=find_spawn_position(barracks.position)
        units.append(heavy_infantry)
        apply_rally_point(heavy_infantry,barracks)
        apply_blacksmith_bonuses(heavy_infantry,"barracks")
        update_status()
        help_label.text="Heavy Infantry recruited!"

func recruit_catapult() -> void:
        # FIX 5: siege recruitment is routed through the Host like every other
        # recruit op (mp_run_recruit_op already maps these unit ids); without
        # this gate a client built a LOCAL-ONLY siege unit and spent its own
        # replica stock while the host never saw the request.
        if mp_client_command("recruit",{"unit":"catapult"}):return
        recruit_siege_unit(CATAPULT_DATA,200,100,150,"Catapult")

func recruit_battering_ram() -> void:
        if mp_client_command("recruit",{"unit":"battering_ram"}):return
        recruit_siege_unit(BATTERING_RAM_DATA,180,100,100,"Battering Ram")

func recruit_siege_tower() -> void:
        if mp_client_command("recruit",{"unit":"siege_tower"}):return
        recruit_siege_unit(SIEGE_TOWER_DATA,250,150,200,"Siege Tower")

func recruit_siege_unit(data:Resource,wood_cost:int,gold_cost:int,stone_cost:int,unit_name:String,team:int=-1)->void:
        var owner_team:=local_player_team if team<0 else team
        var workshop:Node2D=find_production_building("Siege Workshop",true,owner_team)
        if workshop==null:
                help_label.text="Build and complete a Siege Workshop first"
                return
        if team_population(owner_team)+data.population_cost>team_population_cap(owner_team):
                help_label.text="Population limit reached"
                return
        var stock:Dictionary=team_resources(owner_team)
        if int(stock.get("wood",0))<wood_cost or int(stock.get("gold",0))<gold_cost or int(stock.get("stone",0))<stone_cost:
                help_label.text="%s costs %d Wood, %d Gold and %d Stone" % [unit_name,wood_cost,gold_cost,stone_cost]
                return
        stock["wood"]=int(stock["wood"])-wood_cost;economy_ledger_spend(owner_team,"wood",wood_cost)
        stock["gold"]=int(stock["gold"])-gold_cost;economy_ledger_spend(owner_team,"gold",gold_cost)
        stock["stone"]=int(stock["stone"])-stone_cost;economy_ledger_spend(owner_team,"stone",stone_cost)
        team_add_population(owner_team,data.population_cost)
        var siege_unit:Node2D=UnitScene.instantiate()
        add_child(siege_unit)
        siege_unit.set_team(owner_team)
        siege_unit.apply_soldier_data(data)
        siege_unit.position=find_spawn_position(workshop.position)
        units.append(siege_unit)
        apply_rally_point(siege_unit,workshop)
        update_status()
        help_label.text=unit_name+" recruited!"

func find_spawn_position(origin:Vector2)->Vector2:
        var offsets=[Vector2(48,0),Vector2(-48,0),Vector2(0,48),Vector2(0,-48),Vector2(48,48),Vector2(-48,-48),Vector2(48,-48),Vector2(-48,48)]
        for off in offsets:
                var p=origin+off
                if is_position_inside_map(p) and not is_unit_position_blocked(p,null):
                        return p
        var fallback=snap_to_map_cell(origin+Vector2(60,60))
        if is_position_inside_map(fallback) and not is_unit_position_blocked(fallback,null):
                return fallback
        return snap_to_map_cell(origin)

func enemy_count() -> int:
        var count:=0
        for u in units:
                if is_instance_valid(u) and u.team==1: count+=1
        return count

func begin_placement(building_name:String) -> void:
        var owner_team:=local_player_team
        if building_name=="Wall":
                if placing_building or wall_preview_mode:
                        help_label.text="Cancel the current placement before choosing another building";return
                if not wall_build_batch.is_empty():
                        help_label.text="Finish or cancel the current wall construction before starting another wall";return
                pending_building_team=owner_team
                wall_preview_mode=true
                wall_preview_has_start=false
                wall_preview_nodes.clear()
                create_wall_preview_cancel_button()
                help_label.text="Wall preview: tap start, then endpoint"
                return
        if placing_building:
                help_label.text="Cancel the current placement before choosing another building";return
        if building_name=="Motivation Center":
                for existing in team_buildings(owner_team):
                        if is_instance_valid(existing) and existing.health>0 and existing.building_type=="Motivation Center":
                                help_label.text="Only one Motivation Center can be built";return
        if not building_cost.has(building_name):help_label.text="Unknown building type";return
        var stock:Dictionary=team_resources(owner_team)
        for key in building_cost[building_name]:
                if int(stock.get(key,0))<int(building_cost[building_name][key]):
                        help_label.text="Not enough resources to build %s" % building_name;return
        pending_building_team=owner_team
        placing_building=true;pending_building=building_name;preview_initialized=false
        if not is_instance_valid(building_ghost):
                building_ghost=Node2D.new();building_ghost.name="BuildingPlacementGhost";building_ghost.z_index=20
                var shape:=Polygon2D.new()
                shape.name="Polygon2D"
                shape.name="GhostShape";shape.polygon=PackedVector2Array([Vector2(0,-17),Vector2(33,0),Vector2(0,17),Vector2(-33,0)])
                shape.color=Color(0.2,1.0,0.25,0.78);building_ghost.add_child(shape)
                var outline:=Line2D.new()
                outline.name="GhostOutline";outline.points=PackedVector2Array([Vector2(0,-17),Vector2(33,0),Vector2(0,17),Vector2(-33,0),Vector2(0,-17)])
                outline.width=3.0;outline.default_color=Color(0.15,1.0,0.2,1.0);building_ghost.add_child(outline)
                var label:=Label.new();label.name="GhostLabel";label.position=Vector2(-32,-42);label.scale=Vector2(0.8,0.8);building_ghost.add_child(label);add_child(building_ghost)
        placement_cursor_world=screen_to_world(get_viewport_rect().size/2);update_building_ghost()
        create_placement_buttons();help_label.text="Tap ground to preview, drag preview, then confirm"

func get_placement_position(pos:Vector2)->Vector2:
        return grid_to_screen(world_to_grid(pos))

func is_placement_spot_valid(building_type:String,pos:Vector2,allow_unit_overlap:bool=false)->bool:
        # Validate the full visual footprint, not just the placement center.
        var footprint:=PackedVector2Array([
                Vector2(0,-26),Vector2(24,-10),Vector2(24,12),
                Vector2(0,28),Vector2(-24,12),Vector2(-24,-10)
        ])
        for offset in footprint:
                var edge_cell=world_to_grid(pos+offset)
                if edge_cell.x<0 or edge_cell.y<0 or edge_cell.x>=GRID.x or edge_cell.y>=GRID.y:
                        return false
        var cell=world_to_grid(pos)
        if cell.x<0 or cell.y<0 or cell.x>=GRID.x or cell.y>=GRID.y:return false
        # Keep existing building spacing rules.
        var placing_terrain_work:=building_type=="Trench" or building_type=="Bridge"
        for existing in buildings+enemy_buildings:
                if not is_instance_valid(existing) or existing.health<=0:continue
                if placing_terrain_work:
                        # Terrain works only conflict with solid buildings and with their own kind.
                        var min_gap:=54.0 if not existing.is_passable() and not existing.is_terrain_work() else 28.0 if existing.building_type==building_type or (existing.is_trap() and building_type in ["Spike Trap","Pit Trap"]) else 0.0
                        if pos.distance_to(existing.position)<min_gap:return false
                elif pos.distance_to(existing.position)<54.0 and not existing.is_terrain_work():return false
                elif existing.is_terrain_work() and pos.distance_to(existing.position)<30.0:return false
        if building_type=="Bridge":
                var spans_trench:=false
                for existing in buildings:
                        if is_instance_valid(existing) and existing.health>0 and existing.building_type=="Trench" and pos.distance_to(existing.position)<=30.0:
                                spans_trench=true
                                break
                if not spans_trench:return false
        # Avoid woodland and all live resource deposits.
        for tree_pos in tree_positions:
                if pos.distance_to(tree_pos)<48.0:return false
        for node in resource_nodes:
                if is_instance_valid(node) and node.amount>0 and pos.distance_to(node.position)<42.0:return false
        # Prevent building footprints from overlapping units of either team.
        # M3: the enemy AI's fixed defensive cells (towers/walls/traps) skip
        # this check - a friendly unit idling 40px away for a few seconds must
        # not permanently veto a designed defense slot; trees, resource nodes
        # and buildings stay enforced for those cells either way.
        if not allow_unit_overlap:
                for unit in units:
                        if is_instance_valid(unit) and unit.health>0 and pos.distance_to(unit.position)<42.0:return false
        return true

func is_building_placement_valid(pos:Vector2)->bool:
        if not is_placement_spot_valid(pending_building,pos):return false
        # Placement also requires the initiating team's full cost.
        if not building_cost.has(pending_building):return false
        var stock:Dictionary=team_resources(pending_building_team)
        for key in building_cost[pending_building]:
                if int(stock.get(key,0))<int(building_cost[pending_building][key]):return false
        return true

func create_placement_buttons()->void:
        if is_instance_valid(preview_confirm_button):preview_confirm_button.queue_free()
        if is_instance_valid(preview_cancel_button):preview_cancel_button.queue_free()
        preview_cancel_button=Button.new();preview_cancel_button.text="×";preview_cancel_button.custom_minimum_size=Vector2(48,48);preview_cancel_button.size=Vector2(48,48);preview_cancel_button.z_index=120;preview_cancel_button.add_theme_font_size_override("font_size",28);preview_cancel_button.pressed.connect(cancel_build_placement);hud.add_child(preview_cancel_button)
        preview_confirm_button=Button.new();preview_confirm_button.text="✓";preview_confirm_button.custom_minimum_size=Vector2(48,48);preview_confirm_button.size=Vector2(48,48);preview_confirm_button.z_index=120;preview_confirm_button.add_theme_font_size_override("font_size",24);preview_confirm_button.pressed.connect(confirm_build_placement);hud.add_child(preview_confirm_button)
        position_placement_buttons()

func position_placement_buttons()->void:
        if not placing_building or not is_instance_valid(building_ghost):return
        var screen_pos=camera_offset+building_ghost.position*zoom_level
        if is_instance_valid(preview_cancel_button):preview_cancel_button.position=screen_pos+Vector2(-58,-72)
        if is_instance_valid(preview_confirm_button):preview_confirm_button.position=screen_pos+Vector2(10,-72)

func confirm_build_placement()->void:
        if not placing_building or not preview_initialized:return
        if not placement_cursor_valid:help_label.text="Invalid placement: move the red preview";return
        place_building(placement_cursor_world)

func cancel_build_placement()->void:
        if wall_preview_mode:
                cancel_wall_preview()
                return
        if not placing_building:return
        placing_building=false;pending_building="";preview_initialized=false;placement_cursor_valid=false
        if is_instance_valid(building_ghost):building_ghost.queue_free()
        building_ghost=null
        if is_instance_valid(preview_confirm_button):preview_confirm_button.queue_free()
        if is_instance_valid(preview_cancel_button):preview_cancel_button.queue_free()
        preview_confirm_button=null;preview_cancel_button=null;help_label.text="Building placement cancelled"

func create_wall_preview_cancel_button()->void:
        if is_instance_valid(preview_cancel_button):preview_cancel_button.queue_free()
        preview_cancel_button=Button.new()
        preview_cancel_button.text="×"
        preview_cancel_button.custom_minimum_size=Vector2(48,48)
        preview_cancel_button.size=Vector2(48,48)
        preview_cancel_button.z_index=120
        preview_cancel_button.add_theme_font_size_override("font_size",28)
        preview_cancel_button.pressed.connect(cancel_wall_preview)
        hud.add_child(preview_cancel_button)
        preview_cancel_button.position=Vector2(20,100)
        create_wall_preview_confirm_button()

func get_wall_preview_angle()->float:
        return (wall_preview_end_pos-wall_preview_start_pos).angle()

func distance_to_segment(point:Vector2,a:Vector2,b:Vector2)->float:
        var ab:=b-a
        var length_squared:=ab.length_squared()
        if length_squared<0.001:return point.distance_to(a)
        var t:=clampf((point-a).dot(ab)/length_squared,0.0,1.0)
        return point.distance_to(a+ab*t)

func find_wall_anchor(pos:Vector2)->Dictionary:
        # Nearest existing wall end (preferred) or point along a wall within snapping range.
        var radius:=WALL_SNAP_RADIUS/maxf(zoom_level,0.5)
        var best:Dictionary={}
        var best_distance:=INF
        var preview_team:=pending_building_team if pending_building_team!=0 else local_player_team
        for wall in team_buildings(preview_team):
                if not is_instance_valid(wall) or wall.team!=preview_team or wall.building_type!="Wall" or wall.health<=0:continue
                var axis:=Vector2.RIGHT.rotated(wall.rotation)
                var wall_start:Vector2=wall.position-axis*WALL_HALF_LENGTH
                var wall_end:Vector2=wall.position+axis*WALL_HALF_LENGTH
                for end_point in [wall_start,wall_end]:
                        var end_distance:float=pos.distance_to(end_point)
                        if end_distance<=radius and end_distance<best_distance:
                                best_distance=end_distance
                                best={"pos":end_point,"wall":wall,"is_end":true}
        if not best.is_empty():return best
        for wall in team_buildings(preview_team):
                if not is_instance_valid(wall) or wall.team!=preview_team or wall.building_type!="Wall" or wall.health<=0:continue
                var wall_axis:=Vector2.RIGHT.rotated(wall.rotation)
                var a:Vector2=wall.position-wall_axis*WALL_HALF_LENGTH
                var b:Vector2=wall.position+wall_axis*WALL_HALF_LENGTH
                var ratio:=clampf((pos-a).dot(wall_axis)/(2.0*WALL_HALF_LENGTH),0.0,1.0)
                var projected:=a+wall_axis*(ratio*2.0*WALL_HALF_LENGTH)
                var line_distance:=pos.distance_to(projected)
                if line_distance<=radius and line_distance<best_distance:
                        best_distance=line_distance
                        best={"pos":projected,"wall":wall,"is_end":false}
        return best

func add_wall_marker(marker_pos:Vector2,snapped_to_wall:bool)->void:
        var marker:=Polygon2D.new()
        var points:=PackedVector2Array()
        for k in range(12):
                var marker_angle:=TAU*float(k)/12.0
                points.append(Vector2(cos(marker_angle),sin(marker_angle))*7.0)
        marker.polygon=points
        marker.position=marker_pos
        marker.z_index=25
        marker.color=Color(1.0,0.85,0.2,0.95) if snapped_to_wall else Color(1,1,1,0.85)
        add_child(marker)
        wall_preview_nodes.append(marker)

func calculate_wall_preview_positions()->Array[Vector2]:
        var positions:Array[Vector2]=[]
        var start_pos:=wall_preview_start_pos
        var end_pos:=wall_preview_end_pos
        var line_vector:=end_pos-start_pos
        var line_length:=line_vector.length()
        if line_length<0.01:
                positions.append(start_pos)
                return positions
        var direction:=line_vector/line_length
        var angle:=line_vector.angle()
        # When an end is joined to an existing wall, the segment's tip (not its centre) sits on the joint.
        if wall_preview_start_snapped:
                start_pos+=direction*WALL_HALF_LENGTH
        if wall_preview_end_snapped:
                end_pos-=direction*WALL_HALF_LENGTH
        line_vector=end_pos-start_pos
        if line_vector.dot(direction)<0.0:
                positions.append((wall_preview_start_pos+wall_preview_end_pos)*0.5)
                return positions
        line_length=line_vector.length()
        if line_length<0.01:
                positions.append(start_pos)
                return positions
        var wall_shape:=PackedVector2Array([Vector2(0,-17),Vector2(33,0),Vector2(0,17),Vector2(-33,0)])
        var support_radius:=0.0
        for vertex in wall_shape:
                support_radius=maxf(support_radius,vertex.rotated(angle).dot(direction))
        var center_spacing:=maxf(1.0,2.0*support_radius)
        var segment_count:=maxi(1,ceili(line_length/center_spacing))
        for i in range(segment_count+1):
                positions.append(start_pos+line_vector*(float(i)/float(segment_count)))
        return positions

func wall_connection_is_valid(wall_center:Vector2,wall_angle:float,existing_wall:Node2D)->bool:
        if not is_instance_valid(existing_wall) or existing_wall.health<=0 or existing_wall.building_type!="Wall" or existing_wall.team!=pending_building_team:
                return false
        var candidate_axis:=Vector2.RIGHT.rotated(wall_angle).normalized()
        var existing_axis:=Vector2.RIGHT.rotated(existing_wall.rotation).normalized()
        var candidate_start:=wall_center-candidate_axis*33.0
        var candidate_end:=wall_center+candidate_axis*33.0
        var existing_start:=existing_wall.position-existing_axis*33.0
        var existing_end:=existing_wall.position+existing_axis*33.0
        var parallel_alignment:=absf(candidate_axis.dot(existing_axis))
        var tolerance:=WALL_CONNECTION_TOLERANCE
        # Nearly parallel walls may only continue end-to-end; side-by-side overlap stays invalid.
        if parallel_alignment>=cos(deg_to_rad(15.0)):
                return candidate_start.distance_to(existing_start)<=tolerance or candidate_start.distance_to(existing_end)<=tolerance or candidate_end.distance_to(existing_start)<=tolerance or candidate_end.distance_to(existing_end)<=tolerance
        # Any other angle (corner, diagonal, T): an end of one wall must touch the other wall's body or end.
        for endpoint in [candidate_start,candidate_end]:
                if distance_to_segment(endpoint,existing_start,existing_end)<=tolerance:
                        return true
        for endpoint in [existing_start,existing_end]:
                if distance_to_segment(endpoint,candidate_start,candidate_end)<=tolerance:
                        return true
        return false

func wall_segment_overlaps_building(wall_center:Vector2, wall_angle:float, building:Node2D)->bool:
        if not is_instance_valid(building) or building.health<=0:
                return false
        var wall_polygon:=PackedVector2Array()
        var wall_local:=PackedVector2Array([Vector2(0,-17),Vector2(33,0),Vector2(0,17),Vector2(-33,0)])
        for vertex in wall_local:
                wall_polygon.append(wall_center+vertex.rotated(wall_angle))
        var building_shape:=building.get_node_or_null("Polygon2D") as Polygon2D
        if building_shape==null or building_shape.polygon.size()<3:
                var fallback_radius:=58.0 if building.building_type=="Town Center" else 38.0
                return wall_center.distance_to(building.position)<fallback_radius+33.0
        var building_polygon:=PackedVector2Array()
        for vertex in building_shape.polygon:
                building_polygon.append(to_local(building_shape.to_global(vertex)))
        return wall_polygons_overlap(wall_polygon,building_polygon)

func wall_polygons_overlap(a:PackedVector2Array,b:PackedVector2Array)->bool:
        if a.size()<3 or b.size()<3:
                return false
        for polygon in [a,b]:
                for i in range(polygon.size()):
                        var edge:Vector2=polygon[(i+1)%polygon.size()]-polygon[i]
                        if edge.length_squared()<0.0001:
                                continue
                        var axis:=Vector2(-edge.y,edge.x).normalized()
                        var min_a:=INF
                        var max_a:=-INF
                        var min_b:=INF
                        var max_b:=-INF
                        for point in a:
                                var projection:=point.dot(axis)
                                min_a=minf(min_a,projection)
                                max_a=maxf(max_a,projection)
                        for point in b:
                                var projection:=point.dot(axis)
                                min_b=minf(min_b,projection)
                                max_b=maxf(max_b,projection)
                        if max_a<=min_b or max_b<=min_a:
                                return false
        return true

func wall_segment_overlaps_resource(wall_center:Vector2,wall_angle:float,node:Node2D)->bool:
        if not is_instance_valid(node) or node.amount<=0:
                return false
        var resource_shape:=node.get_node_or_null("Polygon2D") as Polygon2D
        if resource_shape==null or resource_shape.polygon.size()<3:
                return wall_center.distance_to(node.position)<25.0+33.0
        var wall_polygon:=PackedVector2Array()
        for vertex in PackedVector2Array([Vector2(0,-17),Vector2(33,0),Vector2(0,17),Vector2(-33,0)]):
                wall_polygon.append(wall_center+vertex.rotated(wall_angle))
        var resource_polygon:=PackedVector2Array()
        for vertex in resource_shape.polygon:
                resource_polygon.append(to_local(resource_shape.to_global(vertex)))
        return wall_polygons_overlap(wall_polygon,resource_polygon)

func wall_segment_overlaps_tree(wall_center:Vector2,wall_angle:float,tree_position:Vector2)->bool:
        var wall_polygon:=PackedVector2Array()
        for vertex in PackedVector2Array([Vector2(0,-17),Vector2(33,0),Vector2(0,17),Vector2(-33,0)]):
                wall_polygon.append(wall_center+vertex.rotated(wall_angle))
        var tree_polygon:=PackedVector2Array()
        var tree_local:=PackedVector2Array([Vector2(0,-22),Vector2(12,-6),Vector2(8,7),Vector2(0,12),Vector2(-8,7),Vector2(-12,-6)])
        var actual_tree_center:=tree_position+Vector2(0,-10)
        for vertex in tree_local:
                tree_polygon.append(actual_tree_center+vertex)
        return wall_polygons_overlap(wall_polygon,tree_polygon)

func wall_segment_overlaps_unit(wall_center:Vector2,wall_angle:float,unit:Node2D)->bool:
        if not is_instance_valid(unit) or unit.health<=0 or unit.sheltered:
                return false
        var unit_body:=unit.get_node_or_null("Body") as Polygon2D
        var wall_polygon:=PackedVector2Array()
        var wall_local:=PackedVector2Array([Vector2(0,-17),Vector2(33,0),Vector2(0,17),Vector2(-33,0)])
        for vertex in wall_local:
                wall_polygon.append(wall_center+vertex.rotated(wall_angle))
        if unit_body==null or unit_body.polygon.size()<3:
                return wall_center.distance_to(unit.position)<16.0+33.0
        var unit_polygon:=PackedVector2Array()
        for vertex in unit_body.polygon:
                unit_polygon.append(to_local(unit_body.to_global(vertex)))
        return wall_polygons_overlap(wall_polygon,unit_polygon)

func update_wall_preview()->void:
        clear_wall_preview_nodes()
        if not wall_preview_mode or not wall_preview_has_start:return
        add_wall_marker(wall_preview_start_pos,wall_preview_start_snapped)
        if wall_preview_end_pos.distance_to(wall_preview_start_pos)>1.0:
                add_wall_marker(wall_preview_end_pos,wall_preview_end_snapped)
        var positions:=calculate_wall_preview_positions()
        var angle:=get_wall_preview_angle()
        var wall_polygon:=PackedVector2Array([Vector2(0,-17),Vector2(33,0),Vector2(0,17),Vector2(-33,0)])
        var outline_points:=PackedVector2Array([Vector2(0,-17),Vector2(33,0),Vector2(0,17),Vector2(-33,0),Vector2(0,-17)])
        var has_building_overlap:=false
        var has_existing_wall_overlap:=false
        var has_resource_overlap:=false
        var has_tree_overlap:=false
        var has_unit_overlap:=false
        for pos in positions:
                var cell:=world_to_grid(pos)
                if cell.x<0 or cell.y<0 or cell.x>=GRID.x or cell.y>=GRID.y:
                        help_label.text="Wall preview exceeds map bounds"
                        clear_wall_preview_nodes()
                        return
                var segment_valid:=true
                for building in buildings+enemy_buildings:
                        if wall_segment_overlaps_building(pos,angle,building):
                                if building.building_type=="Wall" and wall_connection_is_valid(pos,angle,building):
                                        continue
                                segment_valid=false
                                if building.building_type=="Wall":
                                        has_existing_wall_overlap=true
                                else:
                                        has_building_overlap=true
                                break
                if segment_valid:
                        for resource_node in resource_nodes:
                                if wall_segment_overlaps_resource(pos,angle,resource_node):
                                        segment_valid=false
                                        has_resource_overlap=true
                                        break
                if segment_valid:
                        for tree_position in tree_positions:
                                if wall_segment_overlaps_tree(pos,angle,tree_position):
                                        segment_valid=false
                                        has_tree_overlap=true
                                        break
                if segment_valid:
                        for unit in units:
                                if wall_segment_overlaps_unit(pos,angle,unit):
                                        segment_valid=false
                                        has_unit_overlap=true
                                        break
                var ghost:=Node2D.new()
                ghost.position=pos
                ghost.rotation=angle
                ghost.z_index=20
                var shape:=Polygon2D.new()
                shape.name="Polygon2D"
                shape.polygon=wall_polygon
                shape.color=Color(0.2,0.85,1.0,0.55) if segment_valid else Color(1.0,0.08,0.08,0.62)
                ghost.add_child(shape)
                var outline:=Line2D.new()
                outline.points=outline_points
                outline.width=2.0
                outline.default_color=Color(0.1,0.9,1.0,0.9) if segment_valid else Color(1.0,0.05,0.05,1.0)
                ghost.add_child(outline)
                add_child(ghost)
                wall_preview_nodes.append(ghost)
        if has_building_overlap:
                help_label.text="Invalid wall segments: overlapping a building"
        elif has_existing_wall_overlap:
                help_label.text="Invalid wall segments: overlapping an existing wall"
        elif has_resource_overlap:
                help_label.text="Invalid wall segments: overlapping a resource"
        elif has_tree_overlap:
                help_label.text="Invalid wall segments: overlapping a tree"
        elif has_unit_overlap:
                help_label.text="Invalid wall segments: overlapping a unit"
        else:
                help_label.text="Wall preview clear of all obstacles"

func clear_wall_preview_nodes()->void:
        for ghost in wall_preview_nodes:
                if is_instance_valid(ghost):ghost.queue_free()
        wall_preview_nodes.clear()

func cancel_wall_preview()->void:
        clear_wall_preview_nodes()
        wall_preview_mode=false
        wall_preview_has_start=false
        if is_instance_valid(preview_cancel_button):preview_cancel_button.queue_free()
        preview_cancel_button=null
        if is_instance_valid(wall_preview_confirm_button):wall_preview_confirm_button.queue_free()
        wall_preview_confirm_button=null
        help_label.text="Wall preview cancelled"

func wall_preview_positions_valid(positions:Array[Vector2],angle:float)->bool:
        if positions.is_empty():return false
        for pos in positions:
                var cell:=world_to_grid(pos)
                if cell.x<0 or cell.y<0 or cell.x>=GRID.x or cell.y>=GRID.y:return false
                for building in buildings+enemy_buildings:
                        if wall_segment_overlaps_building(pos,angle,building):
                                if building.building_type=="Wall" and wall_connection_is_valid(pos,angle,building):
                                        continue
                                return false
                for resource_node in resource_nodes:
                        if wall_segment_overlaps_resource(pos,angle,resource_node):return false
                for tree_position in tree_positions:
                        if wall_segment_overlaps_tree(pos,angle,tree_position):return false
                for unit in units:
                        if wall_segment_overlaps_unit(pos,angle,unit):return false
        return true

func create_wall_preview_confirm_button()->void:
        if is_instance_valid(wall_preview_confirm_button):wall_preview_confirm_button.queue_free()
        wall_preview_confirm_button=Button.new()
        wall_preview_confirm_button.text="Build Wall"
        wall_preview_confirm_button.custom_minimum_size=Vector2(120,48)
        wall_preview_confirm_button.z_index=120
        wall_preview_confirm_button.pressed.connect(confirm_wall_preview)
        hud.add_child(wall_preview_confirm_button)
        wall_preview_confirm_button.position=Vector2(76,100)

func confirm_wall_preview()->void:
        if not wall_preview_mode or not wall_preview_has_start:return
        if mp_client_command("wall",{"start":wall_preview_start_pos,"end":wall_preview_end_pos}):
                cancel_wall_preview()
                return
        var positions:=calculate_wall_preview_positions()
        var angle:=get_wall_preview_angle()
        var cost_per_segment:Dictionary=building_cost.get("Wall",{})
        var total_cost:Dictionary={}
        for key in cost_per_segment:
                total_cost[key]=int(cost_per_segment[key])*positions.size()
        if not wall_preview_positions_valid(positions,angle):
                help_label.text="Wall placement invalid: preview must be clear; redraw it"
                update_wall_preview()
                return
        var wall_team:=pending_building_team
        var wall_stock:Dictionary=team_resources(wall_team)
        for key in total_cost:
                if int(wall_stock.get(key,0))<int(total_cost[key]):
                        help_label.text="Not enough %s for the entire wall" % key
                        return
        # Deduct only after all positions and the full cost pass validation.
        for key in total_cost:
                wall_stock[key]=int(wall_stock[key])-int(total_cost[key]);economy_ledger_spend(wall_team,key,int(total_cost[key]))
        wall_build_batch.clear()
        wall_batch_workers.clear()
        wall_batch_index=0
        wall_batch_stall_tracking.clear()
        wall_batch_released_until.clear()
        wall_batch_wait_notified=false
        for pos in positions:
                var site:=create_wall_construction_site(pos,angle)
                if site==null:
                        # Defensive rollback if creation unexpectedly fails.
                        for key in total_cost:wall_stock[key]=int(wall_stock[key])+int(total_cost[key]);economy_ledger_gain(wall_team,key,int(total_cost[key]))
                        for created in wall_build_batch:
                                if is_instance_valid(created):
                                        construction_sites.erase(created);team_buildings(created.team).erase(created);created.queue_free()
                        wall_build_batch.clear()
                        help_label.text="Wall creation failed; resources refunded"
                        return
                wall_build_batch.append(site)
        wall_preview_mode=false
        wall_preview_has_start=false
        clear_wall_preview_nodes()
        if is_instance_valid(preview_cancel_button):preview_cancel_button.queue_free()
        if is_instance_valid(wall_preview_confirm_button):wall_preview_confirm_button.queue_free()
        preview_cancel_button=null
        wall_preview_confirm_button=null
        assign_wall_batch_worker()
        update_status()
        help_label.text="Wall construction started: %d segments. Select other workers and assign them manually to help." % wall_build_batch.size()

func get_completed_player_wall_segments(team:int=-1)->Array[Dictionary]:
        var owner_team:=local_player_team if team<0 else team
        var segments:Array[Dictionary]=[]
        for wall in team_buildings(owner_team):
                if not is_instance_valid(wall) or wall.team!=owner_team or wall.building_type!="Wall" or not wall.is_complete or wall.health<=0:
                        continue
                var direction:=Vector2(33.0,0.0).rotated(wall.rotation)
                segments.append({"a":wall.position-direction,"b":wall.position+direction})
        return segments

func clear_wall_junction_overlays()->void:
        for overlay in wall_junction_overlays:
                if is_instance_valid(overlay):
                        overlay.queue_free()
        wall_junction_overlays.clear()

func update_wall_connection_visuals()->void:
        clear_wall_junction_overlays()
        var segments:=get_completed_player_wall_segments()
        var endpoints:Array[Vector2]=[]
        for segment in segments:
                endpoints.append(segment.a)
                endpoints.append(segment.b)
        var used:Array[bool]=[]
        used.resize(endpoints.size())
        var junction_positions:Array[Vector2]=[]
        for i in range(endpoints.size()):
                if used[i]:
                        continue
                var cluster:Array[Vector2]=[]
                var pending:Array[int]=[i]
                used[i]=true
                while not pending.is_empty():
                        var current:int=pending.pop_back()
                        cluster.append(endpoints[current])
                        for j in range(endpoints.size()):
                                if not used[j] and endpoints[current].distance_to(endpoints[j])<=WALL_JUNCTION_DISTANCE:
                                        used[j]=true
                                        pending.append(j)
                if cluster.size()<2:
                        continue
                var center:=Vector2.ZERO
                for point in cluster:
                        center+=point
                center/=float(cluster.size())
                junction_positions.append(center)
        # Detect T-junctions: endpoints that touch the interior of another wall segment.
        for endpoint in endpoints:
                for segment in segments:
                        var a:Vector2=segment.a
                        var b:Vector2=segment.b
                        var ab:=b-a
                        var length_squared:=ab.length_squared()
                        if length_squared<=0.001:
                                continue
                        var projection_ratio:=clampf((endpoint-a).dot(ab)/length_squared,0.0,1.0)
                        if projection_ratio<=0.08 or projection_ratio>=0.92:
                                continue
                        var projected_point:=a+ab*projection_ratio
                        if endpoint.distance_to(projected_point)<=WALL_JUNCTION_DISTANCE:
                                junction_positions.append(projected_point)
        # Merge near-duplicate junction positions generated by endpoints and T checks.
        var unique_positions:Array[Vector2]=[]
        for position in junction_positions:
                var already_added:=false
                for existing in unique_positions:
                        if position.distance_to(existing)<=WALL_JUNCTION_DISTANCE:
                                already_added=true
                                break
                if not already_added:
                        unique_positions.append(position)
        for center in unique_positions:
                var overlay:=Polygon2D.new()
                var polygon:=PackedVector2Array()
                for k in range(12):
                        var angle:=TAU*float(k)/12.0
                        polygon.append(Vector2(cos(angle),sin(angle))*WALL_JUNCTION_RADIUS)
                overlay.polygon=polygon
                overlay.position=center
                overlay.color=Color(0.45,0.42,0.38)
                overlay.z_index=2
                add_child(overlay)
                wall_junction_overlays.append(overlay)

# Wall upgrade level per team. Team 0 keeps the legacy building_upgrade_levels
# map (save format v1) in sync; team 1 has its own entry for human control.
var wall_levels_by_team:Dictionary={0:1,1:1}

func get_wall_level(team:int=-1)->int:
        var owner_team:=local_player_team if team<0 else team
        if owner_team==0:
                wall_levels_by_team[0]=int(building_upgrade_levels.get("Wall",1))
        return int(wall_levels_by_team.get(owner_team,1))

func is_wall_group_upgrading(team:int=-1)->bool:
        var owner_team:=local_player_team if team<0 else team
        for wall in team_buildings(owner_team):
                if is_instance_valid(wall) and wall.team==owner_team and wall.building_type=="Wall" and wall.health>0 and wall.is_upgrading:
                        return true
        return false

func apply_wall_level_two(wall:Node2D)->void:
        # Idempotent: safe to call on a wall that is already Level 2 (the +100 HP is never applied twice).
        if not is_instance_valid(wall) or wall.building_type!="Wall":return
        wall.building_upgrade_level=2
        if wall.max_health<WALL_HEALTH_L2:
                var bonus:int=WALL_HEALTH_L2-int(wall.max_health)
                wall.max_health=WALL_HEALTH_L2
                wall.health=mini(int(wall.max_health),int(wall.health)+bonus)
                wall.update_health_bar()
        var shape:=wall.get_node_or_null("Polygon2D") as Polygon2D
        if shape!=null:
                shape.color=Color(WALL_LEVEL_TWO_COLOR.r,WALL_LEVEL_TWO_COLOR.g,WALL_LEVEL_TWO_COLOR.b,shape.color.a)
        var name_label:=wall.get_node_or_null("BuildingNameLabel") as Label
        if name_label!=null:
                name_label.text="Gate Level 2" if wall.is_gate else "Wall Level 2"

func upgrade_all_walls_to_level_two(team:int=-1)->void:
        var owner_team:=local_player_team if team<0 else team
        wall_levels_by_team[owner_team]=2
        if owner_team==0:
                building_upgrade_levels["Wall"]=2
        for wall in team_buildings(owner_team):
                if is_instance_valid(wall) and wall.team==owner_team and wall.building_type=="Wall" and wall.health>0:
                        apply_wall_level_two(wall)

func create_wall_construction_site(pos:Vector2,angle:float)->Node2D:
        var structure:=Node2D.new()
        structure.set_script(BuildingScript)
        structure.team=pending_building_team
        structure.max_health=WALL_HEALTH_L1
        structure.health=WALL_HEALTH_L1
        structure.building_type="Wall"
        structure.building_upgrade_level=1
        structure.is_complete=false
        structure.name="Wall"
        structure.position=pos
        structure.rotation=angle
        var shape:=Polygon2D.new()
        shape.name="Polygon2D"
        shape.polygon=PackedVector2Array([Vector2(0,-17),Vector2(33,0),Vector2(0,17),Vector2(-33,0)])
        shape.color=Color(0.45,0.42,0.38)
        structure.add_child(shape)
        var label:=Label.new()
        label.name="BuildingNameLabel"
        label.text="Wall"
        label.position=Vector2(-32,-42)
        label.scale=Vector2(0.8,0.8)
        structure.add_child(label)
        add_child(structure)
        team_buildings(structure.team).append(structure)
        construction_sites.append(structure)
        # Walls built after the group upgrade start at Level 2 automatically.
        if get_wall_level(structure.team)>=2:
                apply_wall_level_two(structure)
        return structure

func notify_wall_batch_manual_order(unit:Node2D)->void:
        # FIX 4: the manual order forgets the worker from ITS OWN team's batch,
        # never from the other team's roster.
        if not is_instance_valid(unit):return
        var saved_tactical:=_tactical_team
        _set_tactical_team(int(unit.team))
        _notify_wall_batch_manual_order_for_team(unit)
        _set_tactical_team(saved_tactical)

func _notify_wall_batch_manual_order_for_team(unit:Node2D)->void:
        if not wall_build_batch.is_empty() and wall_batch_workers.has(unit):
                wall_batch_workers.erase(unit)

func batch_assign_worker(worker:Node2D,site:Node2D)->void:
        if not is_instance_valid(worker) or not is_instance_valid(site):return
        worker.build_target(site,true)

func assign_wall_batch_worker()->void:
        if wall_build_batch.is_empty() or wall_batch_index>=wall_build_batch.size():return
        # FIX 4: worker eligibility is judged against the BATCH'S OWN team (the
        # tactical context), never against the host player's local team - a
        # remote team's wall must never pull idle workers from the other side.
        var wall_team:=_tactical_team
        wall_batch_workers=wall_batch_workers.filter(func(w):return is_instance_valid(w) and w.health>0 and w.team==wall_team and w.soldier_data==null)
        if not wall_batch_workers.is_empty():return
        var nearest:Node2D=null
        var best_distance:=INF
        # E1 (phase 18): the stall-release window used to read the wall clock
        # (Time.get_ticks_msec), which leaked real-time pacing into gameplay:
        # two runs of the same seed could release stalled wall workers at
        # different moments, so the same battle diverged. The window is now
        # measured in simulation seconds like every other gameplay timer.
        var now_sim:=sim_time
        for unit in units:
                if is_worker_idle(unit):
                        # A worker released for stalling is skipped for a while so it is not re-picked at once.
                        if float(wall_batch_released_until.get(unit,0.0))>now_sim:continue
                        var distance:=unit.position.distance_to(wall_build_batch[wall_batch_index].position)
                        if distance<best_distance:
                                best_distance=distance;nearest=unit
        if nearest!=null:
                wall_batch_wait_notified=false
                wall_batch_workers.append(nearest)
                batch_assign_worker(nearest,wall_build_batch[wall_batch_index])
        elif not wall_batch_wait_notified:
                # Report once instead of rewriting the help text every frame.
                wall_batch_wait_notified=true
                help_label.text="Wall batch awaiting an idle worker; searching for one to resume"

func release_stalled_wall_batch_worker(worker:Node2D)->void:
        if not is_instance_valid(worker):return
        var saved_tactical:=_tactical_team
        _set_tactical_team(int(worker.team))
        _release_stalled_wall_batch_worker_for_team(worker)
        _set_tactical_team(saved_tactical)

func _release_stalled_wall_batch_worker_for_team(worker:Node2D)->void:
        if is_instance_valid(worker.build_target_site) and wall_build_batch.size()>0 and wall_batch_index<wall_build_batch.size() and worker.build_target_site==wall_build_batch[wall_batch_index]:
                worker.build_target_site=null
                worker.moving=false
                worker.path_pending=false
                worker.route=PackedVector2Array()
                worker.route_index=0
                worker.destination=worker.position
                worker.stuck_timer=0.0
                worker.stuck_replans=0
        wall_batch_workers.erase(worker)
        wall_batch_stall_tracking.erase(worker)
        wall_batch_released_until[worker]=sim_time+10.0

func prune_wall_batch()->void:
        # Drop segments that no longer exist (e.g. destroyed in combat) and keep the index consistent.
        var active_removed:=false
        var i:=0
        while i<wall_build_batch.size():
                var site=wall_build_batch[i]
                if is_instance_valid(site) and site.health>0:
                        i+=1
                        continue
                wall_build_batch.remove_at(i)
                if i<wall_batch_index:
                        wall_batch_index-=1
                elif i==wall_batch_index:
                        active_removed=true
        if wall_build_batch.is_empty() or wall_batch_index>=wall_build_batch.size():
                if active_removed or wall_build_batch.is_empty():
                        wall_build_batch.clear()
                        wall_batch_index=0
                        wall_batch_workers.clear()
                        wall_batch_stall_tracking.clear()
                        wall_batch_released_until.clear()
                return
        if active_removed:
                wall_batch_stall_tracking.clear()
                var next_site:Node2D=wall_build_batch[wall_batch_index]
                var wall_team:=_tactical_team
                wall_batch_workers=wall_batch_workers.filter(func(w):return is_instance_valid(w) and w.health>0 and w.team==wall_team and w.soldier_data==null)
                for worker in wall_batch_workers.duplicate():
                        batch_assign_worker(worker,next_site)

func monitor_wall_batch_stalled_workers(delta:float)->void:
        if wall_build_batch.is_empty() or wall_batch_index>=wall_build_batch.size():
                wall_batch_stall_tracking.clear()
                return
        var current_site:Node2D=wall_build_batch[wall_batch_index]
        for worker in wall_batch_workers.duplicate():
                if not is_instance_valid(worker) or worker.health<=0 or worker.team!=_tactical_team or worker.soldier_data!=null:
                        wall_batch_stall_tracking.erase(worker)
                        continue
                if worker.build_target_site!=current_site or worker.path_pending or worker.position.distance_to(worker.destination)<=12.0:
                        wall_batch_stall_tracking.erase(worker)
                        continue
                if not wall_batch_stall_tracking.has(worker):
                        wall_batch_stall_tracking[worker]={"position":worker.position,"elapsed":0.0}
                        continue
                var tracking:Dictionary=wall_batch_stall_tracking[worker]
                if worker.position.distance_to(tracking.position)>=4.0:
                        tracking["position"]=worker.position
                        tracking["elapsed"]=0.0
                else:
                        tracking["elapsed"]=float(tracking["elapsed"])+delta
                if float(tracking["elapsed"])>=WALL_BATCH_STALL_TIMEOUT:
                        release_stalled_wall_batch_worker(worker)
                        help_label.text="A stalled wall builder was released; assigning a replacement"
        for worker in wall_batch_stall_tracking.keys():
                if not wall_batch_workers.has(worker):
                        wall_batch_stall_tracking.erase(worker)

func advance_wall_batch(site:Node2D)->void:
        # FIX 4: the completion event advances the OWNING team's batch derived
        # from the site itself, never a global index.
        if not is_instance_valid(site):return
        var saved_tactical:=_tactical_team
        _set_tactical_team(int(site.team))
        _advance_wall_batch_for_team(site)
        _set_tactical_team(saved_tactical)

func _advance_wall_batch_for_team(site:Node2D)->void:
        if wall_build_batch.is_empty() or wall_batch_index>=wall_build_batch.size() or site!=wall_build_batch[wall_batch_index]:return
        wall_batch_index+=1
        wall_batch_stall_tracking.clear()
        if wall_batch_index>=wall_build_batch.size():
                wall_build_batch.clear()
                wall_batch_index=0
                wall_batch_workers.clear()
                help_label.text="Wall batch construction completed"
                return
        var next_site:Node2D=wall_build_batch[wall_batch_index]
        var wall_team:=_tactical_team
        wall_batch_workers=wall_batch_workers.filter(func(w):return is_instance_valid(w) and w.health>0 and w.team==wall_team and w.soldier_data==null)
        for worker in wall_batch_workers.duplicate():
                batch_assign_worker(worker,next_site)
        if wall_batch_workers.is_empty():
                assign_wall_batch_worker()

func update_building_ghost()->void:
        if not placing_building or not is_instance_valid(building_ghost):return
        var snapped=get_placement_position(placement_cursor_world)
        building_ghost.position=snapped;placement_cursor_valid=is_building_placement_valid(snapped)
        var shape=building_ghost.get_node("GhostShape") as Polygon2D
        shape.color=Color(0.1,1.0,0.15,0.82) if placement_cursor_valid else Color(1.0,0.08,0.08,0.82)
        var outline=building_ghost.get_node("GhostOutline") as Line2D
        outline.default_color=Color(0.05,0.9,0.1,1.0) if placement_cursor_valid else Color(1.0,0.05,0.05,1.0)
        var label=building_ghost.get_node("GhostLabel") as Label
        label.text=pending_building+(" - VALID" if placement_cursor_valid else " - INVALID")
        label.modulate=Color(0.5,1.0,0.5) if placement_cursor_valid else Color(1.0,0.35,0.35)
        position_placement_buttons()

func is_position_inside_map(pos:Vector2)->bool:
        var cell=world_to_grid(pos)
        return cell.x>=0 and cell.y>=0 and cell.x<GRID.x and cell.y<GRID.y

func snap_to_map_cell(pos:Vector2)->Vector2:
        var cell=world_to_grid(pos)
        cell.x=clampi(cell.x,0,GRID.x-1)
        cell.y=clampi(cell.y,0,GRID.y-1)
        return grid_to_screen(cell)

func create_team_building(building_type:String,pos:Vector2,team:int,complete:bool)->Node2D:
        var structure:=Node2D.new()
        structure.set_script(BuildingScript)
        structure.team=team
        structure.max_health=40 if building_type in ["Spike Trap","Pit Trap"] else 150 if building_type in ["Trench","Bridge"] else 1200 if building_type=="Keep" else 450 if building_type=="Archer Tower" else 600 if building_type=="Cannon Tower" else 350 if building_type=="Beacon Tower" else 1000 if building_type=="Town Center" else 500 if building_type=="Guard Tower" else 200 if building_type=="Wall" else 300
        structure.health=structure.max_health
        structure.building_type=building_type
        structure.building_upgrade_level=int(team_building_upgrade_levels(team).get(building_type,1))
        structure.is_complete=complete
        structure.name=building_type
        structure.position=pos
        var shape:=Polygon2D.new()
        shape.name="Polygon2D"
        shape.polygon=PackedVector2Array([Vector2(0,-17),Vector2(33,0),Vector2(0,17),Vector2(-33,0)]) if building_type=="Wall" else PackedVector2Array([Vector2(0,-15),Vector2(30,0),Vector2(0,15),Vector2(-30,0)]) if building_type=="Trench" else PackedVector2Array([Vector2(-26,-10),Vector2(26,-10),Vector2(26,10),Vector2(-26,10)]) if building_type=="Bridge" else PackedVector2Array([Vector2(0,-12),Vector2(5,-4),Vector2(13,0),Vector2(5,4),Vector2(0,12),Vector2(-5,4),Vector2(-13,0),Vector2(-5,-4)]) if building_type=="Spike Trap" else PackedVector2Array([Vector2(0,-11),Vector2(20,0),Vector2(0,11),Vector2(-20,0)]) if building_type=="Pit Trap" else PackedVector2Array([Vector2(0,-26),Vector2(24,-10),Vector2(24,12),Vector2(0,28),Vector2(-24,12),Vector2(-24,-10)])
        shape.color={"Farm":Color(0.65,0.55,0.25),"House":Color(0.65,0.3,0.22),"Barracks":Color(0.3,0.32,0.4),"Guard Tower":Color(0.35,0.55,0.65),"Wall":Color(0.45,0.42,0.38),"Warehouse":Color(0.55,0.48,0.32),"Lumber Mill":Color(0.35,0.52,0.25),"Quarry":Color(0.48,0.48,0.52),"Gold Mine":Color(0.72,0.62,0.22),"Mill":Color(0.75,0.72,0.48),"Watchtower":Color(0.55,0.68,0.72),"Market":Color(0.62,0.38,0.28),"Motivation Center":Color(0.42,0.52,0.68),"Archery Range":Color(0.35,0.62,0.25),"Stable":Color(0.62,0.38,0.22),"Siege Workshop":Color(0.5,0.38,0.3),"Blacksmith":Color(0.38,0.38,0.42),"Healing Center":Color(0.85,0.85,0.9),"Keep":Color(0.48,0.42,0.36),"Generals Hall":Color(0.62,0.48,0.72),"University":Color(0.38,0.58,0.72),"Trench":Color(0.22,0.15,0.09),"Bridge":Color(0.62,0.45,0.25),"Spike Trap":Color(0.5,0.5,0.55),"Pit Trap":Color(0.28,0.2,0.12),"Archer Tower":Color(0.3,0.6,0.35),"Cannon Tower":Color(0.35,0.35,0.4),"Beacon Tower":Color(0.8,0.45,0.2)}.get(building_type,Color(0.5,0.5,0.5))
        structure.add_child(shape)
        if building_type=="Trench" or structure.is_trap():structure.z_index=-1
        if structure.is_trap():structure.modulate.a=0.7
        var label:=Label.new()
        label.name="BuildingNameLabel"
        label.text=building_type
        label.position=Vector2(-32,-42)
        label.scale=Vector2(0.8,0.8)
        structure.add_child(label)
        if team==1 and not structure.is_trap():structure.modulate=Color(1.0,0.68,0.68)
        add_child(structure)
        return structure

func place_building(pos:Vector2) -> void:
        if not placing_building: return
        if mp_client_command("place",{"building":pending_building,"pos":pos}):
                cancel_build_placement()
                return
        pos=get_placement_position(pos)
        if not is_building_placement_valid(pos):
                help_label.text="Invalid placement: red preview cannot be placed"
                return
        var owner_team:=pending_building_team
        var cost:Dictionary=building_cost[pending_building]
        var stock:Dictionary=team_resources(owner_team)
        for key in cost: stock[key]=int(stock[key])-int(cost[key]);economy_ledger_spend(owner_team,key,int(cost[key]))
        var structure:=create_team_building(pending_building,pos,owner_team,false)
        team_buildings(owner_team).append(structure)
        construction_sites.append(structure)
        if pending_building=="Wall" and get_wall_level(owner_team)>=2:
                apply_wall_level_two(structure)
        assign_builder_to_site(structure)
        placing_building=false;preview_initialized=false
        if is_instance_valid(building_ghost):building_ghost.queue_free();building_ghost=null
        if is_instance_valid(preview_confirm_button):preview_confirm_button.queue_free()
        if is_instance_valid(preview_cancel_button):preview_cancel_button.queue_free()
        preview_confirm_button=null;preview_cancel_button=null
        help_label.text="Tap units then tap destination. Drag to pan."
        update_status()


func find_upgrading_building_at(pos:Vector2)->Node2D:
        for structure in team_buildings(local_player_team):
                if is_instance_valid(structure) and structure.team==local_player_team and structure.is_upgrading and Rect2(structure.position-Vector2(26,30),Vector2(52,60)).has_point(pos):return structure
        return null

func assign_selected_workers_to_upgrade(structure:Node2D)->void:
        if mp_client_command("assign_builders",{"site":int(structure.get("net_id")) if is_instance_valid(structure) else -1}):return
        if not is_instance_valid(structure) or not structure.is_upgrading:return
        var assigned:=0
        var rejected:=0
        for worker in selected:
                if not is_instance_valid(worker) or worker.team!=structure.team:continue
                if worker.upgrade_target_building==structure:continue
                if structure.get_upgrade_worker_count()>=8:
                        rejected+=1
                        continue
                if worker.upgrade_target(structure):
                        assigned+=1
        if assigned>0:
                clear_selection()
                help_label.text="Added %d worker(s) to upgrade — %d/8 workers" % [assigned,structure.get_upgrade_worker_count()]
        elif rejected>0:
                help_label.text="Upgrade worker limit reached (8)"
        else:
                help_label.text="No new workers assigned — %d/8 workers" % structure.get_upgrade_worker_count()

func find_unfinished_building_at(pos:Vector2)->Node2D:
        for site in construction_sites:
                if is_instance_valid(site) and site.team==local_player_team and not site.is_complete and Rect2(site.position-Vector2(26,30),Vector2(52,60)).has_point(pos):return site
        return null

func cancel_selected_construction()->void:
        if mp_client_command("cancel_construction",{"building":int(selected_building.get("net_id")) if is_instance_valid(selected_building) else -1}):return
        var site=selected_building
        if not is_instance_valid(site) or site.is_complete or not construction_sites.has(site):
                help_label.text="Select an unfinished building first"
                return
        var refund_team:int=site.team
        var cost:Dictionary=building_cost.get(site.building_type,{})
        var refund_stock:Dictionary=team_resources(refund_team)
        for key in cost:
                refund_stock[key]=int(refund_stock.get(key,0))+int(floor(float(cost[key])*0.6));economy_ledger_gain(refund_team,key,int(floor(float(cost[key])*0.6)))
        # If this is a wall-batch segment, remove it from the queue before
        # releasing builders so the batch index never points at a cancelled site.
        var cancelled_wall_batch_index:=-1
        if site.building_type=="Wall":
                cancelled_wall_batch_index=wall_build_batch.find(site)
                if cancelled_wall_batch_index>=0:
                        wall_build_batch.remove_at(cancelled_wall_batch_index)
        # Release builders assigned to the cancelled site.
        for unit in units:
                if is_instance_valid(unit) and unit.build_target_site==site:
                        unit.build_target_site=null
                        unit.moving=false
                        unit.path_pending=false
                        unit.route=PackedVector2Array()
                        unit.route_index=0
                        unit.destination=unit.position
        # Redirect committed participants when the active segment is cancelled.
        if cancelled_wall_batch_index>=0 and cancelled_wall_batch_index==wall_batch_index:
                wall_batch_stall_tracking.clear()
                if wall_build_batch.is_empty() or wall_batch_index>=wall_build_batch.size():
                        wall_build_batch.clear()
                        wall_batch_index=0
                        wall_batch_workers.clear()
                else:
                        var next_wall_site:Node2D=wall_build_batch[wall_batch_index]
                        var cancel_wall_team:=_tactical_team
                        wall_batch_workers=wall_batch_workers.filter(func(w):return is_instance_valid(w) and w.health>0 and w.team==cancel_wall_team and w.soldier_data==null)
                        for worker in wall_batch_workers.duplicate():
                                batch_assign_worker(worker,next_wall_site)
                        if wall_batch_workers.is_empty():
                                assign_wall_batch_worker()
        construction_sites.erase(site)
        team_buildings(site.team).erase(site)
        storage_points.erase(site)
        if is_instance_valid(site):site.queue_free()
        selected_building=null
        if is_instance_valid(cancel_build_button):cancel_build_button.visible=false
        help_label.text="Construction cancelled — 60% of resources refunded"
        update_status()

func demolish_selected_building()->void:
        if mp_client_command("demolish",{"building":int(selected_building.get("net_id")) if is_instance_valid(selected_building) else -1}):return
        var structure=selected_building
        if not is_instance_valid(structure) or structure.team!=local_player_team or not structure.is_complete or structure.building_type=="Town Center" or not team_buildings(structure.team).has(structure):
                help_label.text="Select a completed building to demolish"
                return
        var refund_team:int=structure.team
        var cost:Dictionary=building_cost.get(structure.building_type,{})
        var refund_stock:Dictionary=team_resources(refund_team)
        for key in cost:
                refund_stock[key]=int(refund_stock.get(key,0))+int(floor(float(cost[key])*0.15));economy_ledger_gain(refund_team,key,int(floor(float(cost[key])*0.15)))
        if structure.building_type=="Motivation Center":
                stop_motivation_effect(refund_team)
        elif structure.building_type=="Warehouse":
                storage_points.erase(structure)
        if structure.population_bonus>0:
                team_add_population_cap(refund_team,-structure.population_bonus)
                structure.population_bonus=0
        if structure.storage_bonus>0:
                if structure.team==0:
                        storage_capacity=max(4000,storage_capacity-structure.storage_bonus)
                else:
                        enemy_storage_capacity=max(4000,enemy_storage_capacity-structure.storage_bonus)
                structure.storage_bonus=0
                reduce_resources_to_capacity()
        if structure.building_type=="Healing Center":
                _release_healing_center_units(structure)
        if structure.building_type=="Keep":
                release_keep_units(structure)
        if structure.is_gate:
                gate_state_changed(structure)
        team_buildings(structure.team).erase(structure)
        if structure.building_type=="Wall":
                update_wall_connection_visuals()
        if structure.building_type=="Motivation Center":close_motivation_center_window()
        construction_sites.erase(structure)
        if is_instance_valid(structure):structure.queue_free()
        selected_building=null
        if is_instance_valid(cancel_build_button):cancel_build_button.visible=false
        if is_instance_valid(demolish_building_button):demolish_building_button.visible=false
        if is_instance_valid(upgrade_town_center_button):upgrade_town_center_button.visible=false
        if is_instance_valid(upgrade_building_button):upgrade_building_button.visible=false
        help_label.text="Building demolished — 15% of resources refunded"
        update_status()

func is_worker_idle(unit:Node2D)->bool:
        return is_instance_valid(unit) and unit.soldier_data==null and unit.health>0 and not unit.sheltered and not unit.shelter_pending and not unit.moving and not unit.path_pending and unit.target==null and unit.harvest_target_node==null and unit.resume_harvest_node==null and unit.storage_target==null and unit.build_target_site==null and unit.upgrade_target_building==null

func assign_builder_to_site(site:Node2D)->void:
        var builder:Node2D=null
        var nearest=INF
        for unit in units:
                if is_worker_idle(unit) and unit.team==site.team:
                        var d=unit.position.distance_to(site.position)
                        if d<nearest:nearest=d;builder=unit
        if builder!=null:builder.build_target(site)

func player_unit_died(unit:Node2D)->void:
        unit_died_for_team(unit,0)

func enemy_unit_died(unit:Node2D)->void:
        unit_died_for_team(unit,1)

# Shared death accounting for BOTH teams (PvP prep): stats, population,
# general bookkeeping and player-facing presentation follow the DEAD UNIT'S
# team, so the same rules apply to whichever roster the unit belonged to.
# AI-controller bookkeeping stays on the AI side (enemy_orders forgets the
# team-1 units it directed).
func unit_died_for_team(unit:Node2D,team:int)->void:
        if team==0:stat_losses+=1
        else:stat_enemy_losses+=1
        # E9 (phase 20): position-stamped death events feed the battle-flow
        # monitor's collapsing-wing detection.
        if unit!=null:decision_log.append({"t":snappedf(sim_time,0.1),"type":"unit_death","team":int(unit.team),"x":unit.position.x,"y":unit.position.y})
        if unit==null or int(unit.team)!=team:return
        team_add_population(team,-maxi(1,int(unit.population_cost)))
        if unit.is_general and unit.general_data!=null:
                team_general_manager(team).mark_general_dead(unit.general_data.general_id)
                if team==local_player_team:
                        alert_center.push(I18NScript.t("alert_general_down"),unit.position,Color(0.7,0.4,1.0),"",0.0,sim_time)
        if team==local_player_team:update_status()
        # M10: drop the dead unit's per-unit bookkeeping in enemy_orders
        # (saved restore targets, group stall trackers) so long battles
        # do not accumulate entries for units that will never return.
        if team==1:enemy_orders.forget_unit(unit)

# AI mirror of the player's upgrade path: the Town Center upgrade costs the same 200/150/100,
# every other building the same 120/80/60, and no other building may be upgraded before the
# enemy Town Center is Level 2 (same rule as find_town_center_level()>=2 for the player).
func enemy_town_center_level()->int:
        for b in enemy_buildings:
                if is_instance_valid(b) and b.health>0 and b.building_type=="Town Center":return int(b.town_center_level)
        return 1

func upgrade_enemy_building(structure:Node2D)->bool:
        if not is_instance_valid(structure) or structure.health<=0 or not structure.is_complete or structure.is_upgrading:return false
        var cost:Dictionary={"wood":200,"gold":150,"stone":100} if structure.building_type=="Town Center" else {"wood":120,"gold":80,"stone":60}
        if structure.building_type!="Town Center" and enemy_town_center_level()<2:return false
        if structure.building_type=="Town Center" and int(structure.town_center_level)>=2:return false
        if structure.building_type!="Town Center" and structure.building_upgrade_level>=2:return false
        for key in cost:
                if int(enemy_resources.get(key,0))<int(cost[key]):return false
        var worker:Node2D=null
        var nearest:=INF
        for w in units:
                if is_worker_idle(w) and w.team==1:
                        var d=w.position.distance_to(structure.position)
                        if d<nearest:
                                nearest=d
                                worker=w
        if worker==null:return false
        for key in cost:enemy_resources[key]=int(enemy_resources[key])-int(cost[key]);economy_ledger_spend(1,key,int(cost[key]))
        if structure.building_type=="Town Center":structure.begin_upgrade()
        else:structure.begin_building_upgrade()
        if not worker.upgrade_target(structure):
                structure.cancel_upgrade()
                for key in cost:enemy_resources[key]=int(enemy_resources[key])+int(cost[key]);economy_ledger_gain(1,key,int(cost[key]))
                return false
        return true

func enemy_building_destroyed(b:Node2D)->void:
        building_destroyed_for_team(b,1)

func enemy_start_worker_training()->bool:
        if enemy_worker_training_remaining>0.0 or enemy_population>=enemy_population_cap or int(enemy_resources.get("food",0))<50:return false
        var center:Node2D=null
        for b in enemy_buildings:
                if is_instance_valid(b) and b.health>0 and b.is_complete and b.building_type=="Town Center":
                        center=b
                        break
        if center==null:return false
        enemy_resources["food"]=int(enemy_resources["food"])-50;economy_ledger_spend(1,"food",50)
        enemy_worker_training_remaining=WORKER_TRAINING_TIME
        return true

func enemy_complete_worker_training()->void:
        enemy_worker_training_remaining=0.0
        var center:Node2D=null
        for b in enemy_buildings:
                if is_instance_valid(b) and b.health>0 and b.building_type=="Town Center":
                        center=b
                        break
        if center==null:
                enemy_resources["food"]=int(enemy_resources["food"])+50;economy_ledger_gain(1,"food",50)
                return
        var worker:Node2D=UnitScene.instantiate()
        add_child(worker)
        worker.set_team(1)
        worker.position=find_spawn_position(center.position)
        units.append(worker)
        enemy_population+=1

func player_building_destroyed(b:Node2D)->void:
        building_destroyed_for_team(b,0)

# Shared destruction accounting for BOTH teams (PvP prep): capacity returns,
# storage trimming, gate/healing/wall cleanup and the player-facing status
# refresh follow the DESTROYED BUILDING's team. The Town Center result is
# judged from the LOCAL team's perspective (its own TC is defeat, the hostile
# TC is victory; team-0 TCs still enter through town_center_destroyed).
func building_destroyed_for_team(b:Node2D,team:int)->void:
        if not is_instance_valid(b) or int(b.team)!=team or not b.is_complete:return
        if b.building_type=="Town Center" and match_end_enabled and not match_over:
                end_match("defeat" if b.team==local_player_team else "victory")
        if b.population_bonus>0:
                team_add_population_cap(team,-b.population_bonus)
                b.population_bonus=0
        if b.storage_bonus>0:
                if team==0:storage_capacity=max(4000,storage_capacity-b.storage_bonus)
                else:enemy_storage_capacity=maxi(4000,enemy_storage_capacity-b.storage_bonus)
                b.storage_bonus=0
                reduce_resources_to_capacity(team)
        storage_points.erase(b)
        if b.is_gate:
                gate_state_changed(b)
        if b.building_type=="Healing Center":
                _release_healing_center_units(b)
        elif b.building_type=="Wall":
                update_wall_connection_visuals()
        update_status()

# Shared upgrade core for BOTH teams (same rules, same costs): pays from the
# team's stock, assigns an idle worker OF THE STRUCTURE'S OWN TEAM, starts the
# upgrade and refunds on failure. tc_upgrade=true uses the Town Center path.
func _begin_team_structure_upgrade(structure:Node2D,cost:Dictionary,tc_upgrade:bool)->bool:
        if not is_instance_valid(structure):return false
        var owner_team:int=structure.team
        var stock:Dictionary=team_resources(owner_team)
        for key in cost:
                if int(stock.get(key,0))<int(cost[key]):return false
        var worker:Node2D=null
        var nearest=INF
        for w in units:
                if is_worker_idle(w) and w.team==owner_team:
                        var d=w.position.distance_to(structure.position)
                        if d<nearest:nearest=d;worker=w
        if worker==null:return false
        for key in cost:stock[key]=int(stock[key])-int(cost[key]);economy_ledger_spend(owner_team,key,int(cost[key]))
        if tc_upgrade:structure.begin_upgrade()
        else:structure.begin_building_upgrade()
        if not worker.upgrade_target(structure):
                structure.cancel_upgrade()
                for key in cost:stock[key]=int(stock[key])+int(cost[key]);economy_ledger_gain(owner_team,key,int(cost[key]))
                return false
        return true

func upgrade_selected_town_center()->void:
        if mp_client_command("upgrade_tc",{"building":int(selected_building.get("net_id")) if is_instance_valid(selected_building) else -1}):return
        var tc=selected_building
        if not is_instance_valid(tc) or tc.team!=local_player_team or tc.building_type!="Town Center" or tc.town_center_level>=2 or tc.is_upgrading:
                help_label.text="Town Center is already upgrading or cannot be upgraded"
                return
        var cost={"wood":200,"gold":150,"stone":100}
        if not _begin_team_structure_upgrade(tc,cost,true):
                var stock:Dictionary=team_resources(tc.team)
                for key in cost:
                        if int(stock.get(key,0))<int(cost[key]):
                                help_label.text="Town Center upgrade requires 200 wood, 150 gold and 100 stone"
                                return
                help_label.text="No available worker to upgrade Town Center"
                return
        if is_instance_valid(upgrade_town_center_button):upgrade_town_center_button.visible=false
        help_label.text="Town Center upgrade started — Level 2"
        update_status()

func find_town_center_level(team:int=-1)->int:
        var owner_team:=local_player_team if team<0 else team
        for b in team_buildings(owner_team):
                if is_instance_valid(b) and b.team==owner_team and b.building_type=="Town Center":return b.town_center_level
        return 1

func upgrade_selected_building()->void:
        if mp_client_command("upgrade_building",{"building":int(selected_building.get("net_id")) if is_instance_valid(selected_building) else -1}):return
        var b=selected_building
        if not is_instance_valid(b) or b.team!=local_player_team or not b.is_complete or b.building_type=="Town Center" or b.is_upgrading or b.building_upgrade_level>=2:
                help_label.text="Select an eligible completed building"
                return
        if b.building_type=="Wall":
                if get_wall_level(b.team)>=2:
                        help_label.text="Walls are already Level 2"
                        return
                if is_wall_group_upgrading(b.team):
                        help_label.text="A wall upgrade is already in progress"
                        return
        if find_town_center_level(b.team)<2:
                help_label.text="Upgrade Town Center to Level 2 first"
                return
        var cost={"wood":120,"gold":80,"stone":60}
        var stock:Dictionary=team_resources(b.team)
        for key in cost:
                if int(stock.get(key,0))<int(cost[key]):
                        help_label.text="Building upgrade requires 120 wood, 80 gold and 60 stone"
                        return
        if not _begin_team_structure_upgrade(b,cost,false):
                help_label.text="No available worker to upgrade this building"
                return
        clear_selection()
        if is_instance_valid(upgrade_building_button):upgrade_building_button.visible=false
        help_label.text="Building upgrade started — Level 2"
        update_status()


func fortify_selected_keep(b:Node2D)->void:
        if mp_client_command("fortify",{"building":int(b.get("net_id")) if is_instance_valid(b) else -1}):return
        if not is_instance_valid(b) or b.team!=local_player_team or b.building_type!="Keep" or not b.is_complete:
                return
        if b.building_upgrade_level<2:
                help_label.text="Keep Level 2 required for fortification"
                return
        if b.keep_fortified or b.keep_fortifying:
                help_label.text="Keep is already fortified or fortifying"
                return
        var cost={"wood":150,"stone":200,"gold":100}
        var stock:Dictionary=team_resources(b.team)
        for key in cost:
                if int(stock.get(key,0))<int(cost[key]):
                        help_label.text="Fortification requires 150 wood, 200 stone and 100 gold"
                        return
        if not _begin_team_structure_upgrade(b,cost,false):
                help_label.text="No available worker to fortify the Keep"
                return
        close_building_action_window()
        clear_selection()
        help_label.text="Keep fortification started"
        update_status()

func building_upgrade_completed(b:Node2D)->void:
        team_building_upgrade_levels(b.team)[b.building_type]=2
        # A5 alert (phase 13) — pushed for the locally controlled team only.
        if b.team==local_player_team:
                alert_center.push(I18NScript.tf("alert_upgraded",[b.building_type]),b.position,Color(0.5,0.7,1.0),"",0.0,sim_time)
                if audio!=null:audio.play("upgrade")
        if b.building_type=="House":
                team_add_population_cap(b.team,3)
                b.population_bonus+=3
        elif b.building_type=="Warehouse":
                if b.team==0:storage_capacity+=1000
                else:enemy_storage_capacity+=1000
                b.storage_bonus+=1000
        elif b.building_type=="Watchtower":
                b.update_range_indicator_geometry()
        elif b.building_type=="Guard Tower":
                b.attack_range+=50.0
                b.attack_damage+=10
                b.update_range_indicator_geometry()
        elif b.building_type=="Barracks":
                b.max_health+=150
                b.health+=150
                b.update_health_bar()
        elif b.building_type=="Lumber Mill":pass
        elif b.building_type=="Gold Mine":pass
        elif b.building_type=="Mill":pass
        elif b.building_type=="Healing Center":
                b.update_range_indicator_geometry()
        elif b.building_type=="Wall":
                # One upgrade levels up every wall OF THE SAME TEAM (built or still under construction).
                upgrade_all_walls_to_level_two(b.team)
                help_label.text="All walls upgraded to Level 2 (+100 HP each)"
        update_status()

func beacon_ignited(_beacon:Node2D,enemy_count_detected:int)->void:
        if is_instance_valid(_beacon) and _beacon.team!=local_player_team:return
        if is_instance_valid(help_label):
                help_label.text="BEACON LIT: %d enemy unit(s) near — nearby towers and wall weapons fire faster!" % enemy_count_detected

func pour_boiling_oil(wall:Node2D)->void:
        if mp_client_command("pour_oil",{"building":int(wall.get("net_id")) if is_instance_valid(wall) else -1}):return
        if not is_instance_valid(wall):return
        if wall.pour_oil():
                help_label.text="Boiling oil poured!"
        else:
                help_label.text="Boiling oil is recharging"
        close_building_action_window()
        open_building_action_window()

func install_wall_attachment(wall:Node2D,kind:String)->void:
        if mp_client_command("wall_attachment",{"building":int(wall.get("net_id")) if is_instance_valid(wall) else -1,"kind":kind}):return
        if not is_instance_valid(wall) or wall.building_type!="Wall" or not wall.is_complete or wall.wall_attachment!="":return
        var cost:Dictionary=WALL_ATTACHMENT_COSTS.get(kind,{})
        var stock:Dictionary=team_resources(local_player_team)
        for key in cost:
                if int(stock.get(key,0))<int(cost[key]):
                        help_label.text="Not enough resources for %s" % wall.WALL_ATTACHMENTS[kind]["label"]
                        return
        if not _install_wall_attachment_for_team(local_player_team,wall,kind):return
        help_label.text="%s installed" % wall.WALL_ATTACHMENTS[kind]["label"]
        update_status()
        close_building_action_window()
        open_building_action_window()

# Shared purchase path for the wall attachment: validates the wall state and
# affordability for the GIVEN team, deducts once, then fits the weapon. The
# remote "wall_attachment" op and the local UI flow both land here, so a
# client can never fit an attachment on someone else's wall or for free.
func _install_wall_attachment_for_team(team:int,wall:Node2D,kind:String)->bool:
        if wall==null or not is_instance_valid(wall) or wall.building_type!="Wall" or not wall.is_complete or wall.wall_attachment!="":return false
        if not wall.WALL_ATTACHMENTS.has(kind):return false
        var cost:Dictionary=WALL_ATTACHMENT_COSTS.get(kind,{})
        var stock:Dictionary=team_resources(team)
        for key in cost:
                if int(stock.get(key,0))<int(cost[key]):return false
        for key in cost:stock[key]=int(stock[key])-int(cost[key]);economy_ledger_spend(team,key,int(cost[key]))
        wall.set_wall_attachment(kind)
        return true

const WALL_ATTACHMENT_COSTS:={
        "arrow_slit":{"wood":30,"gold":15},
        "ballista":{"wood":80,"gold":50,"stone":30},
        "walkway":{"wood":40,"gold":10},
        "boiling_oil":{"wood":60,"gold":40,"stone":20}
}

func watchtower_alert(tower:Node2D, enemy_count_detected:int)->void:
        # Only the locally controlled team's towers raise player-facing alerts.
        if is_instance_valid(tower) and tower.team!=local_player_team:return
        if watchtower_alert_cooldown>0.0:
                return
        watchtower_alert_cooldown=15.0
        if is_instance_valid(help_label):
                help_label.text="WARNING: %d enemy unit(s) detected!" % enemy_count_detected
        # A5: the tower alert now also raises a toast + minimap pulse.
        if is_instance_valid(tower):
                alert_center.push(I18NScript.t("alert_under_attack"),tower.position,Color(1.0,0.35,0.25),"under_attack",10.0,sim_time)
                if audio!=null:audio.play("alert")

func building_completed(b:Node2D)->void:
        construction_sites.erase(b)
        advance_wall_batch(b)
        # A1 stats + A5 alert (phase 13).
        if b.team==0:
                stat_buildings_built+=1
        else:
                stat_enemy_buildings_built+=1
        if b.team==local_player_team:
                alert_center.push(I18NScript.tf("alert_built",[b.building_type]),b.position,Color(0.4,0.85,0.5),"",0.0,sim_time)
                if audio!=null:audio.play("build_done")
        # Completion bonuses follow the OWNING team with the same level rules
        # for both teams (PvP prep): House +5/+8, Warehouse +1000/+2000 and the
        # level-2 Guard Tower / Barracks / Wall effects apply identically.
        if b.building_type=="House":
                var house_bonus:=8 if b.building_upgrade_level>=2 else 5
                team_add_population_cap(b.team,house_bonus)
                b.population_bonus=house_bonus
        var name_label:Label=b.get_node_or_null("BuildingNameLabel")
        if is_instance_valid(name_label):
                name_label.text=b.building_type + (" Level 2" if b.building_upgrade_level>=2 else "")
        if b.building_type=="Warehouse":
                var warehouse_bonus:=2000 if b.building_upgrade_level>=2 else 1000
                if b.team==0:storage_capacity+=warehouse_bonus
                else:enemy_storage_capacity+=warehouse_bonus
                b.storage_bonus=warehouse_bonus
                if not storage_points.has(b):
                        storage_points.append(b)
        elif b.building_type=="Guard Tower" and b.building_upgrade_level>=2:
                b.attack_range+=50.0
                b.attack_damage+=10
                b.update_range_indicator_geometry()
        elif b.building_type=="Barracks" and b.building_upgrade_level>=2:
                b.max_health+=150
                b.health+=150
                b.update_health_bar()
        elif b.building_type=="Wall" and b.building_upgrade_level>=2:
                apply_wall_level_two(b)
        if b.building_type=="Wall":
                update_wall_connection_visuals()
        update_status()

func toggle_pause()->void:
        game_paused=not game_paused
        get_tree().paused=game_paused
        if is_instance_valid(pause_toggle_button):
                pause_toggle_button.text="Resume" if game_paused else "Pause"
        if is_instance_valid(help_label):
                help_label.text="Game paused — press Resume to continue" if game_paused else "Game resumed"

func toggle_fog()->void:
        if fog==null:return
        fog.set_enabled(not fog.enabled)
        fog_button.text="Fog: ON" if fog.enabled else "Fog: OFF"
        help_label.text="Fog of war enabled — scouts and towers reveal the map" if fog.enabled else "Fog of war disabled"

func toggle_player_auto_attack()->void:
        if mp_client_command("auto_attack",{"enabled":not team_auto_attack_enabled(local_player_team)}):return
        var owner_team:=local_player_team
        if owner_team==0:
                player_auto_attack=not player_auto_attack
        else:
                team_auto_attack[owner_team]=not team_auto_attack_enabled(owner_team)
        var enabled:=team_auto_attack_enabled(owner_team)
        if is_instance_valid(auto_attack_button):
                auto_attack_button.text="Auto-Attack: ON" if enabled else "Auto-Attack: OFF"
        help_label.text="Your idle soldiers will %s enemies in range" % ("attack" if enabled else "ignore")

func cycle_enemy_difficulty()->void:
        var order:Array=EnemyAIScript.DIFFICULTY_ORDER
        enemy_difficulty=order[(order.find(enemy_difficulty)+1)%order.size()]
        if is_instance_valid(enemy_difficulty_button):
                enemy_difficulty_button.text="Difficulty: "+enemy_difficulty
        help_label.text="Enemy difficulty: %s (applies to what the enemy builds and sends from now on)" % enemy_difficulty

func toggle_enemy()->void:
        enemy_enabled=not enemy_enabled
        if is_instance_valid(enemy_toggle_button):
                enemy_toggle_button.text="Enemy: ON" if enemy_enabled else "Enemy: OFF"
        if not enemy_enabled:
                enemy_attack_active=false
                enemy_attack_group.clear()
                for u in units:
                        if is_instance_valid(u) and u.team==1:
                                u.target=null
                                u.harvest_target_node=null
                                u.storage_target=null
                                u.build_target_site=null
                                u.resume_harvest_node=null
                                u.moving=false
                                u.path_pending=false
                                u.route=PackedVector2Array()
                                u.route_index=0
                                u.destination=u.position
                                u.acquire_timer=999999.0
        else:
                for u in units:
                        if is_instance_valid(u) and u.team==1:
                                u.acquire_timer=0.0
        update_status()
        help_label.text="Enemy activity disabled for testing" if not enemy_enabled else "Enemy activity enabled"

# E9 (phase 20): strength = living soldiers' max health plus living
# buildings' current health. Cheap O(n) sums, run at 2 Hz.
func update_power_bar()->void:
        if power_bar==null or not is_instance_valid(power_bar):return
        var strength0:=0.0
        var strength1:=0.0
        for unit in units:
                if not is_instance_valid(unit) or unit.health<=0:continue
                if unit.team==0:strength0+=float(unit.max_health)
                else:strength1+=float(unit.max_health)
        for building in buildings:
                if is_instance_valid(building) and building.health>0:strength0+=float(building.health)/2.0
        for building in enemy_buildings:
                if is_instance_valid(building) and building.health>0:strength1+=float(building.health)/2.0
        power_bar.call("update_strengths",strength0,strength1)

func update_status() -> void:
        var view:Dictionary=team_resources(local_player_team)
        if status_label:
                status_label.text="Wood: %d  Food: %d  Gold: %d  Stone: %d\nPopulation: %d/%d  Selected: %d  Enemies: %d\nBuildings: %d  Enemy base: %d  Storage: %d" % [int(view.get("wood",0)),int(view.get("food",0)),int(view.get("gold",0)),int(view.get("stone",0)),team_population(local_player_team),team_population_cap(local_player_team),selected.size(),hostile_count(local_player_team),team_buildings(local_player_team).size(),team_buildings(hostile_team_of(local_player_team)).size(),team_storage_capacity(local_player_team)]
        # Compact top-bar chips: same live values as the full status text.
        if is_instance_valid(chip_wood_label):chip_wood_label.text=I18NScript.t("chip_wood")+": "+str(int(view.get("wood",0)))
        if is_instance_valid(chip_food_label):chip_food_label.text=I18NScript.t("chip_food")+": "+str(int(view.get("food",0)))
        if is_instance_valid(chip_gold_label):chip_gold_label.text=I18NScript.t("chip_gold")+": "+str(int(view.get("gold",0)))
        if is_instance_valid(chip_stone_label):chip_stone_label.text=I18NScript.t("chip_stone")+": "+str(int(view.get("stone",0)))
        if is_instance_valid(chip_pop_label):chip_pop_label.text=I18NScript.t("chip_pop")+": %d/%d"%[team_population(local_player_team),team_population_cap(local_player_team)]
        if is_instance_valid(chip_selected_label):chip_selected_label.text=I18NScript.tf("chip_selected",[selected.size()])
        if is_instance_valid(chip_enemies_label):chip_enemies_label.text=I18NScript.tf("chip_enemies",[hostile_count(local_player_team)])

func _process(delta:float) -> void:
        # Phase 13: match lifecycle freeze - the result screen (HUD, ALWAYS
        # processing) stays interactive while the simulation stops.
        if match_over:return
        # Multiplayer client: presentation-only step. Every authoritative
        # system (AI, economy, combat, construction, production) runs on the
        # host and arrives through replication; the client never mutates
        # gameplay state locally.
        if mp_client_world:
                mp_client_step(delta)
                return
        sim_time+=delta
        audio.sim_time=sim_time
        refresh_frame_caches()
        process_daynight(delta)
        process_landmarks(delta)
        if battle_flow!=null:battle_flow.call("step",self,delta)
        power_bar_clock-=delta
        if power_bar_clock<=0.0:
                power_bar_clock=0.5
                update_power_bar()
        alert_center.process(sim_time)
        process_rally_cooldowns(delta)
        update_tactic_button_progress()
        update_selection_panel()
        tactic_manager.process(delta)
        general_leadership.process(delta)
        process_pending_shielded_advance(delta)
        process_pending_volley_focus(delta)
        process_active_defend_zone(delta)
        process_active_protect_zone(delta)
        process_active_patrol_route(delta)
        process_pending_pincer_flank(delta)
        process_pincer_area_queue()
        process_breach_and_storm(delta)
        process_deep_raid(delta)
        heavy_lancers.update(units,delta)
        enemy_lancers.update(units,delta)
        if enemy_enabled:process_enemy_tactics(delta)
        process_phalanx()
        process_tower_support(delta)
        process_last_stand(delta)
        process_citadel_bastion(delta)
        # Phase 14: the player-side ambush setup window follows leadership too.
        ambush_cover.setup_time=general_leadership.ambush_setup_time(local_player_team,AmbushCoverScript.SETUP_TIME)
        ambush_cover.update(units,tree_positions,delta,tree_bucket)
        process_ambush_cover(delta)
        process_bait_flank(delta)
        process_vanguard_hold(delta)
        process_siege_escort(delta)
        process_double_front_pressure(delta)
        process_formation_arrangement_cleanup()
        process_formation_maintenance(delta)
        process_fighting_retreat()
        process_traps(delta)
        if placing_building and is_instance_valid(building_ghost):update_building_ghost()
        for training_team in [0,1]:
                var remaining:float=float(team_worker_training_remaining.get(training_team,0.0))
                if remaining>0.0:
                        remaining=max(0.0,remaining-delta)
                        team_worker_training_remaining[training_team]=remaining
                        if is_instance_valid(recruit_worker_button):
                                recruit_worker_button.text="Training: %ds" % ceili(remaining)
                        if remaining<=0.0:
                                complete_worker_training(training_team)
        watchtower_alert_cooldown=max(0.0,watchtower_alert_cooldown-delta)
        for motivation_team in [0,1]:
                if motivation_time_remaining_for(motivation_team)<=0.0:continue
                var center_exists:=false
                for building in team_buildings(motivation_team):
                        if is_instance_valid(building) and building.health>0 and building.team==motivation_team and building.building_type=="Motivation Center" and building.is_complete:
                                center_exists=true
                                break
                if center_exists:
                        motivation_time_by_team[motivation_team]=max(0.0,motivation_time_remaining_for(motivation_team)-delta)
                else:
                        stop_motivation_effect(motivation_team)
                update_motivation_center_display()
        # M10: muster countdown in simulation time (see the field comment).
        if enemy_muster_pending:
                enemy_muster_timer-=delta
                if enemy_muster_timer<=0.0:
                        enemy_muster_pending=false
                        launch_enemy_wave()
        if enemy_attack_active:
                monitor_enemy_attack()
        # FIX 3/4: wall batches are per-team - prune, stall monitoring and
        # worker assignment run for EACH team's own batch under that team's
        # tactical context, so one team's construction can never consume the
        # other team's idle workers.
        for team in [0,1]:
                var stored_batch:Variant=_wall_batch_by_team.get(team,null)
                if stored_batch==null or (stored_batch as Array).is_empty():continue
                _set_tactical_team(team)
                prune_wall_batch()
                if not wall_build_batch.is_empty():
                        monitor_wall_batch_stalled_workers(delta)
                        wall_batch_workers=wall_batch_workers.filter(func(w):return is_instance_valid(w) and w.health>0 and w.team==team and w.soldier_data==null)
                        if wall_batch_workers.is_empty():
                                assign_wall_batch_worker()
        _set_tactical_team(local_player_team)
        units=units.filter(func(u): return is_instance_valid(u) and u.health>0)
        refresh_frame_caches()
        process_pathfinding_queue()
        buildings=buildings.filter(func(b): return is_instance_valid(b) and b.health>0)
        enemy_buildings=enemy_buildings.filter(func(b): return is_instance_valid(b) and b.health>0)
        selected=selected.filter(func(u): return is_instance_valid(u) and u.health>0)
        active_shield_units=active_shield_units.filter(func(u): return is_instance_valid(u) and u.health>0)
        refresh_shield_wall_button()
        refresh_shielded_advance_button()
        refresh_volley_focus_button()
        refresh_defend_zone_button()
        refresh_protect_building_button()
        refresh_fighting_retreat_button()
        refresh_siege_escort_button()
        refresh_siege_tower_buttons()
        refresh_formations_panel()
        if enemy_enabled:
                if enemy_worker_training_remaining>0.0:
                        enemy_worker_training_remaining-=delta
                        if enemy_worker_training_remaining<=0.0:
                                enemy_complete_worker_training()
                enemy_ai_timer += delta
                if enemy_ai_timer >= 2.0:
                        enemy_ai_timer = 0.0
                        enemy_ai_step()
                enemy_attack_timer += delta
                if enemy_attack_timer >= enemy_attack_cooldown:
                        enemy_attack_timer = 0.0
                        enemy_attack_level = min(enemy_attack_level + 1, 5)
                        enemy_attack_cooldown = EnemyAIScript.attack_cooldown_for(enemy_attack_level,enemy_difficulty)
                        if not enemy_attack_active:
                                begin_enemy_attack()
        income_timer+=delta
        if income_timer>=5.0:
                income_timer=0.0
                # A5: storage-full watchdog - workers keep hauling into a full depot
                # (watched for the locally controlled team's stock).
                var local_stock:Dictionary=team_resources(local_player_team)
                var local_stored:=0
                for amount in local_stock.values():local_stored+=int(amount)
                if team_storage_capacity(local_player_team)>0 and local_stored>=team_storage_capacity(local_player_team):
                        alert_center.push(I18NScript.tf("alert_storage_full",[]),grid_to_screen(Vector2i(11,11)),Color(0.95,0.8,0.3),"storage_full",20.0,sim_time)
                for owner_team in [0,1]:
                        for b in team_buildings(owner_team):
                                if not is_instance_valid(b) or not b.is_complete:continue
                                if b.building_type=="Farm":
                                        deliver_resource("food",int(round(10.0*(1.3 if b.building_upgrade_level>=2 else 1.0))),owner_team)
                                elif b.building_type=="Lumber Mill" and b.has_active_production_worker():
                                        deliver_resource("wood",get_worker_production_amount(b),owner_team)
                                elif b.building_type=="Quarry" and b.has_active_production_worker():
                                        deliver_resource("stone",get_worker_production_amount(b),owner_team)
                                elif b.building_type=="Gold Mine" and b.has_active_production_worker():
                                        deliver_resource("gold",get_worker_production_amount(b),owner_team)
                                elif b.building_type=="Mill" and b.has_active_production_worker():
                                        deliver_resource("food",get_worker_production_amount(b),owner_team)
                update_status()
        var motion:=Vector2.ZERO
        if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT): motion.x+=1
        if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT): motion.x-=1
        if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP): motion.y+=1
        if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN): motion.y-=1
        if motion!=Vector2.ZERO:
                camera_offset+=motion.normalized()*520.0*delta
                update_view()
        # Host authority: replicate the world to the client (10 Hz snapshots
        # + reliable spawn/despawn/economy events) - no-op without a session.
        if mp!=null:
                mp.call("mp_server_tick",delta)

# ============================================================
# Multiplayer foundation integration (see the state block near the top and
# scripts/net/net_session.gd). OFFLINE SAFETY: every function below either
# early-returns when no session is attached or is only called from a session
# path, so the classic PvE flow is byte-identical without a session.
# ============================================================

# --- session attachment ---
func mp_setup_session()->void:
        var session_path:String=mp_session_path_override
        if session_path=="":session_path=NetGlobalsScript.client_session_path
        var session:=get_node_or_null(session_path)
        if session==null or not session.has_method("attach_game"):return
        mp_session_node=session
        if not session.session_role_changed.is_connected(_mp_on_session_role_changed):
                session.session_role_changed.connect(_mp_on_session_role_changed)
        if not session.session_terminated.is_connected(_mp_on_session_terminated):
                session.session_terminated.connect(_mp_on_session_terminated)
        mp_attach_session(session)

func mp_attach_session(session:Node)->void:
        if session.call("attach_game",self):
                mp=session
                mp_client_world=bool(session.call("is_client_role"))
                mp_session_team=int(session.call("session_team_for_local"))
                mp_configure_match()
        else:
                mp=null
                mp_client_world=false

func _mp_on_session_role_changed(_role:int)->void:
        # Host: the registry gains its client mid-session; client: the local
        # instance joins after boot. Either way, (re)try the attachment.
        if mp_session_node!=null and is_instance_valid(mp_session_node):
                mp_attach_session(mp_session_node)
        # A client world that booted while the handshake was still running
        # notifies the host as soon as the session reaches the config stage.
        if mp_client_world and mp!=null and is_instance_valid(mp) and mp.call("awaiting_client_world"):
                mp.call("notify_client_world_ready")

func _mp_on_session_terminated(reason:String)->void:
        # The peer left mid-session: freeze the local world and show why.
        game_paused=true
        get_tree().paused=true
        mp_client_world=false
        if is_instance_valid(help_label):help_label.text=reason

func mp_configure_match()->void:
        # A PvP session is two humans: the AI driver is detached from both
        # teams through the EXISTING controller layer (PvE keeps its defaults;
        # the AI stays fully available offline).
        set_team_controller(0,TEAM_CONTROLLER_HUMAN)
        set_team_controller(1,TEAM_CONTROLLER_HUMAN)
        local_player_team=mp_session_team
        _update_tactic_own_teams()
        if mp_client_world and fog!=null:
                fog.compute_team=1
                fog.perspective_team=1
        update_status()

func open_lan_menu()->void:
        var session:=get_node_or_null(NetGlobalsScript.client_session_path)
        if session==null or not session.has_method("build_lan_menu"):return
        session.call("build_lan_menu",hud)

# --- match start (host / client) ---
# FIX 1: equal starting conditions for a symmetrical PvP match. The classic
# PvE boot is deliberately asymmetric (Team 0: Town Center + 8 workers;
# Team 1: Town Center + Barracks + Farm + 4 workers) and must stay untouched.
# A LAN match instead mirrors Team 1's richer template onto Team 0 and tops
# Team 1 up to the same worker count, so both players start with exactly the
# same buildings, worker count, resources, population and caps.
const PVP_START_WORKERS:=8
const PVP_MIRROR_AXIS:=39
var mp_pvp_start_applied:=false

func mp_mirror_cell(cell:Vector2i)->Vector2i:
        return Vector2i(PVP_MIRROR_AXIS-cell.x,PVP_MIRROR_AXIS-cell.y)

func mp_equalize_pvp_start()->void:
        if mp_pvp_start_applied:return
        mp_pvp_start_applied=true
        # 1) Mirror Team 1's non-TC starting buildings onto Team 0. Both teams
        #    already own exactly one Town Center - nothing is duplicated.
        for structure in enemy_buildings.duplicate():
                if not is_instance_valid(structure) or structure.health<=0:continue
                var kind:=str(structure.building_type)
                if kind=="Town Center":continue
                if kind in ["Barracks","Farm"]:
                        var twin:Node2D=create_team_building(kind,grid_to_screen(mp_mirror_cell(world_to_grid(structure.position))),0,true)
                        buildings.append(twin)
        # 2) Top Team 1 up to the same worker count at cells mirrored from
        #    Team 0's worker rows (population follows the spawn).
        var team1_workers:=0
        for unit in units:
                if is_instance_valid(unit) and unit.team==1 and unit.soldier_data==null:team1_workers+=1
        for i in range(team1_workers,PVP_START_WORKERS):
                var worker:Node2D=UnitScene.instantiate()
                add_child(worker)
                worker.set_team(1)
                worker.position=grid_to_screen(mp_mirror_cell(Vector2i(12+i%4,12+i/4)))
                units.append(worker)
                team_add_population(1,1)
        decision_log.append({"t":0.0,"type":"pvp_start","workers":PVP_START_WORKERS,"layout":"mirrored"})
        refresh_blocked_cell_cache()

func mp_host_start_match()->void:
        if is_instance_valid(start_menu_panel):start_menu_panel.queue_free();start_menu_panel=null
        apply_match_seed(mp.call("match_seed_value"))
        daynight_enabled=mp.call("match_daynight_value")
        mp_equalize_pvp_start()
        game_paused=false
        get_tree().paused=false
        if is_instance_valid(pause_toggle_button):pause_toggle_button.text=I18NScript.t("pause")
        decision_log.append({"t":0.0,"type":"start","seed":match_seed,"difficulty":enemy_difficulty,"archetype":enemy_archetype,"daynight":daynight_enabled,"mode":"lan_host"})
        play_audio("click")

func mp_client_start_match()->void:
        if is_instance_valid(start_menu_panel):start_menu_panel.queue_free();start_menu_panel=null
        if mp!=null:mp.call("close_lan_menu")
        # The client does NOT run apply_match_seed: world objects (resources,
        # landmarks, buildings, units) are replicated by the host; spawning
        # them locally would duplicate every replica.
        match_seed=mp.call("match_seed_value")
        daynight_enabled=mp.call("match_daynight_value")
        refresh_blocked_cell_cache()
        game_paused=false
        get_tree().paused=false
        decision_log.append({"t":0.0,"type":"start","seed":match_seed,"daynight":daynight_enabled,"mode":"lan_client"})

# --- client replica loop ---
func mp_client_step(delta:float)->void:
        sim_time+=delta
        mp_client_economy_clock-=delta
        if mp_client_economy_clock<=0.0:
                mp_client_economy_clock=0.5
                update_status()
        # FIX 9: presentation systems the old early-return skipped. Day/night
        # (tint + client fog vision multiplier), the power bar and alerts are
        # HUD/presentation only - they mutate nothing the host owns, but
        # without them the client screen froze at daylight while the host
        # played through the night.
        process_daynight(delta)
        power_bar_clock-=delta
        if power_bar_clock<=0.0:
                power_bar_clock=0.5
                update_power_bar()
        alert_center.process(sim_time)
        if placing_building and is_instance_valid(building_ghost):update_building_ghost()
        var motion:=Vector2.ZERO
        if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT): motion.x+=1
        if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT): motion.x-=1
        if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP): motion.y+=1
        if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN): motion.y-=1
        if motion!=Vector2.ZERO:
                camera_offset+=motion.normalized()*520.0*delta
                update_view()

# --- client request layer ---
# Entry gates call this FIRST: on a client it encodes the request (plus the
# net ids of the locally selected units) and returns true so the caller
# skips the authoritative path. Offline/host callers get false and proceed
# exactly as before.
func mp_client_command(op:String,params:Dictionary)->bool:
        if not mp_client_world:return false
        var ids:Array=[]
        if op in ["order","resource_order","stop","patrol","defend","protect","volley","hold","shield_wall","formation","garrison","assign_builders"]:
                for unit in selected:
                        if is_instance_valid(unit):ids.append(mp_entity_id(unit))
        if mp==null or not is_instance_valid(mp) or not bool(mp.call("client_send_command",op,params,ids)):
                mp_show_operation_result(mp_operation_result(false,"Command unavailable: waiting for the host."))
        return true

func mp_order_params(target_pos:Vector2)->Dictionary:
        return {"pos":target_pos}

func mp_entity_id(entity:Node)->int:
        return int(entity.get("net_id")) if is_instance_valid(entity) else -1

func mp_operation_result(ok:bool,message:String)->Dictionary:
        return {"ok":ok,"msg":message}

func mp_show_operation_result(result:Dictionary)->void:
        if is_instance_valid(help_label):help_label.text=str(result.msg)
        if is_instance_valid(motivation_status_label):motivation_status_label.text=str(result.msg)
        if result.ok:update_motivation_center_display()

func mp_valid_building(building:Node2D,team:int,kind:String="")->bool:
        if team not in [0,1] or not is_instance_valid(building) or building.is_queued_for_deletion():return false
        if not "building_type" in building:return false
        return building.team==team and building.health>0 and building.is_complete and (kind=="" or building.building_type==kind)

func mp_valid_position(value:Variant)->bool:
        return value is Vector2 and value.is_finite() and is_position_inside_map(value)

const MP_PHASE1_OPS: Array[String] = ["general","resource_order","market","blacksmith","blacksmith_path","motivation","recall_workers","healing_release","set_rally","clear_rally"]

# Explicit entity/team executors never borrow host selection or targeting state.
func mp_execute_phase1_command(team:int,op:String,params:Dictionary,ids:Array)->Dictionary:
        if mp_client_world:return mp_operation_result(false,"Client cannot execute authoritative commands.")
        var saved_tactical:=_tactical_team
        var saved_input:=mp_capture_local_input(team)
        _set_tactical_team(team)
        var result:=_mp_execute_phase1_for_team(team,op,params,ids)
        mp_restore_local_input(saved_input)
        _set_tactical_team(saved_tactical)
        return result

func _mp_execute_phase1_for_team(team:int,op:String,params:Dictionary,ids:Array)->Dictionary:
        var structure:Node2D=null
        var building_key:="hall" if op=="general" else "center" if op=="healing_release" else "building"
        if op!="resource_order":
                structure=mp_resolve_building_by_id(mp_int_param(params,building_key,-1))
                if not mp_valid_building(structure,team):return mp_operation_result(false,"Building unavailable or not owned.")
        match op:
                "general":
                        if typeof(params.get("general_id"))!=TYPE_STRING:return mp_operation_result(false,"Invalid general ID.")
                        return recruit_general_for_team(params.general_id,structure,team)
                "market":
                        if typeof(params.get("sell"))!=TYPE_STRING or typeof(params.get("buy"))!=TYPE_STRING or typeof(params.get("amount"))!=TYPE_INT:return mp_operation_result(false,"Invalid transaction parameters.")
                        return market_exchange_for_team(team,params.sell,params.buy,params.amount,structure)
                "blacksmith":
                        if typeof(params.get("key"))!=TYPE_STRING:return mp_operation_result(false,"Invalid upgrade key.")
                        return purchase_blacksmith_for_team(team,structure,params.key)
                "blacksmith_path":
                        if typeof(params.get("path"))!=TYPE_STRING:return mp_operation_result(false,"Invalid specialization.")
                        return select_blacksmith_path_for_team(team,structure,params.path)
                "motivation":return motivate_for_team(team,structure)
                "recall_workers":return recall_workers_for_team(team,structure)
                "healing_release":return release_healing_for_team(team,structure)
                "set_rally","clear_rally":
                        if op=="set_rally" and not mp_valid_position(params.get("pos")):return mp_operation_result(false,"Invalid rally position.")
                        return set_rally_for_team(team,structure,params.pos if op=="set_rally" else Vector2.ZERO,op=="clear_rally")
                "resource_order":
                        var resource:Node2D=mp.call("resolve_resource",mp_int_param(params,"resource",-1))
                        var owned:Array=mp.call("resolve_ownership",ids,team)
                        if resource==null or owned.is_empty() or owned.size()!=ids.size():return mp_operation_result(false,"Invalid resource or unit selection.")
                        for unit in owned:
                                if unit.sheltered or unit.shelter_pending:return mp_operation_result(false,"Sheltered units cannot be ordered.")
                        return issue_resource_order_for_units(resource,owned,team)
        return mp_operation_result(false,"Unknown operation.")

func issue_resource_order_for_units(resource:Node2D,ordered:Array,team:int)->Dictionary:
        if mp_client_world or not is_instance_valid(resource) or resource.amount<=0:return mp_operation_result(false,"Resource unavailable.")
        var workers:=0
        var soldiers:=0
        for unit in ordered:
                if not is_instance_valid(unit) or unit.team!=team or unit.health<=0:continue
                if unit.soldier_data==null:
                        unit.harvest_target(resource)
                        workers+=1
                else:
                        var direction:Vector2=(unit.position-resource.position).normalized()
                        if direction.length()<0.1:direction=Vector2(1,0)
                        unit.move_to(resource.position+direction*48.0,false)
                        soldiers+=1
        var message:="Workers gathering; soldiers moving to resource." if workers>0 and soldiers>0 else "Workers assigned to gather %s" % resource.resource_type if workers>0 else "Soldiers moving to resource — no gathering." if soldiers>0 else "No eligible player units selected."
        return mp_operation_result(workers+soldiers>0,message)

# --- host: remote command validation + execution ---
func mp_execute_remote_command(sender_peer:int,cmd:Dictionary)->bool:
        if mp_client_world or mp==null or not is_instance_valid(mp):return false
        # The acting team ALWAYS comes from the server-side registry; nothing
        # in the payload can change it.
        var team_variant:Variant=mp.call("registry_team_for_peer",sender_peer)
        if typeof(team_variant)!=TYPE_INT or team_variant not in [0,1]:return false
        var team:=int(team_variant)
        if typeof(cmd.get("op"))!=TYPE_STRING or not cmd.get("params",{}) is Dictionary or not cmd.get("units",[]) is Array:
                mp.call("send_help_feedback",sender_peer,"Command rejected: malformed request.")
                return false
        var op:=str(cmd.get("op",""))
        var params_raw:Variant=cmd.get("params",{})
        var params:Dictionary=params_raw if params_raw is Dictionary else {}
        var ids_raw:Variant=cmd.get("units",[])
        var ids:Array=ids_raw if ids_raw is Array else []
        var pos_value:Variant=params.get("pos",Vector2.ZERO)
        var pos:Vector2=pos_value if pos_value is Vector2 else Vector2.ZERO
        var validated:Array=mp.call("resolve_ownership",ids,team)
        if validated.size()!=ids.size() or ids.size()>1024:
                mp.call("send_help_feedback",sender_peer,"Command rejected: invalid unit selection.")
                return false
        if op in MP_PHASE1_OPS:
                var result:=mp_execute_phase1_command(team,op,params,ids)
                mp.call("send_help_feedback",sender_peer,str(result.msg) if result.ok else "Command rejected: "+str(result.msg))
                return bool(result.ok)
        if (op in ["order","defend","volley","place"] or (op=="formation" and params.get("kind")=="shielded_advance")) and not mp_valid_position(params.get("pos")):
                mp.call("send_help_feedback",sender_peer,"Command rejected: invalid position.")
                return false
        if op=="order":
                for unit in validated:
                        if unit.sheltered or unit.shelter_pending:
                                mp.call("send_help_feedback",sender_peer,"Command rejected: sheltered unit.")
                                return false
        var text_before:="" if not is_instance_valid(help_label) else help_label.text
        var ok:=false
        # FIX 9: accepted area commands carry an overlay echo back to the
        # issuing client (pure presentation - see mp_apply_tactical_echo).
        var tactical_echo:Dictionary={}
        match op:
                "order":
                        ok=not ids.is_empty() and mp_begin_command_context(team,ids)
                        if ok:
                                ok=attack_or_move(pos)
                                mp_end_command_context()
                "stop":
                        ok=not ids.is_empty() and mp_begin_command_context(team,ids)
                        if ok:
                                mp_command_stop_selected()
                                mp_end_command_context()
                "patrol":
                        ok=mp_begin_command_context(team,ids)
                        if ok:
                                var a_value:Variant=params.get("a",Vector2.ZERO)
                                var b_value:Variant=params.get("b",Vector2.ZERO)
                                var patrol_a:Vector2=a_value if a_value is Vector2 else Vector2.ZERO
                                var patrol_b:Vector2=b_value if b_value is Vector2 else Vector2.ZERO
                                issue_patrol_route(patrol_a,patrol_b)
                                mp_end_command_context()
                                tactical_echo={"kind":"patrol","a":patrol_a,"b":patrol_b}
                "defend":
                        ok=mp_begin_command_context(team,ids)
                        if ok:
                                issue_defend_zone(pos)
                                mp_end_command_context()
                                tactical_echo={"kind":"defend","pos":pos}
                "protect":
                        var structure:=mp_resolve_building_by_id(mp_int_param(params,"building",-1))
                        if structure!=null and structure.team==team:
                                ok=mp_begin_command_context(team,ids,structure)
                                if ok:
                                        issue_protect_building(structure)
                                        mp_end_command_context()
                                        tactical_echo={"kind":"protect","pos":structure.position,"half":protect_building_half_extent(structure)}
                "volley":
                        ok=mp_begin_command_context(team,ids)
                        if ok:
                                issue_volley_focus(pos)
                                mp_end_command_context()
                                tactical_echo={"kind":"volley","pos":pos,"radius":VOLLEY_FOCUS_RADIUS}
                "hold":
                        ok=mp_begin_command_context(team,ids)
                        if ok:
                                toggle_selected_hold()
                                mp_end_command_context()
                "shield_wall":
                        ok=mp_begin_command_context(team,ids)
                        if ok:
                                toggle_selected_shield_wall()
                                mp_end_command_context()
                "formation":
                        ok=mp_begin_command_context(team,ids)
                        if ok:
                                mp_run_formation_op(str(params.get("kind","")),pos)
                                mp_end_command_context()
                "place":
                        ok=mp_run_place_op(team,params,pos)
                "wall":
                        ok=mp_run_wall_op(team,params)
                "train_worker":
                        ok=mp_begin_command_context(team,[])
                        if ok:
                                start_worker_training(team)
                                mp_end_command_context()
                "recruit":
                        ok=mp_begin_command_context(team,[])
                        if ok:
                                mp_run_recruit_op(str(params.get("unit","")),team)
                                mp_end_command_context()
                "rally":
                        var general:=mp_resolve_unit_by_id(mp_int_param(params,"unit",-1))
                        if general!=null and general.team==team and general.is_general:
                                ok=mp_begin_command_context(team,[])
                                if ok:
                                        activate_general_rally(general)
                                        mp_end_command_context()
                "upgrade_tc","upgrade_building","fortify","demolish","cancel_construction":
                        var structure:=mp_resolve_building_by_id(mp_int_param(params,"building",-1))
                        if structure!=null and structure.team==team:
                                ok=mp_begin_command_context(team,[],structure)
                                if ok:
                                        match op:
                                                "upgrade_tc":upgrade_selected_town_center()
                                                "upgrade_building":upgrade_selected_building()
                                                "fortify":fortify_selected_keep(structure)
                                                "demolish":demolish_selected_building()
                                                "cancel_construction":cancel_selected_construction()
                                        mp_end_command_context()
                "auto_attack":
                        ok=true
                        team_auto_attack[team]=bool(params.get("enabled",true))
                "garrison":
                        var keep:=mp_resolve_building_by_id(mp_int_param(params,"keep",-1))
                        if keep!=null and keep.team==team:
                                ok=mp_begin_command_context(team,ids,keep)
                                if ok:
                                        garrison_selected_units(keep)
                                        mp_end_command_context()
                "release_keep":
                        var keep:=mp_resolve_building_by_id(mp_int_param(params,"keep",-1))
                        if keep!=null and keep.team==team:
                                ok=true
                                release_keep_units(keep)
                "healing_recall":
                        var center:=mp_resolve_building_by_id(mp_int_param(params,"center",-1))
                        if center!=null and center.team==team:
                                ok=true
                                recall_injured_to_center(center)
                "gate_mode":
                        var gate:=mp_resolve_building_by_id(mp_int_param(params,"building",-1))
                        if gate!=null and gate.team==team:
                                ok=true
                                set_gate_mode_from_panel(gate,str(params.get("mode","open")))
                "assign_worker":
                        var worker:=mp_resolve_unit_by_id(mp_int_param(params,"worker",-1))
                        if worker!=null and worker.team==team:
                                ok=true
                                assign_worker_to_resource_production(worker,str(params.get("resource","food")))
                "assign_builders":
                        # FIX 6: the request validates BOTH sides. The construction
                        # / upgrade target must belong to the sender's registry
                        # team, must still be a live unfinished site or an active
                        # upgrade, and every builder must be the sender's own
                        # eligible worker. Invalid requests change no state and
                        # consume no resources.
                        var site:=mp_resolve_building_by_id(mp_int_param(params,"site",-1))
                        if site!=null and site.team==team and is_instance_valid(site) and site.health>0:
                                var upgrading_site:bool=bool(site.is_upgrading)
                                var open_site:bool=not bool(site.is_complete) and construction_sites.has(site)
                                if upgrading_site or open_site:
                                        var any_builder:=false
                                        for id_variant in ids:
                                                var builder:=mp_resolve_unit_by_id(int(id_variant))
                                                if builder==null or not is_instance_valid(builder) or builder.team!=team:continue
                                                if builder.soldier_data!=null or builder.health<=0:continue
                                                if upgrading_site:
                                                        if builder.upgrade_target(site):any_builder=true
                                                elif open_site:
                                                        builder.build_target(site)
                                                        any_builder=true
                                        ok=any_builder
                # FINAL VERIFICATION (Area A/F): the building-panel mutations
                # that previously mutated the LOCAL replica now run through the
                # host: wall->gate conversion, bridge raise/extend, wall
                # attachment purchase and boiling-oil pour. The host validates
                # ownership, completion and costs; invalid requests change
                # nothing and cost nothing.
                "convert_gate":
                        var convert_wall:=mp_resolve_building_by_id(mp_int_param(params,"building",-1))
                        if convert_wall!=null and convert_wall.team==team and str(convert_wall.building_type)=="Wall" \
                                        and bool(convert_wall.is_complete) and not bool(convert_wall.get("is_gate")):
                                ok=bool(convert_wall.call("convert_to_gate"))
                "bridge_toggle":
                        var bridge_node:=mp_resolve_building_by_id(mp_int_param(params,"building",-1))
                        if bridge_node!=null and bridge_node.team==team and str(bridge_node.building_type)=="Bridge" and bool(bridge_node.is_complete):
                                bridge_node.call("set_bridge_extended",not bool(bridge_node.get("bridge_extended")))
                                ok=true
                "wall_attachment":
                        var attach_wall:=mp_resolve_building_by_id(mp_int_param(params,"building",-1))
                        if attach_wall!=null and attach_wall.team==team:
                                ok=_install_wall_attachment_for_team(team,attach_wall,str(params.get("kind","")))
                "pour_oil":
                        var oil_wall:=mp_resolve_building_by_id(mp_int_param(params,"building",-1))
                        if oil_wall!=null and oil_wall.team==team and str(oil_wall.get("wall_attachment"))=="boiling_oil":
                                ok=bool(oil_wall.call("pour_oil"))
                _:
                        ok=false
        var text_after:="" if not is_instance_valid(help_label) else help_label.text
        if ok and not tactical_echo.is_empty():
                mp.call("send_tactical_echo",tactical_echo)
        if not ok:
                mp.call("send_help_feedback",sender_peer,"Command rejected: the request failed validation.")
        elif text_after!="" and text_after!=text_before:
                mp.call("send_help_feedback",sender_peer,text_after)
        return ok

# Swaps the shared gameplay context to the remote player's validated set for
# the duration of ONE synchronous command, then restores the host player's.
func mp_begin_command_context(team:int,unit_ids:Array,building:Node2D=null)->bool:
        var validated:Array=mp.call("resolve_ownership",unit_ids,team)
        if validated.is_empty() and not unit_ids.is_empty():return false
        mp_saved_local_team=local_player_team
        mp_saved_selected=selected.duplicate()
        mp_saved_selected_building=selected_building
        mp_saved_rally_building=rally_setting_building
        mp_saved_tactical_team=_tactical_team
        mp_saved_input_state=mp_capture_local_input(team)
        rally_setting_building=null
        local_player_team=team
        # FIX 3: the remote command runs under the sender's registry team, so
        # every tactical state write inside this scope lands in that team's
        # per-team storage and can never overwrite the host player's state.
        _set_tactical_team(team)
        selected.clear()
        for unit in validated:selected.append(unit)
        selected_building=building
        return true

func mp_end_command_context()->void:
        local_player_team=mp_saved_local_team
        _set_tactical_team(mp_saved_tactical_team)
        selected.clear()
        for unit in mp_saved_selected:selected.append(unit)
        selected_building=mp_saved_selected_building
        rally_setting_building=mp_saved_rally_building
        mp_restore_local_input(mp_saved_input_state)
        _set_tactical_team(mp_saved_tactical_team)

# Unit manual-order hooks can update input overlays synchronously. Preserve
# the host's pending input while a remote resource/move command invokes them.
const MP_LOCAL_INPUT_FIELDS: Array[String] = ["volley_focus_target_mode","volley_focus_visible","volley_focus_center",
        "defend_zone_target_mode","defend_zone_visible","defend_zone_center","protect_target_mode","protect_zone_visible",
        "protect_zone_center","protect_zone_half","protect_zone_building_half","patrol_target_mode","patrol_point_a",
        "patrol_point_a_set","pincer_area_target_mode","pincer_area_visible","pincer_area_center","shielded_advance_target_mode"]

func mp_capture_local_input(team:int)->Dictionary:
        var state:Dictionary={}
        if team!=local_player_team:
                for field in MP_LOCAL_INPUT_FIELDS:state[field]=get(field)
        return state

func mp_restore_local_input(state:Dictionary)->void:
        var changed:=false
        for field in state:
                if get(field)!=state[field]:changed=true
                set(field,state[field])
        if changed:
                update_volley_focus_overlay()
                update_defend_zone_overlay()
                update_protect_zone_overlay()
                update_patrol_route_overlay()

func mp_command_stop_selected()->void:
        # Stop = drop orders, hold nothing, stay in place (host-side helper
        # reusing unit primitives; no duplicated movement system).
        for unit in selected:
                if not is_instance_valid(unit):continue
                unit.target=null
                unit.harvest_target_node=null
                unit.storage_target=null
                unit.build_target_site=null
                unit.upgrade_target_building=null
                unit.hold_position=false
                unit.route=PackedVector2Array()
                unit.path_pending=false
                unit.moving=false
                unit.move_to(unit.position,false)

func mp_run_formation_op(kind:String,pos:Vector2)->void:
        match kind:
                "phalanx":activate_unbreakable_phalanx()
                "fighting_retreat":activate_fighting_retreat()
                "siege_escort":activate_siege_escort()
                "shielded_advance":issue_shielded_advance(pos)
                "shielded_advance_off":disable_shielded_advance()
                "pincer_flank":toggle_pincer_flank()

func mp_run_place_op(team:int,params:Dictionary,pos:Vector2)->bool:
        var building_type:=str(params.get("building",""))
        if not building_cost.has(building_type):return false
        if not is_position_inside_map(pos):return false
        if not is_placement_spot_valid(building_type,pos):return false
        var cost:Dictionary=building_cost[building_type]
        var stock:Dictionary=team_resources(team)
        for key in cost:
                if int(stock.get(key,0))<int(cost[key]):return false
        pending_building=building_type
        pending_building_team=team
        # place_building() gates on placing_building (the local UI flow sets
        # it); the remote path asserts the same gate and clears it after, so
        # the host HUD state stays consistent.
        placing_building=true
        place_building(pos)
        var ok:=not placing_building
        if placing_building:
                placing_building=false
                preview_initialized=false
        return ok

func mp_run_wall_op(team:int,params:Dictionary)->bool:
        # FIX 3/4: the remote wall op is NOT wrapped in a command context (it
        # runs without swapping selection), so it establishes its own tactical
        # context: preview validation, batch creation and worker assignment
        # all execute as the requesting team and are restored afterwards.
        var saved_tactical:=_tactical_team
        _set_tactical_team(team)
        var ok:=_mp_run_wall_op_for_team(team,params)
        _set_tactical_team(saved_tactical)
        return ok

func _mp_run_wall_op_for_team(team:int,params:Dictionary)->bool:
        var start_value:Variant=params.get("start",Vector2.ZERO)
        var end_value:Variant=params.get("end",Vector2.ZERO)
        var start:Vector2=start_value if start_value is Vector2 else Vector2.ZERO
        var end:Vector2=end_value if end_value is Vector2 else Vector2.ZERO
        if not is_position_inside_map(start) or not is_position_inside_map(end):return false
        wall_preview_mode=true
        wall_preview_has_start=true
        wall_preview_start_pos=start
        wall_preview_end_pos=end
        wall_preview_start_snapped=false
        wall_preview_end_snapped=false
        pending_building_team=team
        confirm_wall_preview()
        var ok:=wall_build_batch.size()>0
        wall_preview_mode=false
        wall_preview_has_start=false
        return ok

func mp_run_recruit_op(unit_id:String,team:int)->void:
        match unit_id:
                "light_infantry":recruit_soldier()
                "archer":recruit_archer()
                "cavalry":recruit_cavalry()
                "light_cavalry":recruit_light_cavalry()
                "heavy_cavalry":recruit_heavy_cavalry()
                "heavy_infantry":recruit_heavy_infantry()
                "catapult":recruit_catapult()
                "battering_ram":recruit_battering_ram()
                "siege_tower":recruit_siege_tower()
                "scout":recruit_scout()
                "spearman":recruit_spearman()
                "large_shield_bearer":recruit_large_shield_bearer()
                "crossbowman":recruit_crossbowman()
                "medic":
                        var center:Node2D=find_production_building("Healing Center",true,team)
                        if center!=null:recruit_medic(center)
                        else:help_label.text="Build and complete a Healing Center first"

func mp_run_general_op(team:int,params:Dictionary)->bool:
        return bool(mp_execute_phase1_command(team,"general",params,[]).ok)

# --- id resolution helpers (host, one lookup per id) ---
func mp_resolve_unit_by_id(id:int)->Node2D:
        if mp==null or id<0:return null
        return mp.call("resolve_unit",id)

func mp_resolve_building_by_id(id:int)->Node2D:
        if mp==null or id<0:return null
        return mp.call("resolve_building",id)

func mp_int_param(params:Dictionary,key:String,default:int)->int:
        var value:Variant=params.get(key,default)
        return value if typeof(value)==TYPE_INT else default

# --- client: replication application ---
func mp_apply_event(event:Dictionary)->void:
        if not mp_client_world:return
        match str(event.get("t","")):
                "spawn_u":mp_spawn_unit_replica(event)
                "spawn_b":mp_spawn_building_replica(event)
                "spawn_l":mp_spawn_landmark_replica(event)
                "spawn_r":mp_spawn_resource_replica(event)
                "despawn":mp_despawn_replica(mp_int_param(event,"id",-1),bool(event.get("dead",false)))
                "eco":mp_apply_economy_event(event)
                "tact":mp_apply_tactical_echo(event)
                "command_result":mp_last_command_result=event.duplicate()
                "help":
                        if is_instance_valid(help_label):help_label.text=str(event.get("msg",""))
                "end":end_match(mp_invert_result(str(event.get("host_result",""))))

func mp_apply_state(payload:Dictionary)->void:
        if not mp_client_world:return
        if payload.has("eco"):
                mp_apply_economy_event(payload)
                return
        for row_variant in payload.get("u",[]):
                var row:Array=row_variant if row_variant is Array else []
                if row.size()<4:continue
                var unit:Node=mp_net_nodes.get(int(row[0]))
                if unit!=null and is_instance_valid(unit) and unit.has_method("net_apply_state"):
                        # FIX 7: snapshots carry the authoritative presentation
                        # flags (shelter/shield wall/hold) after the position.
                        if row.size()>=5:
                                unit.call("net_apply_state",Vector2(float(row[1]),float(row[2])),int(row[3]),int(row[4]))
                        else:
                                unit.call("net_apply_state",Vector2(float(row[1]),float(row[2])),int(row[3]))
                        if row.size()>=6:unit.set("shelter_tc",mp_net_nodes.get(int(row[5])))
        for row_variant in payload.get("b",[]):
                var row:Array=row_variant if row_variant is Array else []
                if row.size()<5:continue
                var structure:Node=mp_net_nodes.get(int(row[0]))
                if structure!=null and is_instance_valid(structure):
                        structure.set("health",int(row[1]))
                        structure.set("is_complete",int(row[2])==1)
                        structure.set("building_upgrade_level",int(row[3]))
                        structure.set("is_upgrading",int(row[4])==1)
                        # FIX 7: extended columns - both progress bars, TC level,
                        # gate open state and keep fortification stay identical
                        # on both devices.
                        if row.size()>=10:
                                structure.set("construction_progress",float(int(row[5])))
                                structure.set("upgrade_progress",float(int(row[6])))
                                var tc_level:=int(row[7])
                                if int(structure.get("town_center_level"))!=tc_level and structure.has_method("net_apply_town_center_level"):
                                        structure.call("net_apply_town_center_level",tc_level)
                                structure.set("gate_is_open",int(row[8])==1)
                                structure.set("keep_fortified",int(row[9])==1)
                                if structure.has_method("update_gate_visual"):structure.call("update_gate_visual")
                        # FINAL VERIFICATION (Area A): columns 10-13 replicate
                        # state that CHANGES AFTER the initial spawn event:
                        # wall->gate conversion, gate mode, bridge extension
                        # and the wall attachment. Without them a converted
                        # wall, re-moded gate, raised bridge or fitted weapon
                        # stayed stale on the client forever.
                        if row.size()>=14:
                                var gate_mode_codes:=["automatic","open","closed"]
                                var attachment_codes:=["","arrow_slit","ballista","walkway","boiling_oil"]
                                var is_gate_now:=int(row[10])==1
                                if is_gate_now and not bool(structure.get("is_gate")):
                                        structure.set("is_gate",true)
                                var gate_mode_value:=str(gate_mode_codes[clampi(int(row[11]),0,2)])
                                if str(structure.get("gate_mode"))!=gate_mode_value:
                                        structure.set("gate_mode",gate_mode_value)
                                if structure.has_method("set_bridge_extended"):
                                        structure.call("set_bridge_extended",int(row[12])==1)
                                var attachment_kind:=str(attachment_codes[clampi(int(row[13]),0,4)])
                                if attachment_kind!="" and str(structure.get("wall_attachment"))!=attachment_kind and structure.has_method("set_wall_attachment"):
                                        structure.call("set_wall_attachment",attachment_kind)
                                if structure.has_method("update_gate_visual"):structure.call("update_gate_visual")
                        if structure.has_method("update_health_bar"):structure.call("update_health_bar")
                        if structure.has_method("update_construction_display"):structure.call("update_construction_display")
                        if structure.has_method("update_upgrade_display"):structure.call("update_upgrade_display")
                        if row.size()>=17:
                                mp_apply_rally_state(structure,bool(row[14]),row[15])
                                structure.set_meta("workers_recalled",bool(row[16]))
        for row_variant in payload.get("l",[]):
                var row:Array=row_variant if row_variant is Array else []
                if row.size()<4:continue
                var landmark:Node=mp_net_nodes.get(int(row[0]))
                if landmark!=null and is_instance_valid(landmark):
                        landmark.set("team",int(row[1]))
                        landmark.set("capture_progress",float(row[2]))
                        landmark.set("health",int(row[3]))
                        if landmark.has_method("refresh_color"):landmark.call("refresh_color")
        for row_variant in payload.get("r",[]):
                var row:Array=row_variant if row_variant is Array else []
                if row.size()<2:continue
                var node:Node=mp_net_nodes.get(int(row[0]))
                if node!=null and is_instance_valid(node) and node.has_method("net_apply_amount"):
                        node.call("net_apply_amount",int(row[1]))

func mp_apply_economy_event(event:Dictionary)->void:
        var eco_raw:Variant=event.get("eco",{})
        var eco:Dictionary=eco_raw if eco_raw is Dictionary else {}
        var previous_stock:=enemy_resources.duplicate()
        var roster_changed:=enemy_population!=mp_int_param(event,"pop",enemy_population) or enemy_population_cap!=mp_int_param(event,"cap",enemy_population_cap)
        enemy_resources={"wood":int(eco.get("wood",0)),"food":int(eco.get("food",0)),"gold":int(eco.get("gold",0)),"stone":int(eco.get("stone",0))}
        enemy_population=mp_int_param(event,"pop",enemy_population)
        enemy_population_cap=mp_int_param(event,"cap",enemy_population_cap)
        enemy_storage_capacity=mp_int_param(event,"store",enemy_storage_capacity)
        var smith_changed:=false
        if event.has("generals"):
                var previous:Dictionary=enemy_general_manager.snapshot_states()
                enemy_general_manager.apply_replica_states(event.generals)
                roster_changed=roster_changed or previous!=enemy_general_manager.snapshot_states()
        if event.has("blacksmith_path"):
                var path:String=str(event.blacksmith_path)
                if enemy_blacksmith_path=="" and path in ["attack","defense"]:
                        enemy_blacksmith_path=path
                        smith_changed=true
                for key in BLACKSMITH_KEYS:
                        var tier:=clampi(int(event.get("blacksmith_tiers",{}).get(key,0)),0,2)
                        if tier>int(enemy_blacksmith_upgrades.get(key,0)):
                                enemy_blacksmith_upgrades[key]=tier
                                smith_changed=true
                if smith_changed:
                        for unit in units:
                                if is_instance_valid(unit) and unit.team==1 and unit.soldier_data!=null:
                                        apply_blacksmith_bonuses(unit,str(BLACKSMITH_GROUP_BY_UNIT.get(unit.soldier_data.unit_id,"")))
        motivation_time_by_team[1]=float(event.get("motivation_time",motivation_time_remaining_for(1)))
        motivation_multiplier_by_team[1]=float(event.get("motivation_multiplier",motivation_multiplier_for(1)))
        update_status()
        update_motivation_center_display()
        # Refresh only the issuing player's open view after accepted state arrives.
        if is_instance_valid(building_action_panel) and is_instance_valid(selected_building):
                if selected_building.building_type=="Blacksmith" and (smith_changed or previous_stock!=enemy_resources):refresh_blacksmith_window()
                elif selected_building.building_type=="Generals Hall" and roster_changed:
                        close_building_action_window()
                        open_building_action_window()
        if is_instance_valid(recall_workers_button) and is_instance_valid(selected_building) and selected_building.building_type=="Town Center":
                recall_workers_button.text="Release Workers" if workers_recalled else "Recall Workers"

func mp_apply_rally_state(structure:Node2D,has_rally:bool,point:Vector2)->void:
        if has_rally and (not structure.has_rally or structure.rally_point!=point):structure.set_rally_point(point)
        elif not has_rally and structure.has_rally:structure.clear_rally_point()
        structure.rally_point=point

# FIX 9: the host accepted the client's area command and echoes the overlay
# parameters back. This is PURE PRESENTATION - the client draws the same
# overlay the host HUD shows but holds NO local tactical state, so it can
# never simulate or alter the authoritative command.
func mp_apply_tactical_echo(event:Dictionary)->void:
        if not mp_client_world:return
        var kind:=str(event.get("kind",""))
        var pos_value:Variant=event.get("pos",Vector2.ZERO)
        var pos:Vector2=pos_value if pos_value is Vector2 else Vector2.ZERO
        match kind:
                "patrol":
                        if not is_instance_valid(patrol_route_overlay):return
                        var a_value:Variant=event.get("a",Vector2.ZERO)
                        var b_value:Variant=event.get("b",Vector2.ZERO)
                        var a:Vector2=a_value if a_value is Vector2 else Vector2.ZERO
                        var b:Vector2=b_value if b_value is Vector2 else Vector2.ZERO
                        patrol_route_overlay.call("show_route",a,b,
                                        UnitScript.patrol_arc_polyline(a,b,0),
                                        UnitScript.patrol_arc_polyline(a,b,1))
                "defend":
                        if is_instance_valid(defend_zone_overlay):
                                defend_zone_overlay.call("show_square",pos,DEFEND_ZONE_HALF)
                "protect":
                        if is_instance_valid(protect_zone_overlay):
                                protect_zone_overlay.call("show_square",pos,float(event.get("half",0.0)))
                "volley":
                        if is_instance_valid(volley_focus_overlay):
                                volley_focus_overlay.call("show_area",pos,float(event.get("radius",VOLLEY_FOCUS_RADIUS)))

func mp_spawn_unit_replica(event:Dictionary)->void:
        var id:=mp_int_param(event,"id",-1)
        if id<0 or mp_net_nodes.has(id):return
        var replica:Node2D=UnitScene.instantiate()
        var team:=mp_int_param(event,"team",0)
        replica.set_team(team)
        var kind:=str(event.get("kind","worker"))
        if kind=="general":
                var pool=team_general_manager(team)
                var general_id:=str(event.get("general",""))
                var data:Resource=pool.call("get_general",general_id)
                if data!=null:replica.call("apply_general_data",data)
                pool.apply_replica_states({general_id:GeneralManagerScript.STATE_RECRUITED})
        elif kind!="worker":
                var soldier:Resource=mp_soldier_data_for(kind)
                if soldier!=null:replica.call("apply_soldier_data",soldier)
        add_child(replica)
        replica.call("net_apply_spawn",event)
        replica.shelter_tc=mp_net_nodes.get(mp_int_param(event,"shelter",-1))
        replica.set("net_id",id)
        units.append(replica)
        mp_net_nodes[id]=replica
        if replica.soldier_data!=null:
                apply_blacksmith_bonuses(replica,str(BLACKSMITH_GROUP_BY_UNIT.get(replica.soldier_data.unit_id,"")))

func mp_spawn_building_replica(event:Dictionary)->void:
        var id:=mp_int_param(event,"id",-1)
        if id<0 or mp_net_nodes.has(id):return
        var pos_value:Variant=event.get("pos",Vector2.ZERO)
        var pos:Vector2=pos_value if pos_value is Vector2 else Vector2.ZERO
        var team:=mp_int_param(event,"team",0)
        var structure:Node2D=create_team_building(str(event.get("type","")),pos,team,bool(event.get("complete",true)))
        structure.set("net_id",id)
        structure.health=mp_int_param(event,"hp",structure.max_health)
        structure.building_upgrade_level=mp_int_param(event,"level",1)
        mp_apply_rally_state(structure,bool(event.get("has_rally",false)),event.get("rally_point",Vector2.ZERO))
        structure.set_meta("workers_recalled",bool(event.get("recalled",false)))
        # FIX 7: apply the FULL spawn descriptor (static + initial dynamic
        # properties) so the replica starts identical to the host building:
        # TC level visuals, gate type/state, keep fortification, bridge mode,
        # wall attachment weapon and both progress bars.
        structure.set("construction_progress",float(event.get("cprogress",0.0)))
        structure.set("upgrade_progress",float(event.get("uprogress",0.0)))
        var tc_level:=mp_int_param(event,"tc_level",1)
        if tc_level!=int(structure.get("town_center_level")) and structure.has_method("net_apply_town_center_level"):
                structure.call("net_apply_town_center_level",tc_level)
        var is_gate:bool=bool(event.get("is_gate",false))
        if is_gate and not bool(structure.get("is_gate")):
                structure.set("is_gate",true)
                structure.set("gate_mode",str(event.get("gate_mode","automatic")))
        structure.set("gate_is_open",bool(event.get("gate_open",false)))
        structure.set("keep_fortified",bool(event.get("fortified",false)))
        if structure.get("bridge_extended")!=null and str(structure.building_type)=="Bridge":
                structure.call("set_bridge_extended",bool(event.get("bridge_extended",true)))
        var attachment:=str(event.get("attachment",""))
        if attachment!="" and str(structure.get("wall_attachment"))=="":
                structure.call("set_wall_attachment",attachment)
        if structure.has_method("update_gate_visual"):structure.call("update_gate_visual")
        team_buildings(team).append(structure)
        if structure.has_method("update_health_bar"):structure.call("update_health_bar")
        if structure.has_method("update_construction_display"):structure.call("update_construction_display")
        if structure.has_method("update_upgrade_display"):structure.call("update_upgrade_display")
        mp_net_nodes[id]=structure

func mp_spawn_landmark_replica(event:Dictionary)->void:
        var id:=mp_int_param(event,"id",-1)
        if id<0 or mp_net_nodes.has(id):return
        var node:Node2D=Node2D.new()
        node.set_script(LandmarkScript)
        add_child(node)
        node.call("setup",str(event.get("kind","Shrine")),-1)
        var pos_value:Variant=event.get("pos",Vector2.ZERO)
        node.position=pos_value if pos_value is Vector2 else Vector2.ZERO
        node.z_index=2
        node.set("net_id",id)
        landmarks.append(node)
        mp_net_nodes[id]=node

func mp_spawn_resource_replica(event:Dictionary)->void:
        var id:=mp_int_param(event,"id",-1)
        if id<0 or mp_net_nodes.has(id):return
        var node:Node2D=Node2D.new()
        node.set_script(ResourceNodeScript)
        node.resource_type=str(event.get("type","wood"))
        node.amount=mp_int_param(event,"amount",0)
        var pos_value:Variant=event.get("pos",Vector2.ZERO)
        node.position=pos_value if pos_value is Vector2 else Vector2.ZERO
        add_child(node)
        resource_nodes.append(node)
        node.set("net_id",id)
        mp_net_nodes[id]=node

func mp_despawn_replica(id:int,dead:bool=false)->void:
        if id<0 or not mp_net_nodes.has(id):return
        var node:Node=mp_net_nodes.get(id)
        if node!=null and is_instance_valid(node):
                if dead and units.has(node) and node.is_general and node.general_data!=null:
                        team_general_manager(node.team).apply_replica_states({node.general_data.general_id:GeneralManagerScript.STATE_DEAD})
                units.erase(node)
                buildings.erase(node)
                enemy_buildings.erase(node)
                landmarks.erase(node)
                resource_nodes.erase(node)
                selected.erase(node)
                node.queue_free()
        mp_net_nodes.erase(id)

func mp_invert_result(result:String)->String:
        if result=="victory":return "defeat"
        if result=="defeat":return "victory"
        return result

func mp_soldier_data_for(unit_id:String)->Resource:
        match unit_id:
                "light_infantry":return LIGHT_INFANTRY_DATA
                "archer":return ARCHER_DATA
                "cavalry":return CAVALRY_DATA
                "light_cavalry":return LIGHT_CAVALRY_DATA
                "heavy_cavalry":return HEAVY_CAVALRY_DATA
                "heavy_infantry":return HEAVY_INFANTRY_DATA
                "catapult":return CATAPULT_DATA
                "battering_ram":return BATTERING_RAM_DATA
                "siege_tower":return SIEGE_TOWER_DATA
                "scout":return SCOUT_DATA
                "spearman":return SPEARMAN_DATA
                "crossbowman":return CROSSBOWMAN_DATA
                "large_shield_bearer":return LARGE_SHIELD_BEARER_DATA
                "medic":return MEDIC_DATA
        return null

# Replication descriptors for a unit (host side): kind drives the client's
# replica construction (worker / unit_id / general + its definition id).
func mp_unit_kind_for(unit:Node2D)->String:
        if unit.is_general and unit.general_data!=null:return "general"
        if unit.soldier_data==null:return "worker"
        return str(unit.soldier_data.unit_id)

func mp_general_id_for(unit:Node2D)->String:
        if unit.is_general and unit.general_data!=null:return str(unit.general_data.general_id)
        return ""

func create_enemy_base() -> void:
        # Visible enemy settlement on the opposite side of the map, built with the same rules as the player's.
        create_enemy_building("Town Center", grid_to_screen(Vector2i(28, 28)))
        create_enemy_building("Barracks", grid_to_screen(Vector2i(26, 28)))
        create_enemy_building("Farm", grid_to_screen(Vector2i(28, 30)))

func create_enemy_building(building_name:String, pos:Vector2, complete:bool=true) -> Node2D:
        var structure:=create_team_building(building_name,pos,1,complete)
        enemy_buildings.append(structure)
        if structure.is_trap():structure.update_trap_visibility()
        return structure

var enemy_ai:=EnemyAIScript.new()

func enemy_ai_step() -> void:
        if not enemy_enabled:return
        enemy_ai.step(self)
        update_status()

func enemy_has_barracks() -> bool:
        for b in enemy_buildings:
                if b.building_type=="Barracks": return true
        return false

func begin_enemy_attack() -> void:
        if not enemy_enabled:return
        var squad:Array[Node2D]=[]
        for u in units:
                if is_instance_valid(u) and u.team==1 and u.health>0 and u.soldier_data!=null:
                        # Medics heal the defenders at home and scouts do not fight: neither joins a wave
                        # (the player's own auto-attack excludes the same unit IDs).
                        if u.soldier_data.unit_id in ["medic","scout"]:continue
                        # B1 companion (phase 13): the general commands from the rear.
                        # A commander has attack_range 0 and detection_range 0, so inside
                        # a wave it can neither fight nor retreat-detect - it just camps
                        # mid-map and holds the retreat threshold open for everyone.
                        if u.is_general:continue
                        squad.append(u)
        var required:int=EnemyAIScript.squad_size_for(enemy_attack_level,enemy_difficulty)
        if squad.size()<required: return
        # The AI loads its siege tower with infantry before marching (mirror of the player's Load button).
        var tower:Node2D=null
        for u in squad:
                if is_instance_valid(u) and u.soldier_data.unit_id=="siege_tower":
                        tower=u
                        break
        if tower!=null:
                var boarded:=load_enemy_soldiers_into_siege_tower(tower)
                if boarded>0:
                        # Passengers ride inside the tower: they leave the visible squad.
                        for passenger in tower.transported_units:
                                if is_instance_valid(passenger):squad.erase(passenger)
        enemy_attack_group=squad
        enemy_attack_active=true
        enemy_attack_losses=0
        # Muster at the enemy barracks before advancing as a group.
        var muster=grid_to_screen(Vector2i(26,28))
        for i in range(squad.size()): squad[i].move_to(muster+Vector2((i%3)*22,(i/3)*20))
        if tower!=null and is_instance_valid(tower):tower.move_to(muster)
        # M10: sim-time muster countdown instead of a real-time await, so the
        # wave no longer advances while the game is paused (or jumps with
        # time_scale).
        enemy_wave_tower=tower
        enemy_muster_pending=true
        enemy_muster_timer=3.0

func launch_enemy_wave() -> void:
        if not is_inside_tree() or not enemy_attack_active: return
        stat_waves+=1
        # D5: the decision log lives in memory and is persisted at match end
        # (end_match) - a file write per wave/tactic made the 10x-accelerated
        # soak wall-clock bound.
        decision_log.append({"t":snappedf(sim_time,0.1),"type":"wave","level":enemy_attack_level,"size":enemy_attack_group.size()})
        alert_center.push(I18NScript.t("alert_wave"),grid_to_screen(Vector2i(26,28)),Color(1.0,0.45,0.2),"wave",10.0,sim_time)
        var tower:Node2D=enemy_wave_tower if is_instance_valid(enemy_wave_tower) else null
        var target_structure:Node2D=EnemyAIScript.pick_attack_target(self)
        enemy_wave_target=target_structure
        if target_structure!=null:
                # Shield bearers and ranged units advance together in a Shielded Advance formation first.
                var advance_core:Array=enemy_orders.begin_wave(self,enemy_attack_group,target_structure)
                # B5 (phase 13): the wave marches in ranks instead of a loose blob.
                # Melee (and siege engines) keep their building attack order; RANGED
                # units march in support ranks behind the melee line - their auto-
                # acquire (same branch the player side has) pulls them into the fight
                # the moment something enters detection, so the formation dissolves
                # into combat naturally instead of ignoring the target.
                for soldier in enemy_attack_group:
                        if advance_core.has(soldier):continue
                        if is_instance_valid(soldier) and soldier.health>0:
                                soldier.attack_target(target_structure)
                if tower!=null and is_instance_valid(tower) and tower.health>0:
                        tower.attack_target(target_structure)
        else:
                enemy_wave_target=null
                var fallback=grid_to_screen(Vector2i(12,12))
                for i in range(enemy_attack_group.size()):
                        var soldier=enemy_attack_group[i]
                        if is_instance_valid(soldier) and soldier.health>0: soldier.move_to(fallback+Vector2((i%3)*24,(i/3)*24))
                if tower!=null and is_instance_valid(tower) and tower.health>0:
                        tower.move_to(fallback)

func monitor_enemy_attack() -> void:
        if not enemy_enabled:return
        # Marching siege towers drop their infantry behind the player's wall once they get close.
        # Path orders are refreshed twice a second, not every frame.
        enemy_tower_order_cooldown-=get_process_delta_time()
        if enemy_tower_order_cooldown<=0.0:
                enemy_tower_order_cooldown=0.5
                # B5 discipline (phase 13): when the wave's target building has
                # fallen, the surviving wave DISENGAGES HOME instead of camping
                # mid-map or chaining endlessly into the player's territory.
                # Camping starved the seed-1337 player bot (workers held in
                # permanent shelter), and endless chaining crushed it outright.
                # A wave that finishes its job goes home and becomes the pool of
                # the next wave - classic RTS wave behaviour.
                if enemy_wave_target==null or not is_instance_valid(enemy_wave_target) or enemy_wave_target.health<=0:
                        var disengage:=grid_to_screen(Vector2i(26,28))
                        for i in range(enemy_attack_group.size()):
                                var soldier:Node2D=enemy_attack_group[i]
                                if is_instance_valid(soldier) and soldier.health>0:
                                        soldier.move_to(disengage+Vector2(float(i%3)*20.0,float(i/3)*20.0),false)
                        enemy_attack_active=false
                        enemy_attack_group.clear()
                        enemy_wave_target=null
                        return
                # While the target still stands, a soldier that lost its personal
                # goal (target reassigned, chase dropped) returns to the wave plan.
                for soldier in enemy_attack_group:
                        if not is_instance_valid(soldier) or soldier.health<=0 or soldier.soldier_data==null:continue
                        if soldier.is_general:continue
                        var has_goal:bool=soldier.target!=null or soldier.moving or soldier.build_target_site!=null or soldier.sheltered
                        if not has_goal and enemy_wave_target!=null and is_instance_valid(enemy_wave_target):
                                soldier.attack_target(enemy_wave_target)
                for soldier in enemy_attack_group:
                        if not is_instance_valid(soldier) or soldier.health<=0 or soldier.soldier_data==null:continue
                        if soldier.soldier_data.unit_id!="siege_tower":continue
                        if is_instance_valid(enemy_wave_target) and enemy_wave_target.health>0:
                                soldier.destination=enemy_wave_target.position
                                soldier.set_route(enemy_wave_target.position)
                                enemy_siege_tower_unload_step(soldier,enemy_wave_target.position)
        var living:=0
        for soldier in enemy_attack_group:
                if is_instance_valid(soldier) and soldier.health>0: living+=1
        var initial=enemy_attack_group.size()
        if initial>0 and living<=initial/2:
                # Retreat the surviving attack force to its base.
                var retreat=grid_to_screen(Vector2i(26,28))
                for i in range(enemy_attack_group.size()):
                        var soldier=enemy_attack_group[i]
                        if is_instance_valid(soldier) and soldier.health>0: soldier.move_to(retreat+Vector2((i%3)*20,(i/3)*20))
                enemy_attack_active=false
                enemy_attack_group.clear()
                return
        if living==0:
                enemy_attack_active=false
                enemy_attack_group.clear()

func request_path(unit:Node2D,to_pos:Vector2)->void:
        if not pathfinding_queue.has(unit):
                pathfinding_queue.append(unit)
        unit.pending_path_destination=to_pos

func gate_state_changed(_gate:Node2D)->void:
        blocked_cell_cache.clear()
        blocked_cell_cache_frame=-1

func prepare_gate_for_move(unit:Node2D,_to_pos:Vector2)->void:
        if is_instance_valid(unit):
                unit.planned_gate=null

func process_pathfinding_queue()->void:
        var count=min(pathfinding_budget,pathfinding_queue.size())
        for i in range(count):
                var unit=pathfinding_queue.pop_front()
                if is_instance_valid(unit):
                        unit.execute_pending_path()

func calculate_wall_cells(start_cell:Vector2i,end_cell:Vector2i)->Array[Vector2i]:
        # Snap the tapped endpoint to the closest of four straight screen-space grid directions.
        # Candidate directions are evaluated by their perpendicular screen-space error.
        var directions:Array[Vector2i]=[Vector2i(1,0),Vector2i(0,1),Vector2i(1,1),Vector2i(1,-1)]
        var target_screen:=grid_to_screen(end_cell)-grid_to_screen(start_cell)
        var best_error:=INF
        var best_direction:=Vector2i(1,0)
        var best_steps:=0
        for direction in directions:
                var screen_step:=grid_to_screen(direction)
                var steps:=roundi(target_screen.dot(screen_step)/screen_step.length_squared())
                var projected_cell:=start_cell+direction*steps
                if projected_cell.x<0 or projected_cell.y<0 or projected_cell.x>=GRID.x or projected_cell.y>=GRID.y:
                        continue
                var projected_screen:=screen_step*steps
                var error:=target_screen.distance_squared_to(projected_screen)
                if error<best_error:
                        best_error=error
                        best_direction=direction
                        best_steps=steps
        var cells:Array[Vector2i]=[]
        cells.append(start_cell)
        if best_steps==0:return cells
        var signed_step:=1 if best_steps>0 else -1
        for i in range(absi(best_steps)):
                cells.append(cells[-1]+best_direction*signed_step)
        return cells

func world_to_grid(pos:Vector2)->Vector2i:
        var sx=pos.x/32.0
        var sy=pos.y/16.0
        return Vector2i(roundi((sx+sy)/2.0),roundi((sy-sx)/2.0))

var blocked_cell_cache:Dictionary={}
var blocked_cell_cache_frame:=-1
# Cells around revealed enemy traps: the player's units path around them (traps cannot hurt their owner).
var trap_danger_cache:Dictionary={}
# Revealed team-0 traps that team-1 movers must avoid (PvP prep; team 0's own
# danger cache stays the legacy trap_danger_cache).
var hostile_trap_danger_cache:Dictionary={}
const TRAP_AVOID_RADIUS:=40.0

func stamp_blocked_cells(center_pos:Vector2,radius:float,into=null)->void:
        var target_cells:Dictionary=blocked_cell_cache if into==null else into
        var center_cell:=world_to_grid(center_pos)
        for dx in range(-3,4):
                for dy in range(-3,4):
                        var cell:=center_cell+Vector2i(dx,dy)
                        if cell.x<0 or cell.y<0 or cell.x>=GRID.x or cell.y>=GRID.y:continue
                        if grid_to_screen(cell).distance_to(center_pos)<radius:
                                target_cells[cell]=true

func refresh_blocked_cell_cache()->void:
        # Rebuilt at most once per frame, only when pathfinding actually asks for it.
        var frame:=Engine.get_process_frames()
        if blocked_cell_cache_frame==frame:return
        blocked_cell_cache_frame=frame
        blocked_cell_cache.clear()
        trap_danger_cache.clear()
        hostile_trap_danger_cache.clear()
        for b in buildings+enemy_buildings:
                if is_instance_valid(b) and b.health>0 and b.is_trap() and b.trap_revealed:
                        # Team-relative danger caches: team 0 avoids revealed team-1
                        # traps, team 1 avoids revealed team-0 traps (PvP prep).
                        if b.team==1:stamp_blocked_cells(b.position,TRAP_AVOID_RADIUS,trap_danger_cache)
                        else:stamp_blocked_cells(b.position,TRAP_AVOID_RADIUS,hostile_trap_danger_cache)
        for b in buildings:
                if is_instance_valid(b) and b.health>0 and not b.is_passable():stamp_blocked_cells(b.position,42.0)
        for b in enemy_buildings:
                if is_instance_valid(b) and b.health>0 and not b.is_passable():stamp_blocked_cells(b.position,42.0)
        for t in tree_positions:
                stamp_blocked_cells(t,30.0)

func is_cell_blocked(cell:Vector2i,mover:Node2D)->bool:
        if cell.x<0 or cell.y<0 or cell.x>=GRID.x or cell.y>=GRID.y:return true
        refresh_blocked_cell_cache()
        if blocked_cell_cache.has(cell):return true
        if mover!=null:
                if mover.team==0 and trap_danger_cache.has(cell):return true
                if mover.team==1 and hostile_trap_danger_cache.has(cell):return true
        # Units are dynamic: do not bake their temporary positions into A* paths.
        # Soft separation and local steering are handled during movement instead.
        return false

func find_path_basic(start_pos:Vector2,end_pos:Vector2,mover:Node2D)->PackedVector2Array:
        var start=world_to_grid(start_pos)
        var finish=world_to_grid(end_pos)
        if start==finish:return PackedVector2Array([end_pos])
        # Keep the search local to a small rectangle around the order.
        var margin=8
        var min_x=max(0,min(start.x,finish.x)-margin)
        var max_x=min(GRID.x-1,max(start.x,finish.x)+margin)
        var min_y=max(0,min(start.y,finish.y)-margin)
        var max_y=min(GRID.y-1,max(start.y,finish.y)+margin)
        var open:Array[Vector2i]=[start]
        var closed:Dictionary={}
        var came_from:Dictionary={}
        var costs:Dictionary={start:0.0}
        var scores:Dictionary={start:float(start.distance_to(finish))}
        var visited=0
        while not open.is_empty() and visited<600:
                # Find the lowest score without repeatedly sorting the whole open list.
                var best_index=0
                var best_score=float(scores.get(open[0],INF))
                for oi in range(1,open.size()):
                        var candidate_score=float(scores.get(open[oi],INF))
                        if candidate_score<best_score:
                                best_score=candidate_score
                                best_index=oi
                var current=open.pop_at(best_index)
                if closed.has(current):continue
                closed[current]=true
                visited+=1
                if current==finish:break
                for delta in [Vector2i(1,0),Vector2i(-1,0),Vector2i(0,1),Vector2i(0,-1),Vector2i(1,1),Vector2i(1,-1),Vector2i(-1,1),Vector2i(-1,-1)]:
                        var next=current+delta
                        if next.x<min_x or next.x>max_x or next.y<min_y or next.y>max_y:continue
                        if closed.has(next):continue
                        if next!=finish and is_cell_blocked(next,mover):continue
                        var step=1.0 if abs(delta.x)+abs(delta.y)==1 else 1.4
                        var new_cost=costs[current]+step
                        if new_cost<costs.get(next,INF):
                                came_from[next]=current
                                costs[next]=new_cost
                                scores[next]=new_cost+float(next.distance_to(finish))
                                if not open.has(next):open.append(next)
        if not came_from.has(finish):
                # H3: keep the straight-line fallback on A* failure. A prior
                # attempt to return the "reachable frontier" instead starved
                # the whole worker economy: approach rings squeezed between two
                # buildings (e.g. the Barracks slot 96px from the Town Center)
                # have NO passable grid cells, so A* always fails there. The
                # direct line lets workers physically squeeze through the
                # soft-collision gap and complete construction; a frontier
                # point before the gap meant they never arrived and the
                # Barracks never finished (seed 1337: 0 recruits, soak FAIL).
                # The truly-stuck pocket cases (carriers grinding a walled
                # storage forever) are handled structurally in unit.gd instead:
                # the march watchdog drops the walk after 8s and the storage
                # cooldown keeps the worker idle long enough for the sanity
                # monitor's moving-streak counter to reset - no more endless
                # violations - and the AI re-tasks the worker afterwards.
                return PackedVector2Array([end_pos])
        var cells:Array[Vector2i]=[]
        var cell=finish
        while cell!=start:
                cells.push_front(cell)
                if not came_from.has(cell):break
                cell=came_from[cell]
        var points:=PackedVector2Array()
        for cell_point in cells:
                points.append(grid_to_screen(cell_point))
        points.append(end_pos)
        return points

func find_path(start_pos:Vector2,end_pos:Vector2,mover:Node2D,reserve_gate:bool=true)->PackedVector2Array:
        var base_route:=find_path_basic(start_pos,end_pos,mover)
        var base_clear:=is_route_clear(start_pos,base_route,mover)
        var best_route:=base_route if base_clear else PackedVector2Array()
        var best_gate:Node2D=null
        if not base_clear and mover!=null and mover.team in [0,1]:
                var gate_candidates:Array[Node2D]=[]
                for gate in team_buildings(mover.team):
                        if not is_instance_valid(gate) or not gate.is_gate or gate.team!=mover.team or gate.health<=0 or not gate.is_complete or gate.gate_mode=="closed":
                                continue
                        var start_local:Vector2=(start_pos-gate.position).rotated(-gate.rotation)
                        var end_local:Vector2=(end_pos-gate.position).rotated(-gate.rotation)
                        if absf(start_local.y)<8.0 or absf(end_local.y)<8.0 or start_local.y*end_local.y>=0.0:
                                continue
                        gate_candidates.append(gate)
                # Geographic selection: nearest gate to the unit first, independent of route length.
                gate_candidates.sort_custom(func(a:Node2D,b:Node2D)->bool:
                        return start_pos.distance_squared_to(a.position)<start_pos.distance_squared_to(b.position)
                )
                for gate in gate_candidates:
                        var start_local:Vector2=(start_pos-gate.position).rotated(-gate.rotation)
                        var start_side:=signf(start_local.y)
                        var approach:Vector2=gate.to_global(Vector2(0.0,start_side*52.0))
                        var exit_point:Vector2=gate.to_global(Vector2(0.0,-start_side*52.0))
                        var was_open:bool=gate.gate_is_open
                        gate.gate_is_open=true
                        blocked_cell_cache.clear()
                        blocked_cell_cache_frame=-1
                        var approach_route:=find_path_basic(start_pos,approach,mover)
                        var exit_route:=find_path_basic(exit_point,end_pos,mover)
                        var candidate_clear:=is_route_clear(start_pos,approach_route,mover)
                        candidate_clear=candidate_clear and is_route_clear(approach,PackedVector2Array([exit_point]),mover)
                        candidate_clear=candidate_clear and is_route_clear(exit_point,exit_route,mover)
                        gate.gate_is_open=was_open
                        blocked_cell_cache.clear()
                        blocked_cell_cache_frame=-1
                        if candidate_clear:
                                best_route=PackedVector2Array()
                                for point in approach_route:
                                        best_route.append(point)
                                best_route.append(exit_point)
                                for point in exit_route:
                                        best_route.append(point)
                                best_gate=gate
                                break
        if reserve_gate and mover!=null and mover.team in [0,1]:
                if best_gate==null and base_clear:
                        best_gate=find_gate_crossed_by_route(start_pos,best_route,mover.team)
                if best_gate!=null:
                        mover.planned_gate=best_gate
                        if best_gate.gate_mode=="automatic":
                                best_gate.open_gate_for_auto_passage()
                else:
                        mover.planned_gate=null
        return best_route if not best_route.is_empty() else base_route

func is_route_clear(start_pos:Vector2,points:PackedVector2Array,mover:Node2D)->bool:
        if points.is_empty():
                return false
        var previous:=start_pos
        for waypoint in points:
                var segment_length:=previous.distance_to(waypoint)
                var sample_count:int=maxi(1,int(ceil(segment_length/12.0)))
                for sample_index in range(1,sample_count+1):
                        var sample_pos:=previous.lerp(waypoint,float(sample_index)/float(sample_count))
                        if is_route_point_blocked(sample_pos):
                                return false
                previous=waypoint
        return true

const TRENCH_RADIUS:=30.0
const TRENCH_SPEED_MULTIPLIER:=0.5
const TRENCH_DAMAGE_PER_SECOND:=4.0

# Returns {"slow":float,"harm_team":int}. A trench slows everyone; only enemies of its owner are hurt.
# A trench covered by an extended, completed Bridge has no effect.
func get_terrain_effect(pos:Vector2,unit_team:int)->Dictionary:
        var effect:={"slow":1.0,"harm":false}
        for trench in buildings+enemy_buildings:
                if not is_instance_valid(trench) or trench.health<=0 or trench.building_type!="Trench" or not trench.is_complete:continue
                if pos.distance_to(trench.position)>=TRENCH_RADIUS:continue
                var bridged:=false
                for bridge in buildings+enemy_buildings:
                        if is_instance_valid(bridge) and bridge.health>0 and bridge.building_type=="Bridge" and bridge.is_complete and bridge.bridge_extended and bridge.team==trench.team and pos.distance_to(bridge.position)<TRENCH_RADIUS+4.0:
                                bridged=true
                                break
                if bridged:continue
                effect["slow"]=TRENCH_SPEED_MULTIPLIER
                if trench.team!=unit_team:effect["harm"]=true
                return effect
        return effect

var trench_presence_frame:=-1
var trench_presence:=false

const SPIKE_TRAP_DAMAGE:=60
const PIT_TRAP_DAMAGE:=35
const PIT_TRAP_STUN:=3.0
const TRAP_TRIGGER_RADIUS:=24.0
const TRAP_DETECTION_TOWER_RANGE:=220.0
const TRAP_DETECTION_SCOUT_RANGE:=120.0
var trap_timer:=0.0

func process_traps(delta:float)->void:
        trap_timer-=delta
        if trap_timer>0.0:return
        trap_timer=0.1
        var traps:Array[Node2D]=[]
        for structure in buildings+enemy_buildings:
                if is_instance_valid(structure) and structure.health>0 and structure.is_trap():traps.append(structure)
        if traps.is_empty():return
        for trap in traps:
                # Traps of one team stay hidden until a tower or light scout of the
                # OTHER team comes close (symmetric for both teams).
                var was_revealed:bool=trap.trap_revealed
                var detector_team:int=hostile_team_of(trap.team)
                if trap.team!=detector_team and not trap.trap_revealed:
                        for detector in team_buildings(detector_team):
                                if is_instance_valid(detector) and detector.health>0 and detector.is_complete and detector.is_tower() and detector.building_type!="Keep" and trap.position.distance_to(detector.position)<=TRAP_DETECTION_TOWER_RANGE:
                                        trap.trap_revealed=true
                                        break
                        if not trap.trap_revealed:
                                for scout in units:
                                        if is_instance_valid(scout) and scout.team==detector_team and scout.health>0 and scout.soldier_data!=null and scout.soldier_data.unit_id in ["light_cavalry","scout"] and trap.position.distance_to(scout.position)<=(TRAP_DETECTION_SCOUT_RANGE*1.5 if scout.soldier_data.unit_id=="scout" else TRAP_DETECTION_SCOUT_RANGE):
                                                trap.trap_revealed=true
                                                break
                if trap.trap_revealed and not was_revealed:
                        replan_moving_player_units(detector_team)
                trap.update_trap_visibility()
                if not trap.is_complete:continue
                for victim in units:
                        if not is_instance_valid(victim) or victim.team==trap.team or victim.health<=0 or victim.sheltered:continue
                        if victim.position.distance_to(trap.position)>TRAP_TRIGGER_RADIUS:continue
                        victim.take_damage(SPIKE_TRAP_DAMAGE if trap.building_type=="Spike Trap" else PIT_TRAP_DAMAGE)
                        if trap.building_type=="Pit Trap" and victim.health>0:victim.stunned_timer=PIT_TRAP_STUN
                        help_label.text="Your %s caught an enemy!" % trap.building_type if trap.team==local_player_team else "A hidden %s caught your unit!" % trap.building_type
                        trap.take_damage(9999)
                        break

# A newly revealed trap changes safe routes: units already walking recompute their path.
func replan_moving_player_units(team:int=-1)->void:
        var owner_team:=local_player_team if team<0 else team
        blocked_cell_cache_frame=-1
        for unit in units:
                if is_instance_valid(unit) and unit.team==owner_team and unit.moving and unit.health>0:unit.set_route(unit.destination)

func has_trenches()->bool:
        var frame:=Engine.get_process_frames()
        if trench_presence_frame!=frame:
                trench_presence_frame=frame
                trench_presence=false
                for b in buildings+enemy_buildings:
                        if is_instance_valid(b) and b.building_type=="Trench":
                                trench_presence=true
                                break
        return trench_presence

func is_route_point_blocked(pos:Vector2)->bool:
        for structure in buildings:
                if is_instance_valid(structure) and structure.health>0 and not structure.is_passable() and pos.distance_to(structure.position)<34.0:
                        return true
        for structure in enemy_buildings:
                if is_instance_valid(structure) and structure.health>0 and not structure.is_passable() and pos.distance_to(structure.position)<34.0:
                        return true
        for tree_pos in tree_positions:
                if pos.distance_to(tree_pos)<26.0:
                        return true
        return false

func route_length(start_pos:Vector2,points:PackedVector2Array)->float:
        var total:=0.0
        var previous:=start_pos
        for waypoint in points:
                total+=previous.distance_to(waypoint)
                previous=waypoint
        return total

func find_gate_crossed_by_route(start_pos:Vector2,points:PackedVector2Array,gate_team:int=0)->Node2D:
        var previous:=start_pos
        for waypoint in points:
                for gate in team_buildings(gate_team):
                        if not is_instance_valid(gate) or not gate.is_gate or gate.team!=gate_team or gate.health<=0:
                                continue
                        var local_start:Vector2=(previous-gate.position).rotated(-gate.rotation)
                        var local_end:Vector2=(waypoint-gate.position).rotated(-gate.rotation)
                        if local_start.y*local_end.y>0.0 or absf(local_start.y-local_end.y)<0.001:
                                continue
                        var ratio:=clampf(-local_start.y/(local_end.y-local_start.y),0.0,1.0)
                        if absf(lerpf(local_start.x,local_end.x,ratio))<=43.0:
                                return gate
                previous=waypoint
        return null

func is_unit_position_blocked(pos:Vector2, mover:Node2D, attack_target:Node2D=null) -> bool:
        # Buildings block movement; the active target is exempt so units can approach it.
        for structure in buildings:
                if is_instance_valid(structure) and structure!=attack_target and structure.health>0 and not structure.is_passable() and pos.distance_to(structure.position)<34.0:
                        return true
        for structure in enemy_buildings:
                if is_instance_valid(structure) and structure!=attack_target and structure.health>0 and not structure.is_passable() and pos.distance_to(structure.position)<34.0:
                        return true
        # Trees are solid obstacles for movement.
        for tree_pos in tree_positions:
                if pos.distance_to(tree_pos)<26.0:
                        return true
        # Unit collisions are soft: only prevent near-exact overlap, so crowds can flow past each other.
        for other in units:
                if is_instance_valid(other) and other!=mover and other.health>0 and pos.distance_to(other.position)<12.0:
                        return true
        return false
# Motivation Center state is PER TEAM (declared once above with the HUD vars;
# each human-controlled team activates its own center from its own stock).
# Team 0 keeps the legacy single-team behavior.

func motivation_time_remaining_for(team:int)->float:
        return float(motivation_time_by_team.get(team,0.0))

func motivation_multiplier_for(team:int)->float:
        return float(motivation_multiplier_by_team.get(team,1.0))

func get_motivation_center(team:int=-1)->Node2D:
        var owner_team:=local_player_team if team<0 else team
        for building in team_buildings(owner_team):
                if is_instance_valid(building) and building.team==owner_team and building.health>0 and building.building_type=="Motivation Center" and building.is_complete:
                        return building
        return null

func get_motivation_gather_amount(base_amount:int,team:int=0)->int:
        if motivation_time_remaining_for(team)<=0.0:
                return base_amount
        return int(round(float(base_amount)*motivation_multiplier_for(team)))

func get_worker_production_amount(building:Node2D)->int:
        var amount:=10.0*(1.3 if building.building_upgrade_level>=2 else 1.0)
        if motivation_time_remaining_for(building.team)>0.0:
                amount*=motivation_multiplier_for(building.team)
        return int(round(amount))

func activate_motivation_effect(team:int=-1)->void:
        var center:=selected_building
        if mp_client_command("motivation",{"building":mp_entity_id(center)}):return
        var owner_team:=local_player_team if team<0 else team
        mp_show_operation_result(motivate_for_team(owner_team,center))

func motivate_for_team(owner_team:int,center:Node2D)->Dictionary:
        if mp_client_world or not mp_valid_building(center,owner_team,"Motivation Center"):
                return mp_operation_result(false,"Select a completed Motivation Center to activate.")
        if motivation_time_remaining_for(owner_team)>0.0:
                return mp_operation_result(false,"Motivation is already active.")
        var cost_gold:int=900 if center.building_upgrade_level>=2 else 500
        var cost_food:int=1000 if center.building_upgrade_level>=2 else 800
        var stock:Dictionary=team_resources(owner_team)
        if int(stock.get("gold",0))<cost_gold or int(stock.get("food",0))<cost_food:
                return mp_operation_result(false,"Not enough resources: need %d Gold and %d Food." % [cost_gold,cost_food])
        stock["gold"]=int(stock["gold"])-cost_gold;economy_ledger_spend(owner_team,"gold",cost_gold)
        stock["food"]=int(stock["food"])-cost_food;economy_ledger_spend(owner_team,"food",cost_food)
        motivation_time_by_team[owner_team]=MOTIVATION_DURATION_L2 if center.building_upgrade_level>=2 else MOTIVATION_DURATION_L1
        motivation_multiplier_by_team[owner_team]=1.25 if center.building_upgrade_level>=2 else 1.15
        update_status()
        return mp_operation_result(true,"Motivation activated.")

func stop_motivation_effect(team:int=-1)->void:
        var owner_team:=local_player_team if team<0 else team
        motivation_time_by_team[owner_team]=0.0
        motivation_multiplier_by_team[owner_team]=1.0
        update_motivation_center_display()

func update_motivation_center_display()->void:
        if not is_instance_valid(motivation_panel):
                return
        var center:=get_motivation_center()
        var owner_team:int=center.team if center!=null else local_player_team
        if center==null:
                motivation_status_label.text="Motivation Center unavailable."
                motivation_activate_button.disabled=true
                if is_instance_valid(motivation_upgrade_button):motivation_upgrade_button.visible=false
                return
        if is_instance_valid(motivation_upgrade_button):
                motivation_upgrade_button.visible=center.building_upgrade_level<2 and not center.is_upgrading and find_town_center_level(owner_team)>=2
        if motivation_time_remaining_for(owner_team)>0.0:
                var seconds_left:=ceili(motivation_time_remaining_for(owner_team))
                motivation_status_label.text="ACTIVE — %02d:%02d remaining | +%d%% worker production" % [int(seconds_left/60),seconds_left%60,25 if center.building_upgrade_level>=2 else 15]
                motivation_activate_button.text="Active"
                motivation_activate_button.disabled=true
        else:
                motivation_status_label.text="Inactive — activation costs %d Gold and %d Food." % [900 if center.building_upgrade_level>=2 else 500,1000 if center.building_upgrade_level>=2 else 800]
                motivation_activate_button.text="Activate"
                motivation_activate_button.disabled=false

func open_healing_center_window()->void:
        if is_instance_valid(building_action_panel) or not is_instance_valid(selected_building):return
        var center:=selected_building
        building_action_panel=PanelContainer.new()
        building_action_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
        building_action_panel.position=Vector2(-190,-155)
        building_action_panel.size=Vector2(380,390)
        building_action_panel.custom_minimum_size=Vector2(380,390)
        building_action_panel.z_index=200
        building_action_panel.add_theme_stylebox_override("panel",make_panel_style())
        hud.add_child(building_action_panel)
        var v:=VBoxContainer.new();v.add_theme_constant_override("separation",8);building_action_panel.add_child(v)
        var title:=Label.new();title.text="HEALING CENTER — LEVEL %d" % center.building_upgrade_level;title.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER;v.add_child(title)
        var upgrade:=Button.new();upgrade.text="Upgrade to Level 2 — 120 Wood, 80 Gold, 60 Stone";upgrade.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        upgrade.visible=center.is_complete and not center.is_upgrading and center.building_upgrade_level<2 and find_town_center_level()>=2
        upgrade.pressed.connect(func():close_building_action_window();upgrade_selected_building())
        v.add_child(upgrade)
        if center.building_upgrade_level>=2:
                var medic_button:=Button.new();medic_button.text="Recruit Medic — 50 Food, 40 Gold";medic_button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
                medic_button.pressed.connect(func():recruit_medic(center))
                v.add_child(medic_button)
        var recall:=Button.new();recall.text="Recall Injured Soldiers";recall.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        recall.pressed.connect(func():recall_injured_to_center(center));v.add_child(recall)
        var release:=Button.new();release.text="Release Soldiers";release.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        release.pressed.connect(func():release_healing_center_units(center));v.add_child(release)
        var demolish:=Button.new();demolish.text="Demolish (15%)";demolish.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        demolish.pressed.connect(func():close_building_action_window();demolish_selected_building());v.add_child(demolish)
        var close_button:=Button.new();close_button.text="Close";close_button.pressed.connect(close_building_action_window);v.add_child(close_button)

func recall_injured_to_center(center:Node2D)->void:
        if mp_client_command("healing_recall",{"center":int(center.get("net_id")) if is_instance_valid(center) else -1}):return
        if not is_instance_valid(center) or not center.is_complete:return
        var recalled:=0
        for unit in units:
                if not is_instance_valid(unit) or unit.team!=center.team or unit.health<=0 or unit.soldier_data==null or unit.soldier_data.unit_id in ["catapult","battering_ram","siege_tower"] or unit.sheltered or unit.shelter_pending or unit.shelter_cooldown>0.0 or unit.health>=unit.max_health:continue
                if unit.position.distance_to(center.position)>180.0:continue
                unit.target=null;unit.harvest_target_node=null;unit.resume_harvest_node=null;unit.storage_target=null;unit.build_target_site=null;unit.upgrade_target_building=null
                unit.moving=false;unit.path_pending=false;unit.route=PackedVector2Array();unit.route_index=0
                unit.shelter_pending=true;unit.shelter_tc=center;unit.destination=center.position;unit.set_route(center.position);unit.moving=true
                recalled+=1
        help_label.text="Recall started for %d injured soldiers within range." % recalled if recalled>0 else "No injured soldiers within Healing Center range."

func pay_healing_cost(unit:Node2D,center:Node2D)->bool:
        if not is_instance_valid(unit) or not is_instance_valid(center) or center.building_type!="Healing Center":return false
        var owner_team:int=center.team
        var missing_ratio:=clampf(float(unit.max_health-unit.health)/float(maxi(1,unit.max_health)),0.0,1.0)
        var food_cost:=int(ceil(5.0*missing_ratio))
        var gold_cost:=int(ceil(3.0*missing_ratio))
        var stock:Dictionary=team_resources(owner_team)
        if int(stock.get("food",0))<food_cost or int(stock.get("gold",0))<gold_cost:
                help_label.text="Not enough resources to treat soldier: %d Food and %d Gold required." % [food_cost,gold_cost]
                return false
        stock["food"]=int(stock["food"])-food_cost;economy_ledger_spend(owner_team,"food",food_cost)
        stock["gold"]=int(stock["gold"])-gold_cost;economy_ledger_spend(owner_team,"gold",gold_cost)
        update_status()
        return true

func garrison_selected_units(keep:Node2D)->void:
        if mp_client_command("garrison",{"keep":int(keep.get("net_id")) if is_instance_valid(keep) else -1}):return
        if not is_instance_valid(keep) or keep.building_type!="Keep" or keep.team!=local_player_team or not keep.is_complete:return
        var occupied:=0
        for unit in units:
                if is_instance_valid(unit) and unit.team==keep.team and unit.shelter_tc==keep and (unit.sheltered or unit.shelter_pending):
                        occupied+=1
        var candidates:Array[Node2D]=[]
        for unit in selected:
                if not is_instance_valid(unit) or unit.team!=keep.team or unit.health<=0 or unit.sheltered or unit.shelter_pending or unit.soldier_data==null:
                        continue
                if unit.soldier_data.unit_id in ["catapult","battering_ram","siege_tower"]:continue
                if unit.position.distance_to(keep.position)>180.0:continue
                candidates.append(unit)
        var added_count:=0
        for unit in candidates:
                if occupied>=8:break
                unit.clear_production_assignment()
                unit.harvest_target_node=null
                unit.resume_harvest_node=null
                unit.storage_target=null
                unit.build_target_site=null
                if is_instance_valid(unit.upgrade_target_building):
                        unit.upgrade_target_building.unregister_upgrade_worker(unit)
                unit.upgrade_target_building=null
                unit.target=null
                unit.moving=false
                unit.path_pending=false
                unit.route=PackedVector2Array()
                unit.route_index=0
                unit.shelter_pending=true
                unit.shelter_tc=keep
                unit.visible=true
                unit.destination=keep.position
                unit.set_route(keep.position)
                unit.moving=true
                occupied+=1
                added_count+=1
        help_label.text="Garrisoned %d soldier(s). Capacity: %d/8." % [added_count,occupied] if added_count>0 else "Select eligible soldiers within 180 of Keep."
        update_status()

func release_keep_units(keep:Node2D)->void:
        if mp_client_command("release_keep",{"keep":int(keep.get("net_id")) if is_instance_valid(keep) else -1}):return
        if not is_instance_valid(keep) or keep.building_type!="Keep":return
        var released:=0
        for unit in units:
                if not is_instance_valid(unit) or unit.team!=keep.team or unit.shelter_tc!=keep or (not unit.sheltered and not unit.shelter_pending):continue
                unit.shelter_pending=false
                unit.shelter_tc=null
                unit.sheltered=false
                unit.visible=true
                var angle:=TAU*float(released)/8.0
                unit.position=keep.position+Vector2(cos(angle),sin(angle))*78.0
                unit.moving=false
                unit.path_pending=false
                unit.route=PackedVector2Array()
                unit.route_index=0
                unit.destination=unit.position
                unit.target=null
                unit.harvest_target_node=null
                unit.resume_harvest_node=null
                unit.storage_target=null
                unit.build_target_site=null
                unit.upgrade_target_building=null
                released+=1
        help_label.text="Released %d soldier(s) from Keep." % released if released>0 else "Keep is empty."
        update_status()

func release_healing_center_units(center:Node2D)->void:
        if mp_client_command("healing_release",{"center":mp_entity_id(center)}):return
        mp_show_operation_result(release_healing_for_team(local_player_team,center))

func release_healing_for_team(team:int,center:Node2D)->Dictionary:
        if mp_client_world or not mp_valid_building(center,team,"Healing Center"):return mp_operation_result(false,"Healing Center unavailable.")
        var released:=_release_healing_center_units(center)
        return mp_operation_result(released>0,"Released %d soldiers from Healing Center." % released if released>0 else "No soldiers inside Healing Center.")

# Internal cleanup also runs when a center dies; user commands require a live center.
func _release_healing_center_units(center:Node2D)->int:
        if mp_client_world or not is_instance_valid(center):return 0
        var released:=0
        for unit in units:
                if not is_instance_valid(unit) or unit.is_queued_for_deletion() or unit.health<=0 or unit.soldier_data==null or unit.team!=center.team or unit.shelter_tc!=center or (not unit.sheltered and not unit.shelter_pending):continue
                unit.sheltered=false;unit.shelter_pending=false;unit.shelter_tc=null;unit.visible=true
                var release_angle:=TAU*float(released)/maxf(1.0,float(units.size()))
                unit.position=center.position+Vector2(cos(release_angle),sin(release_angle))*72.0
                unit.moving=false;unit.path_pending=false;unit.route=PackedVector2Array();unit.route_index=0;unit.destination=unit.position
                unit.target=null;unit.harvest_target_node=null;unit.resume_harvest_node=null;unit.storage_target=null
                unit.build_target_site=null;unit.upgrade_target_building=null;unit.shelter_saved_state={}
                released+=1
        return released

func open_building_action_window()->void:
        if is_instance_valid(building_action_panel) or not is_instance_valid(selected_building):
                return
        var b:=selected_building
        building_action_panel=PanelContainer.new()
        building_action_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
        var has_rally_controls:bool=b.building_type in ["Barracks","Archery Range","Stable","Siege Workshop","Healing Center","Town Center"] and b.is_complete
        var panel_height:int=520 if b.building_type=="Generals Hall" else (400 if has_rally_controls and b.has_rally else 350 if has_rally_controls else 290)
        building_action_panel.position=Vector2(-190,-260 if b.building_type=="Generals Hall" else -float(panel_height)/2.0)
        building_action_panel.size=Vector2(380,panel_height)
        building_action_panel.custom_minimum_size=Vector2(380,panel_height)
        building_action_panel.z_index=200
        building_action_panel.add_theme_stylebox_override("panel",make_panel_style())
        hud.add_child(building_action_panel)
        var v:=VBoxContainer.new()
        v.add_theme_constant_override("separation",8)
        building_action_panel.add_child(v)
        var title:=Label.new()
        title.text=b.building_type.to_upper()
        title.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
        v.add_child(title)
        if b.building_type=="Generals Hall":
                populate_generals_hall(b,v)
        if b.building_type in ["Barracks","Archery Range","Stable","Siege Workshop","Healing Center","Town Center"] and b.is_complete:
                var rally_button:=Button.new()
                rally_button.text="Set Rally Point"
                rally_button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
                rally_button.pressed.connect(begin_setting_rally_point.bind(b))
                v.add_child(rally_button)
                if b.has_rally:
                        var clear_rally_button:=Button.new()
                        clear_rally_button.text="Clear Rally Point"
                        clear_rally_button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
                        clear_rally_button.pressed.connect(func():
                                clear_building_rally_point(b)
                                close_building_action_window()
                        )
                        v.add_child(clear_rally_button)
        if b.building_type=="Keep":
                var garrison_button:=Button.new()
                garrison_button.text="Garrison Selected Soldiers (8 max)"
                garrison_button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
                garrison_button.pressed.connect(func(): garrison_selected_units(b))
                v.add_child(garrison_button)
                var release_button:=Button.new()
                release_button.text="Release Garrison"
                release_button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
                release_button.pressed.connect(func(): release_keep_units(b))
                v.add_child(release_button)
                var fortify_button:=Button.new()
                fortify_button.text="Fortify Keep — 150 Wood, 200 Stone, 100 Gold"
                fortify_button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
                fortify_button.visible=b.building_upgrade_level>=2 and not b.keep_fortified and not b.keep_fortifying
                fortify_button.pressed.connect(func(): fortify_selected_keep(b))
                v.add_child(fortify_button)
        if b.building_type=="Blacksmith":
                close_building_action_window()
                open_blacksmith_window()
                return
        if b.building_type=="Barracks":
                var infantry:=Button.new()
                infantry.text="Recruit Infantry"
                infantry.size_flags_horizontal=Control.SIZE_EXPAND_FILL
                infantry.pressed.connect(recruit_soldier)
                v.add_child(infantry)
                var heavy:=Button.new()
                heavy.text="Recruit Heavy Infantry"
                heavy.size_flags_horizontal=Control.SIZE_EXPAND_FILL
                heavy.pressed.connect(recruit_heavy_infantry)
                v.add_child(heavy)
                var shield_bearer:=Button.new()
                shield_bearer.text="Recruit Large Shield Bearer (100 Food, 60 Gold)"
                shield_bearer.size_flags_horizontal=Control.SIZE_EXPAND_FILL
                shield_bearer.pressed.connect(recruit_large_shield_bearer)
                v.add_child(shield_bearer)
                var spear:=Button.new()
                spear.text="Recruit Spearman"
                spear.size_flags_horizontal=Control.SIZE_EXPAND_FILL
                spear.pressed.connect(recruit_spearman)
                v.add_child(spear)
        elif b.building_type=="Stable":
                var cavalry:=Button.new()
                cavalry.text="Recruit Cavalry"
                cavalry.size_flags_horizontal=Control.SIZE_EXPAND_FILL
                cavalry.pressed.connect(recruit_cavalry)
                v.add_child(cavalry)
                var light_cavalry:=Button.new()
                light_cavalry.text="Recruit Light Cavalry (60 Food, 45 Gold)"
                light_cavalry.size_flags_horizontal=Control.SIZE_EXPAND_FILL
                light_cavalry.pressed.connect(recruit_light_cavalry)
                v.add_child(light_cavalry)
                var heavy_cavalry:=Button.new()
                heavy_cavalry.text="Recruit Heavy Cavalry (100 Food, 90 Gold, 2 Population)"
                heavy_cavalry.size_flags_horizontal=Control.SIZE_EXPAND_FILL
                heavy_cavalry.pressed.connect(recruit_heavy_cavalry)
                v.add_child(heavy_cavalry)
        elif b.building_type=="Siege Workshop":
                var siege:=Button.new()
                siege.text="Recruit Catapult"
                siege.size_flags_horizontal=Control.SIZE_EXPAND_FILL
                siege.text="Recruit Catapult (200 Wood, 100 Gold, 150 Stone)"
                siege.pressed.connect(recruit_catapult)
                v.add_child(siege)
                var ram:=Button.new()
                ram.text="Recruit Battering Ram (180 Wood, 100 Gold, 100 Stone)"
                ram.size_flags_horizontal=Control.SIZE_EXPAND_FILL
                ram.pressed.connect(recruit_battering_ram)
                v.add_child(ram)
                var tower:=Button.new()
                tower.text="Recruit Siege Tower (250 Wood, 150 Gold, 200 Stone)"
                tower.size_flags_horizontal=Control.SIZE_EXPAND_FILL
                tower.pressed.connect(recruit_siege_tower)
                v.add_child(tower)
        var upgrade:=Button.new()
        upgrade.text="Upgrade to Level 2 — 120 Wood, 80 Gold, 60 Stone"
        upgrade.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        upgrade.visible=b.is_complete and not b.is_upgrading and b.building_upgrade_level<2 and find_town_center_level()>=2
        if b.building_type in ["Archer Tower","Cannon Tower","Beacon Tower"]:
                upgrade.visible=false
        if b.is_terrain_work():
                upgrade.visible=false
                var terrain_info:=Label.new()
                terrain_info.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
                if b.is_trap():
                        terrain_info.text="%s — hidden from enemies until detected; triggers once on enemy contact" % b.building_type
                elif b.building_type=="Trench":
                        terrain_info.text="Trench — slows units 50%% and hurts enemies (%d dmg/s)" % int(TRENCH_DAMAGE_PER_SECOND)
                else:
                        terrain_info.text="Bridge — %s" % ("Extended: safe crossing for everyone" if b.bridge_extended else "Raised: trench is active")
                v.add_child(terrain_info)
                if b.building_type=="Bridge":
                        var bridge_button:=Button.new()
                        bridge_button.text="Raise Bridge" if b.bridge_extended else "Extend Bridge"
                        bridge_button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
                        bridge_button.disabled=not b.is_complete
                        bridge_button.pressed.connect(func():
                                if mp_client_command("bridge_toggle",{"building":int(b.get("net_id")) if is_instance_valid(b) else -1}):return
                                b.set_bridge_extended(not b.bridge_extended)
                                close_building_action_window()
                                open_building_action_window()
                        )
                        v.add_child(bridge_button)
        if b.building_type=="Wall":
                var wall_info:=Label.new()
                wall_info.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
                if b.is_gate:
                        wall_info.text="Gate — %s / %s" % [b.gate_mode.capitalize(), "Open" if b.gate_is_open else "Closed"]
                else:
                        wall_info.text="Walls: Level %d — %d HP per segment" % [get_wall_level(),WALL_HEALTH_L2 if get_wall_level()>=2 else WALL_HEALTH_L1]
                v.add_child(wall_info)
                if b.is_complete:
                        if b.wall_attachment!="":
                                var attachment_label:=Label.new()
                                attachment_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
                                attachment_label.text="Fitted: %s" % b.WALL_ATTACHMENTS[b.wall_attachment]["label"]
                                v.add_child(attachment_label)
                                if b.wall_attachment=="boiling_oil":
                                        var oil_button:=Button.new()
                                        oil_button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
                                        oil_button.disabled=b.oil_cooldown>0.0
                                        oil_button.text="Pour Boiling Oil" if b.oil_cooldown<=0.0 else "Recharging: %ds" % int(ceil(b.oil_cooldown))
                                        oil_button.pressed.connect(pour_boiling_oil.bind(b))
                                        v.add_child(oil_button)
                        elif not b.is_gate:
                                for kind in ["arrow_slit","ballista","walkway","boiling_oil"]:
                                        var cost_text:=""
                                        for key in WALL_ATTACHMENT_COSTS[kind]:cost_text+="%d %s, " % [WALL_ATTACHMENT_COSTS[kind][key],str(key).capitalize()]
                                        var attach_button:=Button.new()
                                        attach_button.text="%s — %s" % [b.WALL_ATTACHMENTS[kind]["label"],cost_text.trim_suffix(", ")]
                                        attach_button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
                                        attach_button.pressed.connect(install_wall_attachment.bind(b,kind))
                                        v.add_child(attach_button)
                if not b.is_gate:
                        var convert_gate:=Button.new()
                        convert_gate.text="Convert this Wall to Gate"
                        convert_gate.size_flags_horizontal=Control.SIZE_EXPAND_FILL
                        convert_gate.disabled=not b.is_complete
                        convert_gate.pressed.connect(func():
                                if mp_client_command("convert_gate",{"building":int(b.get("net_id")) if is_instance_valid(b) else -1}):return
                                if b.convert_to_gate():
                                        close_building_action_window()
                                        open_building_action_window()
                        )
                        v.add_child(convert_gate)
                else:
                        for gate_mode_option in ["automatic","open","closed"]:
                                var gate_button:=Button.new()
                                gate_button.text="Automatic Mode" if gate_mode_option=="automatic" else "Open (Manual)" if gate_mode_option=="open" else "Close (Manual)"
                                gate_button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
                                gate_button.disabled=b.gate_mode==gate_mode_option
                                gate_button.pressed.connect(set_gate_mode_from_panel.bind(b,gate_mode_option))
                                v.add_child(gate_button)
                upgrade.text="Upgrade ALL Walls to Level 2 (+100 HP) — 120 Wood, 80 Gold, 60 Stone"
                upgrade.visible=upgrade.visible and get_wall_level()<2 and not is_wall_group_upgrading()
                if get_wall_level()<2 and find_town_center_level()<2:
                        upgrade.visible=true
                        upgrade.disabled=true
                        upgrade.text="Upgrade ALL Walls (L2) — requires Town Center Level 2"
        upgrade.pressed.connect(func():
                close_building_action_window()
                upgrade_selected_building()
        )
        v.add_child(upgrade)
        var demolish:=Button.new()
        demolish.text="Demolish (15%)"
        demolish.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        demolish.pressed.connect(func():
                close_building_action_window()
                demolish_selected_building()
        )
        v.add_child(demolish)
        var close_button:=Button.new()
        close_button.text="Close"
        close_button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        close_button.pressed.connect(close_building_action_window)
        v.add_child(close_button)

func close_building_action_window()->void:
        if is_instance_valid(building_action_panel):
                building_action_panel.queue_free()
        building_action_panel=null

func set_gate_mode_from_panel(gate:Node2D,mode:String)->void:
        if mp_client_command("gate_mode",{"building":int(gate.get("net_id")) if is_instance_valid(gate) else -1,"mode":mode}):return
        if not is_instance_valid(gate) or not gate.is_gate:
                return
        gate.set_gate_mode(mode)
        close_building_action_window()
        open_building_action_window()

func open_archery_range_window()->void:
        if is_instance_valid(archery_panel):
                return
        archery_panel=PanelContainer.new()
        archery_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
        archery_panel.position=Vector2(-190,-125)
        archery_panel.size=Vector2(380,250)
        archery_panel.custom_minimum_size=Vector2(380,250)
        archery_panel.z_index=200
        archery_panel.add_theme_stylebox_override("panel",make_panel_style())
        hud.add_child(archery_panel)
        var v:=VBoxContainer.new()
        v.add_theme_constant_override("separation",10)
        archery_panel.add_child(v)
        var title:=Label.new()
        title.text="ARCHERY RANGE"
        title.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
        v.add_child(title)
        var recruit_button:=Button.new()
        recruit_button.text="Recruit Archer"
        recruit_button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        recruit_button.pressed.connect(recruit_archer)
        v.add_child(recruit_button)
        var crossbow_button:=Button.new()
        crossbow_button.text="Recruit Crossbowman"
        crossbow_button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        crossbow_button.pressed.connect(recruit_crossbowman)
        v.add_child(crossbow_button)
        var upgrade_button:=Button.new()
        upgrade_button.text="Upgrade to Level 2 — 120 Wood, 80 Gold, 60 Stone"
        upgrade_button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        upgrade_button.visible=selected_building.is_complete and not selected_building.is_upgrading and selected_building.building_upgrade_level<2 and find_town_center_level()>=2
        upgrade_button.pressed.connect(func():
                close_archery_range_window()
                upgrade_selected_building()
        )
        v.add_child(upgrade_button)
        var demolish_button:=Button.new()
        demolish_button.text="Demolish (15%)"
        demolish_button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        demolish_button.pressed.connect(func():
                close_archery_range_window()
                demolish_selected_building()
        )
        v.add_child(demolish_button)
        var close_button:=Button.new()
        close_button.text="Close"
        close_button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        close_button.pressed.connect(close_archery_range_window)
        v.add_child(close_button)

func close_archery_range_window()->void:
        if is_instance_valid(archery_panel):
                archery_panel.queue_free()
        archery_panel=null

func open_motivation_center_window()->void:
        if is_instance_valid(motivation_panel):
                update_motivation_center_display()
                return
        motivation_panel=PanelContainer.new()
        motivation_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
        motivation_panel.position=Vector2(-190,-125)
        motivation_panel.size=Vector2(380,250)
        motivation_panel.custom_minimum_size=Vector2(380,250)
        motivation_panel.z_index=200
        motivation_panel.add_theme_stylebox_override("panel",make_panel_style())
        hud.add_child(motivation_panel)
        var v:=VBoxContainer.new()
        v.add_theme_constant_override("separation",10)
        motivation_panel.add_child(v)
        var title:=Label.new()
        title.text="MOTIVATION CENTER"
        title.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
        v.add_child(title)
        motivation_status_label=Label.new()
        motivation_status_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
        motivation_status_label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
        v.add_child(motivation_status_label)
        motivation_activate_button=Button.new()
        motivation_activate_button.text="Activate"
        motivation_activate_button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        motivation_activate_button.pressed.connect(activate_motivation_effect)
        v.add_child(motivation_activate_button)
        motivation_upgrade_button=Button.new()
        motivation_upgrade_button.text="Upgrade to Level 2 — 120 Wood, 80 Gold, 60 Stone"
        motivation_upgrade_button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        motivation_upgrade_button.pressed.connect(func():
                close_motivation_center_window()
                upgrade_selected_building()
        )
        v.add_child(motivation_upgrade_button)
        var demolish_button:=Button.new()
        demolish_button.text="Demolish (15%)"
        demolish_button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        demolish_button.pressed.connect(func():
                close_motivation_center_window()
                demolish_selected_building()
        )
        v.add_child(demolish_button)
        var close_button:=Button.new()
        close_button.text="Close"
        close_button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        close_button.pressed.connect(close_motivation_center_window)
        v.add_child(close_button)
        update_motivation_center_display()

func close_motivation_center_window()->void:
        if is_instance_valid(motivation_panel):
                motivation_panel.queue_free()
        motivation_panel=null
        motivation_status_label=null
        motivation_activate_button=null
        motivation_upgrade_button=null

func open_market_window()->void:
        if market_window_open:return
        market_window_open=true
        market_panel=PanelContainer.new()
        market_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
        market_panel.position=Vector2(-210,-175)
        market_panel.size=Vector2(420,350)
        market_panel.custom_minimum_size=Vector2(420,350)
        market_panel.z_index=200
        market_panel.add_theme_stylebox_override("panel",make_panel_style())
        hud.add_child(market_panel)
        var v:=VBoxContainer.new()
        v.add_theme_constant_override("separation",8)
        market_panel.add_child(v)
        var title:=Label.new()
        var market_level=selected_building.building_upgrade_level if is_instance_valid(selected_building) else 1
        title.text="MARKET — LEVEL %d" % market_level
        title.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
        v.add_child(title)
        var market_info:=Label.new()
        market_info.text="Level 2 bonus: +20% when buying Gold or Stone." if market_level>=2 else "Standard exchange rates."
        market_info.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
        v.add_child(market_info)
        var sell_row:=HBoxContainer.new()
        v.add_child(sell_row)
        var sell_label:=Label.new()
        sell_label.text="Sell:"
        sell_row.add_child(sell_label)
        market_sell_option=OptionButton.new()
        for resource in ["food","wood","stone","gold"]:
                market_sell_option.add_item(resource.capitalize())
        sell_row.add_child(market_sell_option)
        var buy_row:=HBoxContainer.new()
        v.add_child(buy_row)
        var buy_label:=Label.new()
        buy_label.text="Buy:"
        buy_row.add_child(buy_label)
        market_buy_option=OptionButton.new()
        for resource in ["food","wood","stone","gold"]:
                market_buy_option.add_item(resource.capitalize())
        market_buy_option.select(1)
        buy_row.add_child(market_buy_option)
        var amount_row:=HBoxContainer.new()
        v.add_child(amount_row)
        var amount_label:=Label.new()
        amount_label.text="Amount to sell (min 10):"
        amount_row.add_child(amount_label)
        market_amount_spin=SpinBox.new()
        market_amount_spin.min_value=10
        market_amount_spin.max_value=max(10,int(team_resources(local_player_team).get("food",0)))
        market_amount_spin.value=10
        market_amount_spin.step=1
        market_amount_spin.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        amount_row.add_child(market_amount_spin)
        var subtract_10_button:=Button.new()
        subtract_10_button.text="-10"
        subtract_10_button.pressed.connect(func(): adjust_market_amount(-10))
        amount_row.add_child(subtract_10_button)
        var add_10_button:=Button.new()
        add_10_button.text="+10"
        add_10_button.pressed.connect(func(): adjust_market_amount(10))
        amount_row.add_child(add_10_button)
        var subtract_100_button:=Button.new()
        subtract_100_button.text="-100"
        subtract_100_button.pressed.connect(func(): adjust_market_amount(-100))
        amount_row.add_child(subtract_100_button)
        var add_100_button:=Button.new()
        add_100_button.text="+100"
        add_100_button.pressed.connect(func(): adjust_market_amount(100))
        amount_row.add_child(add_100_button)
        market_preview_label=Label.new()
        market_preview_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
        v.add_child(market_preview_label)
        var market_upgrade_button:=Button.new()
        market_upgrade_button.text="Upgrade Market (L2) — 120W 80G 60S"
        market_upgrade_button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        market_upgrade_button.visible=market_level<2 and is_instance_valid(selected_building) and selected_building.is_complete and not selected_building.is_upgrading and find_town_center_level()>=2
        market_upgrade_button.pressed.connect(upgrade_market_from_window)
        v.add_child(market_upgrade_button)
        var action_row:=HBoxContainer.new()
        v.add_child(action_row)
        var exchange_button:=Button.new()
        exchange_button.text="Exchange"
        exchange_button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        exchange_button.pressed.connect(execute_market_exchange)
        action_row.add_child(exchange_button)
        var close_button:=Button.new()
        close_button.text="Close"
        close_button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        close_button.pressed.connect(close_market_window)
        action_row.add_child(close_button)
        market_sell_option.item_selected.connect(update_market_preview)
        market_buy_option.item_selected.connect(update_market_preview)
        market_amount_spin.value_changed.connect(update_market_preview)
        update_market_preview(0)

func upgrade_market_from_window()->void:
        close_market_window()
        upgrade_selected_building()

func close_market_window()->void:
        market_window_open=false
        if is_instance_valid(market_panel):
                market_panel.queue_free()
        market_panel=null

func market_resource_name(index:int)->String:
        return ["food","wood","stone","gold"][index]

func adjust_market_amount(delta:int)->void:
        if not is_instance_valid(market_amount_spin):return
        var stock:Dictionary=team_resources(local_player_team)
        var sell_type=market_resource_name(market_sell_option.selected)
        market_amount_spin.max_value=max(10,int(stock.get(sell_type,0)))
        market_amount_spin.value=clamp(market_amount_spin.value+delta,10,market_amount_spin.max_value)
        update_market_preview(0)

func market_received_amount(sell_type:String,buy_type:String,amount:int,market:Node2D=null)->int:
        if not MARKET_PRICES.has(sell_type) or not MARKET_PRICES.has(buy_type) or amount<0 or amount>2147483647:return 0
        if float(MARKET_PRICES[sell_type])<=0.0 or float(MARKET_PRICES[buy_type])<=0.0:return 0
        var received=float(amount)*MARKET_PRICES[sell_type]/MARKET_PRICES[buy_type]
        if is_instance_valid(market) and market.building_type=="Market" and market.building_upgrade_level>=2 and buy_type in ["gold","stone"]:
                received*=1.2
        return int(floor(received))

func update_market_preview(_value:float)->void:
        if not is_instance_valid(market_preview_label):return
        var stock:Dictionary=team_resources(local_player_team)
        var sell_type=market_resource_name(market_sell_option.selected)
        var buy_type=market_resource_name(market_buy_option.selected)
        var amount=int(market_amount_spin.value)
        if sell_type==buy_type:
                market_preview_label.text="Choose two different resources."
                return
        var received=market_received_amount(sell_type,buy_type,amount,selected_building)
        market_preview_label.text="You receive: %d %s\nOwned: %d %s" % [received,buy_type.capitalize(),int(stock.get(sell_type,0)),sell_type.capitalize()]
        market_amount_spin.max_value=max(10,int(stock.get(sell_type,0)))

func execute_market_exchange()->void:
        if mp_client_command("market",{"building":mp_entity_id(selected_building),"sell":market_resource_name(market_sell_option.selected),"buy":market_resource_name(market_buy_option.selected),"amount":int(market_amount_spin.value)}):return
        var sell_type=market_resource_name(market_sell_option.selected)
        var buy_type=market_resource_name(market_buy_option.selected)
        var amount=int(market_amount_spin.value)
        var result:Dictionary=market_exchange_for_team(local_player_team,sell_type,buy_type,amount,selected_building)
        if is_instance_valid(market_preview_label):market_preview_label.text=str(result.get("msg","Exchange failed."))
        update_market_preview(0)

# Shared market core (identical rules/messages as before): also the host-side
# executor for a client's market request.
func market_exchange_for_team(owner_team:int,sell_type:String,buy_type:String,amount:int,market:Node2D=null)->Dictionary:
        if mp_client_world or not mp_valid_building(market,owner_team,"Market"):return mp_operation_result(false,"Market unavailable.")
        if sell_type not in ["food","wood","gold","stone"] or buy_type not in ["food","wood","gold","stone"]:return mp_operation_result(false,"Unknown resource.")
        if amount>2147483647:return mp_operation_result(false,"Invalid amount.")
        var stock:Dictionary=team_resources(owner_team)
        if sell_type==buy_type:
                return {"ok":false,"msg":"Choose two different resources."}
        if amount<MARKET_MIN_AMOUNT:
                return {"ok":false,"msg":"Minimum sale is 10 units."}
        if amount>int(stock.get(sell_type,0)):
                return {"ok":false,"msg":"Not enough %s." % sell_type.capitalize()}
        var received=market_received_amount(sell_type,buy_type,amount,market)
        if received<1:
                return {"ok":false,"msg":"Exchange amount is too small."}
        var total:=0
        for res_key in ["food","wood","gold","stone"]:
                total+=int(stock.get(res_key,0))
        if total-amount+received>team_storage_capacity(owner_team):
                return {"ok":false,"msg":"Storage limit would be exceeded."}
        stock[sell_type]=int(stock[sell_type])-amount;economy_ledger_spend(owner_team,sell_type,amount)
        stock[buy_type]=int(stock.get(buy_type,0))+received;economy_ledger_gain(owner_team,buy_type,received)
        update_status()
        return {"ok":true,"msg":"Exchange successful: %d %s for %d %s." % [amount,sell_type.capitalize(),received,buy_type.capitalize()]}



# ============================================================
# Phase 13 (A1..D5) integration functions.
# ============================================================

# --- A2: audio delegation (throttled centrally in AudioMgr) ---
func play_audio(sound_name:String)->void:
        if audio!=null:audio.play(sound_name)

# --- D2: projectile pool ---
func acquire_projectile()->Node2D:
        while not projectile_pool.is_empty():
                var candidate:Node2D=projectile_pool.pop_back()
                if is_instance_valid(candidate):
                        candidate.visible=true
                        candidate.set("target",null)
                        candidate.set("attacker",null)
                        candidate.set("splash_radius",0.0)
                        candidate.set("arc_height",0.0)
                        candidate.set("arc_progress",0.0)
                        candidate.rotation=0.0
                        return candidate
        var fresh:=Node2D.new()
        fresh.set_script(ProjectileScript)
        return fresh

func recycle_projectile(projectile:Node2D)->void:
        if not is_instance_valid(projectile):return
        if projectile.get_child_count()>0 and projectile.is_inside_tree():
                projectile.get_parent().remove_child(projectile)
        projectile.visible=false
        if projectile_pool.size()<PROJECTILE_POOL_CAP:
                projectile_pool.append(projectile)
        else:
                projectile.queue_free()

# --- D3: per-frame unit caches ---
func refresh_frame_caches()->void:
        frame_living_enemies=[]
        frame_generals_team0=[]
        frame_generals_team1=[]
        unit_bucket.clear()
        for unit in units:
                if not is_instance_valid(unit) or unit.health<=0:continue
                if unit.team==1 and unit.soldier_data!=null:frame_living_enemies.append(unit)
                if unit.is_general and unit.general_data!=null:
                        if unit.team==0:frame_generals_team0.append(unit)
                        else:frame_generals_team1.append(unit)
                # E8 (phase 19): 30px buckets cover the 30px steering radius.
                var bucket_key:=Vector2i(int(floor(unit.position.x/SPATIAL_BUCKET_SIZE)),int(floor(unit.position.y/SPATIAL_BUCKET_SIZE)))
                if not unit_bucket.has(bucket_key):unit_bucket[bucket_key]=[]
                unit_bucket[bucket_key].append(unit)
        # E9 fix: tests (and future systems) may append trees after map setup;
        # one O(1) size check per frame keeps the bucket index always current.
        if tree_bucket_count!=tree_positions.size():build_tree_index()
        building_bucket.clear()
        for list_name in ["buildings","enemy_buildings"]:
                for structure in get(list_name):
                        if not is_instance_valid(structure) or structure.health<=0:continue
                        var structure_key:=Vector2i(int(floor(structure.position.x/TREE_BUCKET_SIZE)),int(floor(structure.position.y/TREE_BUCKET_SIZE)))
                        if not building_bucket.has(structure_key):building_bucket[structure_key]=[]
                        building_bucket[structure_key].append(structure)

# --- B1: general combat presence ---
func general_damage_multiplier(attacker:Node)->float:
        if attacker==null or not is_instance_valid(attacker):return 1.0
        var team:int=int(attacker.get("team"))
        var generals:Array=frame_generals_team0 if team==0 else frame_generals_team1
        if generals.is_empty() and not ("rally_timer" in attacker):return 1.0
        var multiplier:=1.0
        var attacker_position:Vector2=attacker.get("position")
        for general in generals:
                if not is_instance_valid(general) or general.health<=0:continue
                var data:Resource=general.general_data
                if data!=null and attacker.get("soldier_data")!=null and (data.mastery_unit_ids as Array).has(str(attacker.soldier_data.unit_id)):
                        multiplier*=GENERAL_MASTERY_MULT
                if general.position.distance_to(attacker_position)<=GENERAL_AURA_RADIUS:
                        multiplier*=GENERAL_AURA_MULT
                        break
        var rally_value:Variant=attacker.get("rally_timer")
        if rally_value!=null and float(rally_value)>0.0:
                multiplier*=GENERAL_RALLY_DAMAGE_MULT
        return multiplier

func process_rally_cooldowns(delta:float)->void:
        var expired:Array=[]
        for key in rally_cooldowns:
                var remaining:float=float(rally_cooldowns[key])-delta
                if remaining<=0.0:expired.append(key)
                else:rally_cooldowns[key]=remaining
        for key in expired:rally_cooldowns.erase(key)

func activate_general_rally(general:Node2D)->void:
        if mp_client_command("rally",{"unit":int(general.get("net_id")) if is_instance_valid(general) else -1}):return
        if not is_instance_valid(general) or not general.is_general or general.health<=0 or match_over:return
        var key:int=general.get_instance_id()
        if float(rally_cooldowns.get(key,0.0))>0.0:
                help_label.text="Rally is recharging (%ds)" % ceili(float(rally_cooldowns[key]))
                return
        rally_cooldowns[key]=RALLY_COOLDOWN
        var empowered:=0
        for unit in units:
                if is_instance_valid(unit) and unit.team==general.team and unit.health>0 and unit!=general:
                        if unit.position.distance_to(general.position)<=RALLY_RADIUS:
                                unit.rally_timer=RALLY_DURATION
                                empowered+=1
        alert_center.push(I18NScript.tf("alert_rally",[int(RALLY_DURATION)]),general.position,Color(1.0,0.8,0.3),"",0.0,sim_time)
        play_audio("rally")
        help_label.text="Rally cry! %d troops empowered for %d seconds" % [empowered,int(RALLY_DURATION)]
        update_selection_panel()

# --- B6: day/night cycle ---
func process_daynight(delta:float)->void:
        if daynight_tint==null:return
        if not daynight_enabled:
                daynight_tint.color=Color(1,1,1)
                if fog!=null:fog.vision_multiplier=1.0
                daynight_phase_alerted=""
                return
        daynight_time=fmod(daynight_time+delta,DAY_LENGTH*2.0)
        # 0..DAY_LENGTH = day, DAY_LENGTH..2*DAY_LENGTH = night, smooth ramps at the edges.
        var phase:=daynight_time/DAY_LENGTH
        var darkness:=0.0
        if phase<0.12:darkness=1.0-phase/0.12
        elif phase<0.88:darkness=0.0
        elif phase<1.0:darkness=(phase-0.88)/0.12
        else:darkness=1.0
        darkness=clampf(darkness,0.0,1.0)
        daynight_tint.color=Color(1.0,1.0,1.0).lerp(Color(0.62,0.66,0.9),darkness)
        if fog!=null:fog.vision_multiplier=1.0-(1.0-NIGHT_VISION_FACTOR)*darkness
        var current_phase:="night" if darkness>0.5 else "day"
        if current_phase!=daynight_phase_alerted:
                daynight_phase_alerted=current_phase
                alert_center.push(I18NScript.t("alert_day" if current_phase=="night" else "alert_day2"),null,Color(0.6,0.6,1.0),"",0.0,sim_time)

# --- A1: match end + result screen ---
func end_match(result:String)->void:
        if match_over:return
        match_over=true
        match_result=result
        decision_log.append({"t":snappedf(sim_time,0.1),"type":"match_end","result":result})
        save_system.write_decision_log(self)
        save_system.record_last_match(self)
        play_audio("victory" if result=="victory" else "defeat")
        build_result_screen()
        # Multiplayer: the host decides the verdict and broadcasts it; the
        # client inverts the perspective (host victory = client defeat).
        if mp!=null and not mp_client_world:
                mp.call("broadcast_match_end",match_result)
        if is_instance_valid(help_label):
                help_label.text="Battle over: "+match_result

func build_result_screen()->void:
        if is_instance_valid(result_panel):result_panel.queue_free()
        result_panel=PanelContainer.new()
        var style:=make_panel_style()
        style.content_margin_left=24.0
        style.content_margin_right=24.0
        style.content_margin_top=16.0
        style.content_margin_bottom=16.0
        result_panel.add_theme_stylebox_override("panel",style)
        result_panel.anchor_left=0.5
        result_panel.anchor_right=0.5
        result_panel.anchor_top=0.5
        result_panel.anchor_bottom=0.5
        result_panel.offset_left=-220.0
        result_panel.offset_right=220.0
        result_panel.offset_top=-170.0
        result_panel.offset_bottom=170.0
        result_panel.z_index=300
        hud.add_child(result_panel)
        var box:=VBoxContainer.new()
        box.add_theme_constant_override("separation",6)
        result_panel.add_child(box)
        var title:=Label.new()
        title.text=I18NScript.t("result_victory") if match_result=="victory" else I18NScript.t("result_defeat")
        title.add_theme_font_size_override("font_size",34)
        title.add_theme_color_override("font_color",Color(0.5,1.0,0.6) if match_result=="victory" else Color(1.0,0.45,0.4))
        title.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
        box.add_child(title)
        var subtitle:=Label.new()
        subtitle.text=I18NScript.t("result_end")
        subtitle.add_theme_font_size_override("font_size",13)
        subtitle.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
        box.add_child(subtitle)
        var minutes:=int(sim_time)/60
        var seconds:=int(sim_time)%60
        for row in [[I18NScript.t("result_time"),"%d:%02d"%[minutes,seconds]],
                [I18NScript.t("result_recruits"),str(stat_recruits)],
                [I18NScript.t("result_built"),str(stat_buildings_built)],
                [I18NScript.t("result_losses"),str(stat_losses)],
                [I18NScript.t("result_enemy_losses"),str(stat_enemy_losses)],
                [I18NScript.t("result_waves"),str(stat_waves)]]:
                var line:=Label.new()
                line.text="%s: %s" % [row[0],row[1]]
                line.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
                box.add_child(line)
        var button_row:=HBoxContainer.new()
        button_row.alignment=BoxContainer.ALIGNMENT_CENTER
        button_row.add_theme_constant_override("separation",10)
        box.add_child(button_row)
        var restart:=Button.new()
        restart.text=I18NScript.t("result_restart")
        restart.custom_minimum_size=Vector2(150,42)
        restart.pressed.connect(restart_match)
        button_row.add_child(restart)
        var menu_btn:=Button.new()
        menu_btn.text=I18NScript.t("menu")
        menu_btn.custom_minimum_size=Vector2(120,42)
        menu_btn.pressed.connect(build_start_menu)
        button_row.add_child(menu_btn)

func restart_match()->void:
        # Reset the whole scene: main.tscn instantiates this script, so a reload
        # rebuilds terrain, bases and every phase 13 system from scratch.
        match_over=false
        match_result=""
        Engine.time_scale=1.0
        if is_instance_valid(result_panel):result_panel.queue_free();result_panel=null
        get_tree().paused=false
        get_tree().reload_current_scene()

# --- A3: start menu + settings ---
func build_phase13_ui()->void:
        # Audio + alerts + formation overlay + day/night tint.
        audio.setup(self)
        alert_center.setup(hud)
        formation_overlay=Node2D.new()
        formation_overlay.name="FormationOverlay"
        formation_overlay.set_script(FormationOverlayScript)
        formation_overlay.z_index=150
        add_child(formation_overlay)
        daynight_tint=CanvasModulate.new()
        daynight_tint.name="DayNightTint"
        daynight_tint.color=Color(1,1,1)
        add_child(daynight_tint)
        # B4: personality from the match seed (0 -> balanced; tests stay stable).
        enemy_archetype=EnemyAIScript.archetype_for_seed(match_seed)
        if enemy_archetype!="balanced":
                decision_log.append({"t":0.0,"type":"archetype","value":enemy_archetype})
        build_phase13_hud()
        # The start menu is interactive-only and must never gate the test
        # suite: headless boots straight into play. A multiplayer client skips
        # it too: the session handshake controls its match start.
        if DisplayServer.get_name()=="headless":
                return
        if mp_client_world:
                return
        build_start_menu()
        if is_instance_valid(help_label):
                help_label.text=I18NScript.t("help_start")

func build_start_menu()->void:
        if is_instance_valid(start_menu_panel):start_menu_panel.queue_free()
        start_menu_panel=PanelContainer.new()
        var style:=make_panel_style()
        style.content_margin_left=30.0
        style.content_margin_right=30.0
        style.content_margin_top=22.0
        style.content_margin_bottom=22.0
        start_menu_panel.add_theme_stylebox_override("panel",style)
        start_menu_panel.anchor_left=0.5
        start_menu_panel.anchor_right=0.5
        start_menu_panel.anchor_top=0.5
        start_menu_panel.anchor_bottom=0.5
        start_menu_panel.offset_left=-250.0
        start_menu_panel.offset_right=250.0
        start_menu_panel.offset_top=-180.0
        start_menu_panel.offset_bottom=180.0
        start_menu_panel.z_index=280
        hud.add_child(start_menu_panel)
        var box:=VBoxContainer.new()
        box.add_theme_constant_override("separation",8)
        start_menu_panel.add_child(box)
        var title:=Label.new()
        title.text=I18NScript.t("start_title")
        title.add_theme_font_size_override("font_size",30)
        title.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
        box.add_child(title)
        var subtitle:=Label.new()
        subtitle.text=I18NScript.t("start_sub")
        subtitle.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
        subtitle.add_theme_font_size_override("font_size",13)
        box.add_child(subtitle)
        start_difficulty_option=OptionButton.new()
        for difficulty in EnemyAIScript.DIFFICULTY_ORDER:
                start_difficulty_option.add_item(I18NScript.t("difficulty")+": "+difficulty)
        start_difficulty_option.selected=1
        box.add_child(start_difficulty_option)
        var seed_row:=HBoxContainer.new()
        box.add_child(seed_row)
        var seed_label:=Label.new()
        seed_label.text=I18NScript.t("start_seed")
        seed_row.add_child(seed_label)
        start_seed_edit=LineEdit.new()
        start_seed_edit.custom_minimum_size=Vector2(120,34)
        start_seed_edit.placeholder_text="0"
        # LineEdit has no input_filter property in Godot 4; the seed field
        # stays digits-only through the text_changed signal instead.
        start_seed_edit.text_changed.connect(_seed_text_changed)
        seed_row.add_child(start_seed_edit)
        start_daynight_check=CheckBox.new()
        start_daynight_check.text=I18NScript.t("start_daynight")
        box.add_child(start_daynight_check)
        var start_btn:=Button.new()
        start_btn.text=I18NScript.t("start_btn")
        start_btn.custom_minimum_size=Vector2(0,48)
        start_btn.pressed.connect(start_match_from_menu)
        box.add_child(start_btn)
        var mp_button:=Button.new()
        mp_button.text="Multiplayer (LAN)"
        mp_button.custom_minimum_size=Vector2(0,42)
        mp_button.pressed.connect(open_lan_menu)
        box.add_child(mp_button)
        # Freeze the world behind the menu until the player starts.
        game_paused=true
        get_tree().paused=true
        if is_instance_valid(pause_toggle_button):pause_toggle_button.text=I18NScript.t("resume")

func _seed_text_changed(new_text:String)->void:
        if new_text.is_empty() or new_text.is_valid_int():return
        var filtered:=""
        for ch in new_text:
                if ch>="0" and ch<="9":filtered+=ch
        start_seed_edit.text=filtered
        start_seed_edit.caret_column=filtered.length()

func start_match_from_menu()->void:
        if is_instance_valid(start_difficulty_option):
                enemy_difficulty=EnemyAIScript.DIFFICULTY_ORDER[start_difficulty_option.selected]
                if is_instance_valid(enemy_difficulty_button):enemy_difficulty_button.text="Difficulty: "+enemy_difficulty
        var seed_text:="" if start_seed_edit==null else start_seed_edit.text.strip_edges()
        var chosen_seed:=int(seed_text) if seed_text.is_valid_int() else 0
        apply_match_seed(chosen_seed)
        daynight_enabled=start_daynight_check!=null and start_daynight_check.pressed
        if is_instance_valid(start_menu_panel):start_menu_panel.queue_free();start_menu_panel=null
        game_paused=false
        get_tree().paused=false
        if is_instance_valid(pause_toggle_button):pause_toggle_button.text=I18NScript.t("pause")
        decision_log.append({"t":0.0,"type":"start","seed":match_seed,"difficulty":enemy_difficulty,"archetype":enemy_archetype,"daynight":daynight_enabled})
        play_audio("click")

func apply_match_seed(seed_value:int)->void:
        match_seed=seed_value
        enemy_archetype=EnemyAIScript.archetype_for_seed(match_seed)
        spawn_resource_nodes(resource_deposits_for_seed(match_seed))
        # E2 (phase 17): landmarks reset to neutral with every new match.
        spawn_landmarks()
        refresh_blocked_cell_cache()
        if enemy_archetype!="balanced":
                decision_log.append({"t":0.0,"type":"archetype","value":enemy_archetype})
        help_label.text=("Seed %d - enemy archetype: %s" % [match_seed,enemy_archetype]) if match_seed>0 else I18NScript.t("help_start")

func toggle_settings()->void:
        if is_instance_valid(settings_panel) and settings_panel.visible:
                settings_panel.visible=false
                return
        if not is_instance_valid(settings_panel):build_settings_panel()
        settings_panel.visible=true

func build_settings_panel()->void:
        settings_panel=PanelContainer.new()
        settings_panel.add_theme_stylebox_override("panel",make_panel_style())
        settings_panel.anchor_left=1.0
        settings_panel.anchor_right=1.0
        settings_panel.offset_left=-280.0
        settings_panel.offset_right=-8.0
        settings_panel.offset_top=118.0
        settings_panel.offset_bottom=318.0
        settings_panel.z_index=260
        settings_panel.visible=false
        hud.add_child(settings_panel)
        var box:=VBoxContainer.new()
        box.add_theme_constant_override("separation",6)
        settings_panel.add_child(box)
        var title:=Label.new()
        title.text=I18NScript.t("settings")
        title.add_theme_font_size_override("font_size",18)
        box.add_child(title)
        var volume_label:=Label.new()
        volume_label.text=I18NScript.t("set_volume")
        box.add_child(volume_label)
        var volume_slider:=HSlider.new()
        volume_slider.min_value=0.0
        volume_slider.max_value=1.0
        volume_slider.step=0.05
        volume_slider.value=master_volume
        volume_slider.custom_minimum_size=Vector2(240,24)
        volume_slider.value_changed.connect(func(value:float):
                master_volume=value
                if audio!=null:audio.set_master_volume(master_volume))
        box.add_child(volume_slider)
        speed_button=Button.new()
        speed_button.text="%s: x%.1f" % [I18NScript.t("set_speed"),Engine.time_scale]
        speed_button.pressed.connect(cycle_game_speed)
        box.add_child(speed_button)
        # PvP preparation: the controller layer is user-visible here. Choosing
        # "Human (local)" detaches the AI driver from Team 1 and switches the
        # single local perspective (camera/selection/HUD/fog) to it; choosing
        # "AI" restores the classic PvE setup. No networking is involved.
        var controller_label:=Label.new()
        controller_label.text="Team 1 controller"
        box.add_child(controller_label)
        var team1_controller_option:=OptionButton.new()
        team1_controller_option.add_item("AI (classic enemy)")
        team1_controller_option.add_item("Human (local)")
        team1_controller_option.selected=0 if is_team_ai(1) else 1
        team1_controller_option.item_selected.connect(func(index:int):
                if index==1:
                        set_team_controller(1,TEAM_CONTROLLER_HUMAN)
                        set_local_player_team(1)
                else:
                        set_local_player_team(0)
                        set_team_controller(1,TEAM_CONTROLLER_AI)
        )
        box.add_child(team1_controller_option)
        var daynight_btn:=Button.new()
        daynight_btn.text=I18NScript.t("set_daynight")+(": ON" if daynight_enabled else ": OFF")
        daynight_btn.pressed.connect(func():
                daynight_enabled=not daynight_enabled
                daynight_btn.text=I18NScript.t("set_daynight")+(": ON" if daynight_enabled else ": OFF"))
        box.add_child(daynight_btn)
        var lang_btn:=Button.new()
        lang_btn.text=I18NScript.t("lang_toggle")
        lang_btn.pressed.connect(func():
                I18NScript.toggle_language()
                lang_btn.text=I18NScript.t("lang_toggle")
                refresh_phase13_texts())
        box.add_child(lang_btn)
        var close:=Button.new()
        close.text=I18NScript.t("set_close")
        close.pressed.connect(func(): settings_panel.visible=false)
        box.add_child(close)

func cycle_game_speed()->void:
        current_speed_index=(current_speed_index+1)%SPEED_STEPS.size()
        Engine.time_scale=SPEED_STEPS[current_speed_index]
        if is_instance_valid(speed_button):
                speed_button.text="%s: x%.1f" % [I18NScript.t("set_speed"),Engine.time_scale]

func refresh_phase13_texts()->void:
        if is_instance_valid(help_label):help_label.text=I18NScript.t("help_start")
        if is_instance_valid(pause_toggle_button):pause_toggle_button.text=I18NScript.t("resume") if game_paused else I18NScript.t("pause")
        # The redesigned HUD re-reads its own labels from the translation layer.
        update_status()
        if is_instance_valid(tech_button):tech_button.text=I18NScript.t("btn_tech")
        if is_instance_valid(lang_button):lang_button.text=I18NScript.t("lang_toggle")
        if is_instance_valid(formations_button):formations_button.text=I18NScript.t("formations_btn")
        if is_instance_valid(formations_header_label):formations_header_label.text=I18NScript.t("formations_title")
        if is_instance_valid(formations_empty_label):formations_empty_label.text=I18NScript.t("no_formations")
        # Army command and tactic buttons carry state-dependent texts; their
        # standard refreshers re-read the active language here too.
        refresh_command_buttons()
        refresh_shield_wall_button()
        refresh_shielded_advance_button()
        refresh_volley_focus_button()
        refresh_pincer_flank_button()
        refresh_defend_zone_button()
        refresh_protect_building_button()
        refresh_patrol_button()
        # Rebuild the open building grid so its title follows the language.
        if current_building_category!="":show_building_category(current_building_category)
        refresh_building_tabs()

# --- C1: control groups ---
func assign_control_group(group_index:int)->void:
        var members:Array=[]
        for unit in selected:
                if is_instance_valid(unit) and unit.team==local_player_team and unit.health>0:members.append(unit)
        if members.is_empty():
                help_label.text="Select units first, then Ctrl+%d" % (group_index+1)
                return
        control_groups[group_index]=members
        help_label.text="Control group %d set (%d units)" % [group_index+1,members.size()]
        play_audio("click")

func recall_control_group(group_index:int)->void:
        if not control_groups.has(group_index):
                return
        var members:Array=[]
        for unit in control_groups[group_index]:
                if is_instance_valid(unit) and unit.health>0:members.append(unit)
        if members.is_empty():
                control_groups.erase(group_index)
                return
        clear_selection()
        for unit in members:add_selection(unit)
        help_label.text="Control group %d (%d units)" % [group_index+1,members.size()]
        # Double-tap a number key jumps the camera to the group.
        var center:=Vector2.ZERO
        for unit in members:center+=unit.position
        center/=float(members.size())
        var viewport_size:=get_viewport().get_visible_rect().size
        camera_offset=center-viewport_size*0.5/zoom_level
        update_view()
        play_audio("click")

func select_same_type_on_screen(unit:Node2D,add_mode:=false)->void:
        if not is_instance_valid(unit):return
        var type_id:=""
        if unit.soldier_data!=null:type_id=str(unit.soldier_data.unit_id)
        if not add_mode:clear_selection()
        var previous_count:=selected.size()
        var viewport_size:=get_viewport().get_visible_rect().size
        for candidate in units:
                if not is_instance_valid(candidate) or candidate.team!=unit.team or candidate.health<=0:continue
                var candidate_screen:=candidate.position*zoom_level+camera_offset
                if candidate_screen.x<-40.0 or candidate_screen.y<-40.0 or candidate_screen.x>viewport_size.x+40.0 or candidate_screen.y>viewport_size.y+40.0:continue
                var candidate_id:=""
                if candidate.soldier_data!=null:candidate_id=str(candidate.soldier_data.unit_id)
                if candidate_id==type_id:add_selection(candidate)
        var added_count:=selected.size()-previous_count
        if add_mode:
                help_label.text="Added %d %s to selection — %d selected" % [added_count,type_id if type_id!="" else "workers",selected.size()]
        else:
                help_label.text="Selected %d %s on screen" % [selected.size(),type_id if type_id!="" else "workers"]
        update_selection_panel()
        play_audio("click")

# --- C2: tactic progress on buttons + formation overlay ---
func update_tactic_button_progress()->void:
        if formation_overlay==null:return
        var draw_slots:Dictionary={}
        var draw_names:Dictionary={}
        for unit_key in formation_slot_book:
                # The book is keyed by unit objects; a key can be freed between
                # the M4 cleanup passes, so validity must be checked on the raw
                # key (a typed assignment from a freed instance is a hard error).
                if not is_instance_valid(unit_key):continue
                var unit:Node2D=unit_key
                if unit.team!=local_player_team:continue
                var entry:Dictionary=formation_slot_book[unit_key]
                var group_id:int=int(entry.get("group",-1))
                var tactic_name:=""
                if arranged_tactic_units.values().has(unit_key):
                        tactic_name=tactic_manager.get_active_tactic_for_unit(unit_key)
                if tactic_name!="":
                        draw_slots[unit_key]=entry
                        if not draw_names.has(group_id):
                                draw_names[group_id]={"name":_tactic_display_name(tactic_name),"center":unit.position,"count":0}
                        draw_names[group_id]["count"]=int(draw_names[group_id]["count"])+1
        if not draw_slots.is_empty():
                for group_id in draw_names:
                        var members:Array=draw_slots.keys()
                        var center:=Vector2.ZERO
                        var count:=0
                        for unit in members:
                                if int(formation_slot_book[unit].get("group",-1))==group_id:
                                        center+=unit.position
                                        count+=1
                        if count>0:
                                draw_names[group_id]["center"]=center/float(count)
        formation_overlay.call("refresh",draw_slots,draw_names)

func _tactic_display_name(tactic_id:String)->String:
        var names_map:={"volley_focus":"Volley Focus","pincer_flank":"Pincer","shielded_advance":"Shielded Advance","ambush_cover":"Ambush","breach_and_storm":"Breach & Storm","deep_raid":"Deep Raid","tower_support_defense":"Tower Support","last_stand_at_the_gate":"Last Stand","citadel_last_bastion":"Citadel","double_front_pressure":"Double Front","unbreakable_phalanx":"Phalanx","heavy_lancers_charge":"Lancer Charge","fighting_retreat":"Fighting Retreat","siege_escort":"Siege Escort","bait_flank":"Bait & Flank","vanguard_hold":"Vanguard"}
        return str(names_map.get(tactic_id,tactic_id))

# --- C3: selection info panel ---
func build_selection_panel()->void:
        selection_panel=PanelContainer.new()
        selection_panel.add_theme_stylebox_override("panel",make_panel_style())
        selection_panel.anchor_left=1.0
        selection_panel.anchor_right=1.0
        selection_panel.offset_left=-280.0
        selection_panel.offset_right=-8.0
        selection_panel.offset_top=56.0
        selection_panel.offset_bottom=112.0
        selection_panel.z_index=90
        hud.add_child(selection_panel)
        var box:=VBoxContainer.new()
        selection_panel.add_child(box)
        selection_info_label=Label.new()
        selection_info_label.add_theme_font_size_override("font_size",12)
        box.add_child(selection_info_label)
        rally_button=Button.new()
        rally_button.text="Rally!"
        rally_button.visible=false
        rally_button.pressed.connect(func():
                if selected.size()==1 and is_instance_valid(selected[0]):
                        activate_general_rally(selected[0]))
        box.add_child(rally_button)
        selection_panel.visible=false

func update_selection_panel()->void:
        if selection_panel==null:return
        var text:=""
        var show_panel:=false
        if selected_building!=null and is_instance_valid(selected_building):
                show_panel=true
                if selected_building.is_upgrading:
                        text=I18NScript.tf("sel_building",[selected_building.building_type,selected_building.health,selected_building.max_health])+" - "+I18NScript.t("sel_upgrading")
                elif not selected_building.is_complete:
                        var progress:=int(100.0*float(selected_building.health)/maxf(1.0,float(selected_building.max_health)))
                        text=I18NScript.tf("sel_building",[selected_building.building_type,selected_building.health,selected_building.max_health])+" - "+I18NScript.tf("sel_building_site",[progress])
                else:
                        text=I18NScript.tf("sel_building",[selected_building.building_type,selected_building.health,selected_building.max_health])
        elif not selected.is_empty():
                show_panel=true
                text=I18NScript.tf("sel_units",[selected.size()])
                var first:Node2D=selected[0]
                if is_instance_valid(first):
                        if first.is_general and first.general_data!=null:
                                text+=" - "+I18NScript.t("sel_general")+": "+str(first.general_data.display_name)
                                # Phase 14: show the formations this general leads
                                # (the real, validated general<->tactic link).
                                var linked:=GeneralLeadershipScript.tactics_for_general(str(first.general_data.general_id))
                                if not linked.is_empty():
                                        var names:Array[String]=[]
                                        for linked_id in linked:names.append(GeneralLeadershipScript.tactic_display_name(linked_id))
                                        text+=" | "+I18NScript.t("sel_leads")+": "+", ".join(names)
                        elif first.soldier_data!=null:
                                text+=" - "+str(first.soldier_data.display_name)
                        if first.carried_amount>0.0:
                                text+=" | "+I18NScript.tf("sel_carrying",[int(first.carried_amount),I18NScript.t("res_"+str(first.carried_type))])
                # B1: the rally button follows a selected living general.
                if is_instance_valid(rally_button):
                        var general_ok:bool=selected.size()==1 and is_instance_valid(first) and bool(first.get("is_general")) and int(first.get("health"))>0
                        rally_button.visible=general_ok
                        if general_ok:
                                var cd:=int(ceil(float(rally_cooldowns.get(first.get_instance_id(),0.0))))
                                rally_button.text=("Rally! (%ds)" % cd) if cd>0 else "Rally!"
        selection_panel.visible=show_panel
        if show_panel:selection_info_label.text=text

# --- B2: technology overview ---
func toggle_tech_panel()->void:
        if is_instance_valid(tech_panel) and tech_panel.visible:
                tech_panel.visible=false
                return
        refresh_tech_panel()
        if is_instance_valid(tech_panel):tech_panel.visible=true

func refresh_tech_panel()->void:
        if not is_instance_valid(tech_panel):build_tech_panel()
        for child in tech_panel.get_node("TechList").get_children():
                child.queue_free()
        var list:VBoxContainer=tech_panel.get_node("TechList")
        var tc_level:=find_town_center_level()
        # PvP prep: the panel reports the LOCALLY CONTROLLED team's tech state.
        var tech_levels:Dictionary=team_building_upgrade_levels(local_player_team)
        var rows:=[["Town Center L2",tc_level>=2,tc_level>=2],
                ["Blacksmith path",team_blacksmith_path(local_player_team)!="",tc_level>=2],
                ["Watchtower range",int(tech_levels.get("Watchtower",1))>=2,tc_level>=2],
                ["Guard Tower +",int(tech_levels.get("Guard Tower",1))>=2,tc_level>=2],
                ["Healing Center L2 (medics)",int(tech_levels.get("Healing Center",1))>=2,tc_level>=2],
                ["Keep (stone attack)",false,tc_level>=2],
                ["Wall L2",get_wall_level()>=2,tc_level>=2]]
        for row in rows:
                var line:=Label.new()
                var state:=I18NScript.t("tech_available") if bool(row[1]) else I18NScript.t("tech_locked")
                line.text="%s - %s" % [row[0],state]
                line.add_theme_font_size_override("font_size",12)
                list.add_child(line)
        var hint:=Label.new()
        hint.text=I18NScript.t("tech_hint")
        hint.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
        list.add_child(hint)

func build_tech_panel()->void:
        tech_panel=PanelContainer.new()
        tech_panel.name="TechPanel"
        tech_panel.add_theme_stylebox_override("panel",make_panel_style())
        tech_panel.anchor_left=1.0
        tech_panel.anchor_right=1.0
        tech_panel.offset_left=-330.0
        tech_panel.offset_right=-8.0
        tech_panel.offset_top=118.0
        tech_panel.offset_bottom=388.0
        tech_panel.z_index=250
        tech_panel.visible=false
        hud.add_child(tech_panel)
        var box:=VBoxContainer.new()
        tech_panel.add_child(box)
        var title:=Label.new()
        title.name="TechTitle"
        title.text=I18NScript.t("tech_title")
        title.add_theme_font_size_override("font_size",18)
        box.add_child(title)
        var scroll:=ScrollContainer.new()
        scroll.custom_minimum_size=Vector2(300,210)
        box.add_child(scroll)
        var list:=VBoxContainer.new()
        list.name="TechList"
        list.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        scroll.add_child(list)

# --- A4/D5: save, load, replay ---
func ui_save_game()->void:
        # FIX 9: Save/Load is not synchronized across a LAN session. A client
        # loading a different world (or the host replacing its authoritative
        # state) would instantly desynchronize the two devices, so the action
        # is refused with clear feedback while any session is running. The
        # offline flow is untouched.
        if mp!=null:
                help_label.text="Save/Load is unavailable during a LAN match"
                return
        if save_system.write_save(self):
                help_label.text=I18NScript.t("msg_saved")
                play_audio("click")
        else:
                help_label.text=I18NScript.t("msg_no_save")

func ui_load_game()->void:
        if mp!=null:
                help_label.text="Save/Load is unavailable during a LAN match"
                return
        var data:Dictionary=save_system.read_save()
        if data.is_empty():
                help_label.text=I18NScript.t("msg_no_save")
                return
        if save_system.load_from(self,data):
                refresh_frame_caches()
                help_label.text=I18NScript.t("msg_loaded")
                play_audio("build_done")
        else:
                help_label.text=I18NScript.t("msg_no_save")

func replay_last_match()->void:
        var info:Dictionary=save_system.read_last_match()
        if info.is_empty():
                help_label.text=I18NScript.t("msg_no_save")
                return
        help_label.text=I18NScript.tf("msg_replay",[int(info.get("seed",0))])
        apply_match_seed(int(info.get("seed",0)))
        enemy_difficulty=str(info.get("difficulty","Normal"))
        daynight_enabled=bool(info.get("daynight",false))
        decision_log.append({"t":0.0,"type":"replay","seed":match_seed})

func reset_general_managers()->void:
        general_manager.reset_states()
        enemy_general_manager.reset_states()
        register_general_definitions()

# --- Phase 13 HUD additions (kept out of create_hud to isolate conflicts) ---
func build_phase13_hud()->void:
        # Settings, Tech, Save/Load, Replay and Language now live in the
        # redesigned top bar (see _build_top_bar); only the selection info
        # panel (label + rally button) is built here.
        build_selection_panel()
