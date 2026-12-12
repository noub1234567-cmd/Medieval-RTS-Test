extends SceneTree

# E9 (phase 20): the live battle-flow interface. The power bar splits
# proportionally to both sides' strength, unit deaths are logged with their
# positions, a collapsing wing raises a cooldown-guarded alert, and the volley
# outcome (complete vs dissolved below 6) reaches the toast stack.

func fail(message:String)->void:
	push_error("Battle-flow interface test failed: "+message)
	quit(1)

func make(game:Node,team:int,data:Resource,pos:Vector2)->Node2D:
	var unit:Node2D=load("res://scenes/unit.tscn").instantiate()
	game.add_child(unit)
	unit.set_team(team)
	unit.apply_soldier_data(data)
	game.units.append(unit)
	unit.position=pos
	return unit

func _initialize()->void:
	var game:Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	game.enemy_enabled=false
	game.player_auto_attack=false
	# 1. The power bar exists on the HUD and splits proportionally.
	var bar:Control=game.power_bar
	if bar==null:return fail("the power bar must be created with the HUD")
	bar.call("update_strengths",300.0,100.0)
	var blue:ColorRect=bar.get("blue_rect")
	if absf(float(blue.size.x)/340.0-0.75)>0.01:
		return fail("300 vs 100 strength must split the bar 75/25")
	var label:Label=bar.get("ratio_label")
	if not str(label.text).contains("75"):
		return fail("the ratio label must show the leading percentage")
	# 2. Live update path sums both sides' strength.
	var ally:Node2D=make(game,0,game.ARCHER_DATA,Vector2(200,120))
	var foe:Node2D=make(game,1,game.ARCHER_DATA,Vector2(80,0))
	game.update_power_bar()
	if str(label.text)=="50%  -  50%":
		return fail("the bar must react to the spawned armies")
	# 3. Deaths are position-stamped in the decision log.
	var log_size:int=game.decision_log.size()
	ally.take_damage(9999)
	if game.decision_log.size()!=log_size+1:
		return fail("a unit death must append one decision-log entry")
	var entry:Dictionary=game.decision_log.back()
	if str(entry["type"])!="unit_death" or int(entry["team"])!=0:
		return fail("the death entry carries its type and team")
	if float(entry["x"])==0.0 and float(entry["y"])==0.0:
		return fail("the death entry carries its position")
	# 4. Collapsing wing: three clustered deaths left of the Town Center raise
	# one cooldown-guarded toast.
	var monitor:RefCounted=load("res://scripts/battle_flow_monitor.gd").new()
	var tc:Node2D=monitor.call("find_town_center",game)
	if tc==null:return fail("the player Town Center anchors the wing sides")
	game.sim_time=100.0
	var left_x:float=tc.position.x-300.0
	for i in range(3):
		game.decision_log.append({"t":99.0+float(i)*0.5,"type":"unit_death","team":0,"x":left_x+float(i)*20.0,"y":tc.position.y})
	monitor.call("scan_recent_deaths",game)
	if game.alert_center.cooldowns.has("wing_left"):
		pass
	else:
		return fail("a clustered left-wing collapse must raise the wing_left alert")
	var found:=false
	for toast in game.alert_center.toasts:
		if str(toast["text"]).contains("LEFT") or str(toast["text"]).contains("أيسر"):found=true
	if not found:return fail("the wing toast reaches the toast stack")
	# 5. Volley outcome alerts: dissolved below six vs completed clear.
	var survivors:Array=[]
	for i in range(5):
		var archer:Node2D=make(game,0,game.ARCHER_DATA,Vector2(400.0+float(i)*24.0,500.0))
		archer.volley_focus_managed=true
		survivors.append(archer)
	game.pending_volley_focus={"participants":survivors.duplicate(),"roster":survivors.duplicate()}
	game.finish_volley_focus("test dissolve")
	if not game.alert_center.cooldowns.has("volley_dissolved"):
		return fail("finishing with fewer than 6 soldiers raises the dissolved alert")
	for archer in survivors:
		if archer.volley_focus_managed:
			return fail("finish releases every surviving participant")
	print("Battle-flow interface tests: PASS")
	quit(0)
