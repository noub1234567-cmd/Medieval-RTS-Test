class_name Landmark
extends Node2D

# E2 (phase 17): neutral capturable map landmarks. Two kinds ship with this
# phase - "Shrine" (+8% attack damage for the owning team while held) and
# "Ruin" (+1 gold every 6s trickle for the owning team). A landmark starts
# neutral (team -1); any soldier standing inside CAPTURE_RADIUS flips its
# capture progress toward that soldier's team, and contested circles (units of
# both teams inside) pause progress instead of fighting over it. Ownership and
# every buff are bookkept by the game (scripts/game.gd) - this node only holds
# state, draws itself, and exposes try_capture/hold helpers so tests can drive
# it deterministically.

const CAPTURE_RADIUS := 70.0
const CAPTURE_SECONDS := 12.0
const TRICKLE_SECONDS := 12.0
const TRICKLE_GOLD := 1

var landmark_kind := "Shrine"
var team := -1
# Multiplayer: authoritative id assigned by the host session (-1 offline).
var net_id := -1
var capture_team := -1
var capture_progress := 0.0
var trickle_clock := 0.0
# Building-like facade: landmarks participate in health queries (arrows and
# melee can damage them) without being full production buildings.
var building_type := ""
var max_health := 400
var health := 400
var polygon: Polygon2D = null
var label: Label = null

func setup(kind: String, owner_team: int) -> void:
        landmark_kind = kind
        team = owner_team
        max_health = 400
        health = max_health
        building_type = landmark_kind
        _build_visuals()
        refresh_color()

func _build_visuals() -> void:
        polygon = Polygon2D.new()
        polygon.name = "LandmarkPolygon"
        if landmark_kind == "Shrine":
                polygon.polygon = PackedVector2Array([Vector2(0,-26),Vector2(20,-8),Vector2(14,16),Vector2(-14,16),Vector2(-20,-8)])
        else:
                polygon.polygon = PackedVector2Array([Vector2(-20,18),Vector2(-16,-6),Vector2(-4,-20),Vector2(12,-14),Vector2(20,4),Vector2(16,18)])
        polygon.color = Color(0.75,0.72,0.62)
        polygon.z_index = 1
        add_child(polygon)
        label = Label.new()
        label.name = "LandmarkLabel"
        label.text = landmark_kind
        label.position = Vector2(-34,-46)
        label.scale = Vector2(0.75,0.75)
        add_child(label)

func refresh_color() -> void:
        if polygon == null:return
        # Team-identity colors stay fixed (blue = team 0, red = team 1); only the
        # "(you)" label follows the LOCAL team's perspective (PvP prep).
        var owner_game:Node = get_parent()
        var perspective_team:int = 0
        if owner_game != null and owner_game.get("local_player_team") != null:
                perspective_team = int(owner_game.get("local_player_team"))
        if team == 0:polygon.color = Color(0.35,0.55,0.85)
        elif team == 1:polygon.color = Color(0.85,0.38,0.32)
        else:polygon.color = Color(0.75,0.72,0.62)
        if label != null:
                if team == perspective_team:label.text = "%s (you)" % landmark_kind
                elif team in [0,1]:label.text = "%s (enemy)" % landmark_kind
                else:label.text = "%s (neutral)" % landmark_kind

# Count the strongest capturing presence inside the radius. Returns the team
# that is gaining progress this frame, or -1 when contested/absent.
func capturing_team(units: Array) -> int:
        var inside := {0: 0, 1: 0}
        for unit in units:
                if not is_instance_valid(unit) or int(unit.get("health")) <= 0:continue
                if unit.get("soldier_data") == null:continue
                if position.distance_to(unit.position) > CAPTURE_RADIUS:continue
                var team_id := int(unit.get("team"))
                if inside.has(team_id):inside[team_id] += 1
        if inside[0] > 0 and inside[1] > 0:return -1
        if inside[0] > 0:return 0
        if inside[1] > 0:return 1
        return -1

func step_capture(delta: float, units: Array, game: Node) -> void:
        var present := capturing_team(units)
        if present < 0:
                return
        if present == team:
                if capture_progress > 0.0:
                        capture_progress = maxf(0.0, capture_progress - delta)
                return
        if capture_team != present:
                capture_team = present
                capture_progress = 0.0
        capture_progress += delta
        if capture_progress >= CAPTURE_SECONDS:
                var previous := team
                team = present
                capture_progress = 0.0
                capture_team = -1
                refresh_color()
                if game != null and game.has_method("on_landmark_captured"):
                        game.on_landmark_captured(self, previous)

func step_trickle(delta: float, game: Node) -> void:
        if team < 0 or landmark_kind != "Ruin":return
        trickle_clock += delta
        if trickle_clock >= TRICKLE_SECONDS:
                trickle_clock -= TRICKLE_SECONDS
                if game != null and game.has_method("on_landmark_trickle"):
                        game.on_landmark_trickle(self)
