class_name BattleFlowMonitor
extends RefCounted

const I18NScript := preload("res://scripts/i18n.gd")

# E9 (phase 20): live battle-flow alerts. Unit deaths are logged with their
# positions (see game.gd player_unit_died / enemy_unit_died); every 2
# simulated seconds this monitor sweeps the last 15 seconds of TEAM-0 deaths
# and looks for a collapsing wing - 3 or more soldiers falling inside a 160px
# cluster on the left, right or center relative to the player's Town Center.
# A cluster raises one player-facing toast with a 20s per-wing cooldown, so a
# prolonged collapse reads as one alert, not a siren.

const SAMPLE_EVERY := 2.0
const WINDOW_SECONDS := 15.0
const CLUSTER_RADIUS := 160.0
const CLUSTER_MIN := 3
const ALERT_COOLDOWN := 20.0

var next_sample: float = 0.0
var cooldowns: Dictionary = {}

func step(game: Node, delta: float) -> void:
        next_sample -= delta
        if next_sample > 0.0:return
        next_sample = SAMPLE_EVERY
        scan_recent_deaths(game)

func scan_recent_deaths(game: Node) -> void:
        var now := float(game.sim_time)
        # PvP prep: the monitor watches the LOCALLY CONTROLLED team's army, so
        # the same collapsing-wing detection serves both perspectives.
        var watched_team:int = int(game.get("local_player_team"))
        var deaths: Array = []
        # The decision log is chronological: walk it backwards and stop once the
        # window is behind us, so huge logs stay cheap to sweep.
        var log: Array = game.decision_log
        for index in range(log.size()-1, -1, -1):
                var entry: Dictionary = log[index]
                if float(entry.get("t", 0.0)) < now - WINDOW_SECONDS:break
                if str(entry.get("type")) != "unit_death":continue
                if int(entry.get("team")) != watched_team:continue
                deaths.append(entry)
        if deaths.size() < CLUSTER_MIN:return
        var tc: Node2D = find_town_center(game)
        for anchor in deaths:
                var cluster: Array = [anchor]
                for other in deaths:
                        if other == anchor:continue
                        if Vector2(anchor["x"], anchor["y"]).distance_to(Vector2(other["x"], other["y"])) <= CLUSTER_RADIUS:
                                cluster.append(other)
                if cluster.size() < CLUSTER_MIN:continue
                var center_x := 0.0
                for e in cluster:center_x += float(e["x"])
                center_x /= float(cluster.size())
                var wing := "center"
                if tc != null and center_x < tc.position.x - 120.0:wing = "left"
                elif tc != null and center_x > tc.position.x + 120.0:wing = "right"
                var ready: float = float(cooldowns.get(wing, -1.0))
                if now < ready:break
                cooldowns[wing] = now + ALERT_COOLDOWN
                var position_hint: Vector2 = Vector2(center_x, float(anchor["y"]))
                game.alert_center.push(I18NScript.tf("alert_wing_%s" % wing, [str(cluster.size())]), position_hint, Color(1.0,0.45,0.3), "wing_%s" % wing, 0.0, now)
                break

func find_town_center(game: Node) -> Node2D:
        # The friendly Town Center is the LOCAL team's (PvP prep) - previously
        # this always scanned the team-0 roster.
        var watched_team:int = int(game.get("local_player_team"))
        for building in game.team_buildings(watched_team):
                if is_instance_valid(building) and building.health > 0 and building.building_type == "Town Center":
                        return building
        return null
