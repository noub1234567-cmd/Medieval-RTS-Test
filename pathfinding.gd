extends RefCounted
# A* pathfinding and blocked-cell cache extracted from game.gd. All state
# (queue, budget, cache, building/tree lists) is accessed via `game`.
var game:Node2D

func request_path(unit:Node2D,to_pos:Vector2)->void:
	if not game.pathfinding_queue.has(unit):
		game.pathfinding_queue.append(unit)
	unit.pending_path_destination=to_pos

func process_pathfinding_queue()->void:
	var count=min(game.pathfinding_budget,game.pathfinding_queue.size())
	for i in range(count):
		var unit=game.pathfinding_queue.pop_front()
		if is_instance_valid(unit):
			unit.execute_pending_path()

func stamp_blocked_cells(center_pos:Vector2,radius:float)->void:
	var center_cell=game.world_to_grid(center_pos)
	for dx in range(-3,4):
		for dy in range(-3,4):
			var cell=center_cell+Vector2i(dx,dy)
			if cell.x<0 or cell.y<0 or cell.x>=game.GRID.x or cell.y>=game.GRID.y:continue
			if game.grid_to_screen(cell).distance_to(center_pos)<radius:
				game.blocked_cell_cache[cell]=true

func refresh_blocked_cell_cache()->void:
	# Rebuilt at most once per frame, only when pathfinding actually asks for it.
	var frame=Engine.get_process_frames()
	if game.blocked_cell_cache_frame==frame:return
	game.blocked_cell_cache_frame=frame
	game.blocked_cell_cache.clear()
	for b in game.buildings:
		if is_instance_valid(b) and b.health>0 and not b.is_passable():stamp_blocked_cells(b.position,42.0)
	for b in game.enemy_buildings:
		if is_instance_valid(b) and b.health>0 and not b.is_passable():stamp_blocked_cells(b.position,42.0)
	for t in game.tree_positions:
		stamp_blocked_cells(t,30.0)

func is_cell_blocked(cell:Vector2i,mover:Node2D)->bool:
	if cell.x<0 or cell.y<0 or cell.x>=game.GRID.x or cell.y>=game.GRID.y:return true
	refresh_blocked_cell_cache()
	if game.blocked_cell_cache.has(cell):return true
	# Units are dynamic: do not bake their temporary positions into A* paths.
	# Soft separation and local steering are handled during movement instead.
	return false

func find_path_basic(start_pos:Vector2,end_pos:Vector2,mover:Node2D)->PackedVector2Array:
	var start=game.world_to_grid(start_pos)
	var finish=game.world_to_grid(end_pos)
	if start==finish:return PackedVector2Array([end_pos])
	# Keep the search local to a small rectangle around the order.
	var margin=8
	var min_x=max(0,min(start.x,finish.x)-margin)
	var max_x=min(game.GRID.x-1,max(start.x,finish.x)+margin)
	var min_y=max(0,min(start.y,finish.y)-margin)
	var max_y=min(game.GRID.y-1,max(start.y,finish.y)+margin)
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
	if not came_from.has(finish):return PackedVector2Array([end_pos])
	var cells:Array[Vector2i]=[]
	var cell=finish
	while cell!=start:
		cells.push_front(cell)
		if not came_from.has(cell):break
		cell=came_from[cell]
	var points=PackedVector2Array()
	for cell_point in cells:
		points.append(game.grid_to_screen(cell_point))
	points.append(end_pos)
	return points

