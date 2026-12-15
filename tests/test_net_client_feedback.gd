extends SceneTree

# FIX 9 - tactical UI feedback, client presentation and unsupported actions.
# Verifies with a full two-peer session:
#  1. an accepted client patrol / defend command echoes its overlay back so
#     the issuing client DRAWS the same overlay the host HUD shows, while the
#     client itself keeps NO local tactical state,
#  2. a rejected command tells the client why,
#  3. Save/Load is refused with clear feedback during a LAN match (client AND
#     host) while staying available offline,
#  4. day/night presentation and the power bar now run on the client
#     (the old early-return froze them at daylight with a dead bar).

const PORT := 47071
const MAX_TICKS := 4800

var host_session: Node = null
var client_session: Node = null
var host_game: Node = null
var client_game: Node = null
var tick := 0
var phase := 0
var failed := false

func fail(msg: String) -> void:
        push_error("Client feedback test failed: " + msg)
        failed = true
        quit(1)

func check(cond: bool, msg: String) -> bool:
        if not cond:
                fail(msg)
                return false
        return true

func make_session(holder_name: String, api_root: String) -> Node:
        var api := SceneMultiplayer.new()
        api.set("root_path", NodePath(api_root))
        set_multiplayer(api, NodePath(api_root))
        var holder := Node.new()
        holder.name = holder_name
        root.add_child(holder)
        var session := Node.new()
        session.name = "Net"
        session.set_script(load("res://scripts/net/net_session.gd"))
        holder.add_child(session)
        return session

func own_unit_id() -> int:
        return int(get_meta("soldier_id", -1))

func _initialize() -> void:
        host_session = make_session("MPHost", "/root/MPHost")
        client_session = make_session("MPClient", "/root/MPClient")