func find_path(start_pos:Vector2,end_pos:Vector2,mover:Node2D,reserve_gate:bool=true)->PackedVector2Array:
	var base_route=find_path_basic(start_pos,end_pos,mover)
	var base_clear=is_route_clear(start_pos,base_route,mover)
	var best_route=base_route if base_clear else PackedVector2Array()
	var best_gate:Node2D=null
	if not base_clear and mover!=null and mover.team==0:
		var gate_candidates:Array[Node2D]=[]
		for gate in game.buildings:
			if not is_instance_valid(gate) or not gate.is_gate or gate.team!=0 or gate.health<=0 or not gate.is_complete or gate.gate_mode=="closed":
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
			var start_side=signf(start_local.y)
			var approach:Vector2=gate.to_global(Vector2(0.0,start_side*52.0))
			var exit_point:Vector2=gate.to_global(Vector2(0.0,-start_side*52.0))
			var was_open:bool=gate.gate_is_open
			gate.gate_is_open=true
			game.blocked_cell_cache.clear()
			game.blocked_cell_cache_frame=-1
			var approach_route=find_path_basic(start_pos,approach,mover)
			var exit_route=find_path_basic(exit_point,end_pos,mover)
			var candidate_clear=is_route_clear(start_pos,approach_route,mover)
			candidate_clear=candidate_clear and is_route_clear(approach,PackedVector2Array([exit_point]),mover)
			candidate_clear=candidate_clear and is_route_clear(exit_point,exit_route,mover)
			gate.gate_is_open=was_open
			game.blocked_cell_cache.clear()
			game.blocked_cell_cache_frame=-1
			if candidate_clear:
				best_route=PackedVector2Array()
				for point in approach_route:
					best_route.append(point)
				best_route.append(exit_point)
				for point in exit_route:
					best_route.append(point)
				best_gate=gate
				break
	if reserve_gate and mover!=null and mover.team==0:
		if best_gate==null and base_clear:
			best_gate=find_gate_crossed_by_route(start_pos,best_route)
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
	var previous=start_pos
	for waypoint in points:
		var segment_length=previous.distance_to(waypoint)
		var sample_count:int=maxi(1,int(ceil(segment_length/12.0)))
		for sample_index in range(1,sample_count+1):
			var sample_pos=previous.lerp(waypoint,float(sample_index)/float(sample_count))
			if is_route_point_blocked(sample_pos):
				return false
		previous=waypoint
	return true

func is_route_point_blocked(pos:Vector2)->bool:
	for structure in game.buildings:
		if is_instance_valid(structure) and structure.health>0 and not structure.is_passable() and pos.distance_to(structure.position)<34.0:
			return true
	for structure in game.enemy_buildings:
		if is_instance_valid(structure) and structure.health>0 and not structure.is_passable() and pos.distance_to(structure.position)<34.0:
			return true
	for tree_pos in game.tree_positions:
		if pos.distance_to(tree_pos)<26.0:
			return true
	return false

func route_length(start_pos:Vector2,points:PackedVector2Array)->float:
	var total=0.0
	var previous=start_pos
	for waypoint in points:
		total+=previous.distance_to(waypoint)
		previous=waypoint
	return total

func find_gate_crossed_by_route(start_pos:Vector2,points:PackedVector2Array)->Node2D:
	var previous=start_pos
	for waypoint in points:
		for gate in game.buildings:
			if not is_instance_valid(gate) or not gate.is_gate or gate.team!=0 or gate.health<=0:
				continue
			var local_start:Vector2=(previous-gate.position).rotated(-gate.rotation)
			var local_end:Vector2=(waypoint-gate.position).rotated(-gate.rotation)
			if local_start.y*local_end.y>0.0 or absf(local_start.y-local_end.y)<0.001:
				continue
			var ratio=clampf(-local_start.y/(local_end.y-local_start.y),0.0,1.0)
			if absf(lerpf(local_start.x,local_end.x,ratio))<=43.0:
				return gate
		previous=waypoint
	return null

func is_unit_position_blocked(pos:Vector2, mover:Node2D, attack_target:Node2D=null) -> bool:
	# Buildings block movement; the active target is exempt so game.units can approach it.
	for structure in game.buildings:
		if is_instance_valid(structure) and structure!=attack_target and structure.health>0 and not structure.is_passable() and pos.distance_to(structure.position)<34.0:
			return true
	for structure in game.enemy_buildings:
		if is_instance_valid(structure) and structure!=attack_target and structure.health>0 and not structure.is_passable() and pos.distance_to(structure.position)<34.0:
			return true
	# Trees are solid obstacles for movement.
	for tree_pos in game.tree_positions:
		if pos.distance_to(tree_pos)<26.0:
			return true
	# Unit collisions are soft: only prevent near-exact overlap, so crowds can flow past each other.
	for other in game.units:
		if is_instance_valid(other) and other!=mover and other.health>0 and pos.distance_to(other.position)<12.0:
			return true
	return false