func _process(_delta: float) -> bool:
        tick += 1
        if failed:
                return true
        if tick > MAX_TICKS:
                fail("timeout in phase %d" % phase)
                return true
        match phase:
                0:
                        if tick == 1:
                                # Production host flow: request_match_config BEFORE
                                # host_game (the LAN menu does the same), so the
                                # session info carries daynight=true to the client.
                                host_session.request_match_config(4242, true)
                                if not check(host_session.host_game(PORT), "host_game"):
                                        return true
                                if not check(client_session.join_game("127.0.0.1", PORT), "join_game"):
                                        return true
                                host_game = load("res://scenes/main.tscn").instantiate()
                                host_game.set("mp_session_path_override", "/root/MPHost/Net")
                                root.add_child(host_game)
                                client_game = load("res://scenes/main.tscn").instantiate()
                                client_game.set("mp_session_path_override", "/root/MPClient/Net")
                                root.add_child(client_game)
                                phase = 1
                1:
                        if tick % 20 == 0 and client_session.role == client_session.Role.ROLE_CLIENT_CONFIG \
                                        and client_game != null and is_instance_valid(client_game):
                                client_game.mp.call("notify_client_world_ready")
                        if host_session.role == host_session.Role.ROLE_IN_MATCH \
                                        and client_session.role == client_session.Role.ROLE_IN_MATCH:
                                phase = 15
                15:
                        # Patrol/defend are COMBAT commands (selected_combat_units
                        # filters soldiers), so the client team first recruits a
                        # soldier through the Host - same flow as test_net_commands.
                        if tick % 30 != 0:
                                return false
                        host_game.team_add_population_cap(1, 2)
                        client_session.client_send_command("recruit", {"unit": "light_infantry"}, [])
                        set_meta("recruit_tick", tick)
                        phase = 16
                16:
                        if tick - int(get_meta("recruit_tick")) > 180:
                                var soldier_id := -1
                                for unit in host_game.units:
                                        if is_instance_valid(unit) and unit.team == 1 and unit.soldier_data != null:
                                                soldier_id = int(unit.get("net_id"))
                                                break
                                if not check(soldier_id >= 0, "team-1 soldier recruited through the Host"):
                                        return true
                                set_meta("soldier_id", soldier_id)
                                phase = 2
                2:
                        if tick % 30 != 0:
                                return false
                        # 1a: patrol command acceptance echo.
                        var route_a: Vector2 = client_game.grid_to_screen(Vector2i(31, 31))
                        var route_b: Vector2 = client_game.grid_to_screen(Vector2i(31, 25))
                        client_session.client_send_command("patrol", {"a": route_a, "b": route_b}, [own_unit_id()])
                        set_meta("patrol_a", route_a)
                        set_meta("patrol_b", route_b)
                        set_meta("patrol_tick", tick)
                        phase = 3
                3:
                        if tick - int(get_meta("patrol_tick")) > 180:
                                if not check(not host_game._active_patrol_by_team.get(1, {}).is_empty(),
                                                "host accepted the team-1 patrol (authoritative state)"):
                                        return true
                                if not check(client_game._active_patrol_by_team.get(1, {}).is_empty(),
                                                "client holds NO local patrol tactical state"):
                                        return true
                                var overlay: Node = client_game.patrol_route_overlay
                                if not check(overlay != null and is_instance_valid(overlay) and bool(overlay.get("route_visible")),
                                                "client drew its patrol route overlay from the echo"):
                                        return true
                                if not check(overlay.get("point_a") == get_meta("patrol_a") and overlay.get("point_b") == get_meta("patrol_b"),
                                                "client overlay shows the accepted route pins"):
                                        return true
                                print("PASS: patrol acceptance echo draws the client overlay without local state")
                                phase = 4
                4:
                        if tick % 30 != 0:
                                return false
                        # 1b: defend command acceptance echo.
                        client_session.client_send_command("defend", {"pos": client_game.grid_to_screen(Vector2i(33, 21))}, [own_unit_id()])
                        set_meta("defend_tick", tick)
                        phase = 5
                5:
                        if tick - int(get_meta("defend_tick")) > 180:
                                if not check(not host_game._active_defend_zone_by_team.get(1, {}).is_empty(),
                                                "host accepted the team-1 defend zone"):
                                        return true
                                var overlay: Node = client_game.defend_zone_overlay
                                if not check(overlay != null and is_instance_valid(overlay) and bool(overlay.get("zone_visible")),
                                                "client drew its defend zone overlay from the echo"):
                                        return true
                                print("PASS: defend acceptance echo draws the client overlay")
                                phase = 6
                6:
                        if tick % 30 != 0:
                                return false
                        # 2: rejected command feedback - ordering a HOST-owned unit
                        # must fail and tell the client why.
                        var hostile_id := -1
                        for unit in host_game.units:
                                if is_instance_valid(unit) and unit.team == 0 and int(unit.get("net_id")) >= 0:
                                        hostile_id = int(unit.get("net_id"))
                                        break
                        if not check(hostile_id >= 0, "host-owned unit id found"):
                                return true
                        client_session.client_send_command("order", {"pos": host_game.grid_to_screen(Vector2i(10, 10))}, [hostile_id])
                        set_meta("reject_tick", tick)
                        phase = 7
                7:
                        if tick - int(get_meta("reject_tick")) > 180:
                                var text: String = str(client_game.help_label.text)
                                if not check(text.find("rejected") >= 0,
                                                "client sees the rejection feedback (got '%s')" % text):
                                        return true
                                print("PASS: rejected command feedback reaches the client")
                                phase = 8
                8:
                        if tick % 30 != 0:
                                return false
                        # 3: Save/Load refused during the LAN match (both sides).
                        client_game.ui_save_game()
                        if not check(str(client_game.help_label.text).find("unavailable") >= 0,
                                        "client Save refused during the match"):
                                return true
                        client_game.ui_load_game()
                        if not check(str(client_game.help_label.text).find("unavailable") >= 0,
                                        "client Load refused during the match"):
                                return true
                        host_game.ui_save_game()
                        if not check(str(host_game.help_label.text).find("unavailable") >= 0,
                                        "host Save refused during the match"):
                                return true
                        host_game.ui_load_game()
                        if not check(str(host_game.help_label.text).find("unavailable") >= 0,
                                        "host Load refused during the match"):
                                return true
                        print("PASS: Save/Load refused with clear feedback during a LAN match")
                        phase = 9
                9:
                        if tick % 30 != 0:
                                return false
                        # 4a: day/night presentation runs on the client.
                        if not check(float(client_game.daynight_time) > 0.0,
                                        "client day/night clock advanced (got %.2f)" % float(client_game.daynight_time)):
                                return true
                        print("PASS: day/night presentation runs on the client")
                        phase = 10
                10:
                        if tick % 30 != 0:
                                return false
                        # 4b: the power bar updates on the client.
                        var bar: Control = client_game.power_bar
                        if not check(bar != null and is_instance_valid(bar), "client power bar exists"):
                                return true
                        var label: Label = bar.get("ratio_label")
                        if not check(label != null and is_instance_valid(label) and str(label.text) != "",
                                        "client power bar percentages refreshed"):
                                return true
                        print("PASS: power bar updates on the client")
                        print("Client feedback tests: PASS")
                        quit(0)
                        return true
        return false
