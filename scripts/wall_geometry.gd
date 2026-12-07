extends RefCounted
# Wall preview geometry extracted from game.gd. Reads/writes game state via
# the `game` reference; behavior is identical to the original inline code.
const IsoMathScript = preload("res://scripts/iso_math.gd")

var game:Node2D

func get_wall_preview_angle()->float:
	return (game.wall_preview_end_pos-game.wall_preview_start_pos).angle()

func find_wall_anchor(pos:Vector2)->Dictionary:
	# Nearest existing wall end (preferred) or point along a wall within snapping range.
	var radius=game.WALL_SNAP_RADIUS/maxf(game.zoom_level,0.5)
	var best:Dictionary={}
	var best_distance=INF
	for wall in game.buildings:
		if not is_instance_valid(wall) or wall.team!=0 or wall.building_type!="Wall" or wall.health<=0:continue
		var axis=Vector2.RIGHT.rotated(wall.rotation)
		var wall_start:Vector2=wall.position-axis*game.WALL_HALF_LENGTH
		var wall_end:Vector2=wall.position+axis*game.WALL_HALF_LENGTH
		for end_point in [wall_start,wall_end]:
			var end_distance:float=pos.distance_to(end_point)
			if end_distance<=radius and end_distance<best_distance:
				best_distance=end_distance
				best={"pos":end_point,"wall":wall,"is_end":true}
	if not best.is_empty():return best
	for wall in game.buildings:
		if not is_instance_valid(wall) or wall.team!=0 or wall.building_type!="Wall" or wall.health<=0:continue
		var wall_axis=Vector2.RIGHT.rotated(wall.rotation)
		var a:Vector2=wall.position-wall_axis*game.WALL_HALF_LENGTH
		var b:Vector2=wall.position+wall_axis*game.WALL_HALF_LENGTH
		var ratio=clampf((pos-a).dot(wall_axis)/(2.0*game.WALL_HALF_LENGTH),0.0,1.0)
		var projected=a+wall_axis*(ratio*2.0*game.WALL_HALF_LENGTH)
		var line_distance=pos.distance_to(projected)
		if line_distance<=radius and line_distance<best_distance:
			best_distance=line_distance
			best={"pos":projected,"wall":wall,"is_end":false}
	return best

func add_wall_marker(marker_pos:Vector2,snapped_to_wall:bool)->void:
	var marker=Polygon2D.new()
	var points=PackedVector2Array()
	for k in range(12):
		var marker_angle=TAU*float(k)/12.0
		points.append(Vector2(cos(marker_angle),sin(marker_angle))*7.0)
	marker.polygon=points
	marker.position=marker_pos
	marker.z_index=25
	marker.color=Color(1.0,0.85,0.2,0.95) if snapped_to_wall else Color(1,1,1,0.85)
	game.add_child(marker)
	game.wall_preview_nodes.append(marker)

func calculate_wall_preview_positions()->Array[Vector2]:
	var positions:Array[Vector2]=[]
	var start_pos=game.wall_preview_start_pos
	var end_pos=game.wall_preview_end_pos
	var line_vector=end_pos-start_pos
	var line_length=line_vector.length()
	if line_length<0.01:
		positions.append(start_pos)
		return positions
	var direction=line_vector/line_length
	var angle=line_vector.angle()
	# When an end is joined to an existing wall, the segment's tip (not its centre) sits on the joint.
	if game.wall_preview_start_snapped:
		start_pos+=direction*game.WALL_HALF_LENGTH
	if game.wall_preview_end_snapped:
		end_pos-=direction*game.WALL_HALF_LENGTH
	line_vector=end_pos-start_pos
	if line_vector.dot(direction)<0.0:
		positions.append((game.wall_preview_start_pos+game.wall_preview_end_pos)*0.5)
		return positions
	line_length=line_vector.length()
	if line_length<0.01:
		positions.append(start_pos)
		return positions
	var wall_shape=PackedVector2Array([Vector2(0,-17),Vector2(33,0),Vector2(0,17),Vector2(-33,0)])
	var support_radius=0.0
	for vertex in wall_shape:
		support_radius=maxf(support_radius,vertex.rotated(angle).dot(direction))
	var center_spacing=maxf(1.0,2.0*support_radius)
	var segment_count=maxi(1,ceili(line_length/center_spacing))
	for i in range(segment_count+1):
		positions.append(start_pos+line_vector*(float(i)/float(segment_count)))
	return positions

func wall_connection_is_valid(wall_center:Vector2,wall_angle:float,existing_wall:Node2D)->bool:
	if not is_instance_valid(existing_wall) or existing_wall.health<=0 or existing_wall.building_type!="Wall" or existing_wall.team!=0:
		return false
	var candidate_axis=Vector2.RIGHT.rotated(wall_angle).normalized()
	var existing_axis=Vector2.RIGHT.rotated(existing_wall.rotation).normalized()
	var candidate_start=wall_center-candidate_axis*33.0
	var candidate_end=wall_center+candidate_axis*33.0
	var existing_start=existing_wall.position-existing_axis*33.0
	var existing_end=existing_wall.position+existing_axis*33.0
	var parallel_alignment=absf(candidate_axis.dot(existing_axis))
	var tolerance=game.WALL_CONNECTION_TOLERANCE
	# Nearly parallel walls may only continue end-to-end; side-by-side overlap stays invalid.
	if parallel_alignment>=cos(deg_to_rad(15.0)):
		return candidate_start.distance_to(existing_start)<=tolerance or candidate_start.distance_to(existing_end)<=tolerance or candidate_end.distance_to(existing_start)<=tolerance or candidate_end.distance_to(existing_end)<=tolerance
	# Any other angle (corner, diagonal, T): an end of one wall must touch the other wall's body or end.
	for endpoint in [candidate_start,candidate_end]:
		if IsoMathScript.distance_to_segment(endpoint,existing_start,existing_end)<=tolerance:
			return true
	for endpoint in [existing_start,existing_end]:
		if IsoMathScript.distance_to_segment(endpoint,candidate_start,candidate_end)<=tolerance:
			return true
	return false

func wall_segment_overlaps_building(wall_center:Vector2, wall_angle:float, building:Node2D)->bool:
	if not is_instance_valid(building) or building.health<=0:
		return false
	var wall_polygon=PackedVector2Array()
	var wall_local=PackedVector2Array([Vector2(0,-17),Vector2(33,0),Vector2(0,17),Vector2(-33,0)])
	for vertex in wall_local:
		wall_polygon.append(wall_center+vertex.rotated(wall_angle))
	var building_shape=building.get_node_or_null("Polygon2D") as Polygon2D
	if building_shape==null or building_shape.polygon.size()<3:
		var fallback_radius=58.0 if building.building_type=="Town Center" else 38.0
		return wall_center.distance_to(building.position)<fallback_radius+33.0
	var building_polygon=PackedVector2Array()
	for vertex in building_shape.polygon:
		building_polygon.append(game.to_local(building_shape.to_global(vertex)))
	return wall_polygons_overlap(wall_polygon,building_polygon)

func wall_polygons_overlap(a:PackedVector2Array,b:PackedVector2Array)->bool:
	if a.size()<3 or b.size()<3:
		return false
	for polygon in [a,b]:
		for i in range(polygon.size()):
			var edge:Vector2=polygon[(i+1)%polygon.size()]-polygon[i]
			if edge.length_squared()<0.0001:
				continue
			var axis=Vector2(-edge.y,edge.x).normalized()
			var min_a=INF
			var max_a=-INF
			var min_b=INF
			var max_b=-INF
			for point in a:
				var projection=point.dot(axis)
				min_a=minf(min_a,projection)
				max_a=maxf(max_a,projection)
			for point in b:
				var projection=point.dot(axis)
				min_b=minf(min_b,projection)
				max_b=maxf(max_b,projection)
			if max_a<=min_b or max_b<=min_a:
				return false
	return true

func wall_segment_overlaps_resource(wall_center:Vector2,wall_angle:float,node:Node2D)->bool:
	if not is_instance_valid(node) or node.amount<=0:
		return false
	var resource_shape=node.get_node_or_null("Polygon2D") as Polygon2D
	if resource_shape==null or resource_shape.polygon.size()<3:
		return wall_center.distance_to(node.position)<25.0+33.0
	var wall_polygon=PackedVector2Array()
	for vertex in PackedVector2Array([Vector2(0,-17),Vector2(33,0),Vector2(0,17),Vector2(-33,0)]):
		wall_polygon.append(wall_center+vertex.rotated(wall_angle))
	var resource_polygon=PackedVector2Array()
	for vertex in resource_shape.polygon:
		resource_polygon.append(game.to_local(resource_shape.to_global(vertex)))
	return wall_polygons_overlap(wall_polygon,resource_polygon)

func wall_segment_overlaps_tree(wall_center:Vector2,wall_angle:float,tree_position:Vector2)->bool:
	var wall_polygon=PackedVector2Array()
	for vertex in PackedVector2Array([Vector2(0,-17),Vector2(33,0),Vector2(0,17),Vector2(-33,0)]):
		wall_polygon.append(wall_center+vertex.rotated(wall_angle))
	var tree_polygon=PackedVector2Array()
	var tree_local=PackedVector2Array([Vector2(0,-22),Vector2(12,-6),Vector2(8,7),Vector2(0,12),Vector2(-8,7),Vector2(-12,-6)])
	var actual_tree_center=tree_position+Vector2(0,-10)
	for vertex in tree_local:
		tree_polygon.append(actual_tree_center+vertex)
	return wall_polygons_overlap(wall_polygon,tree_polygon)

func wall_segment_overlaps_unit(wall_center:Vector2,wall_angle:float,unit:Node2D)->bool:
	if not is_instance_valid(unit) or unit.health<=0 or unit.sheltered:
		return false
	var unit_body=unit.get_node_or_null("Body") as Polygon2D
	var wall_polygon=PackedVector2Array()
	var wall_local=PackedVector2Array([Vector2(0,-17),Vector2(33,0),Vector2(0,17),Vector2(-33,0)])
	for vertex in wall_local:
		wall_polygon.append(wall_center+vertex.rotated(wall_angle))
	if unit_body==null or unit_body.polygon.size()<3:
		return wall_center.distance_to(unit.position)<16.0+33.0
	var unit_polygon=PackedVector2Array()
	for vertex in unit_body.polygon:
		unit_polygon.append(game.to_local(unit_body.to_global(vertex)))
	return wall_polygons_overlap(wall_polygon,unit_polygon)

func update_wall_preview()->void:
	clear_wall_preview_nodes()
	if not game.wall_preview_mode or not game.wall_preview_has_start:return
	add_wall_marker(game.wall_preview_start_pos,game.wall_preview_start_snapped)
	if game.wall_preview_end_pos.distance_to(game.wall_preview_start_pos)>1.0:
		add_wall_marker(game.wall_preview_end_pos,game.wall_preview_end_snapped)
	var positions=calculate_wall_preview_positions()
	var angle=get_wall_preview_angle()
	var wall_polygon=PackedVector2Array([Vector2(0,-17),Vector2(33,0),Vector2(0,17),Vector2(-33,0)])
	var outline_points=PackedVector2Array([Vector2(0,-17),Vector2(33,0),Vector2(0,17),Vector2(-33,0),Vector2(0,-17)])
	var has_building_overlap=false
	var has_existing_wall_overlap=false
	var has_resource_overlap=false
	var has_tree_overlap=false
	var has_unit_overlap=false
	for pos in positions:
		var cell=game.world_to_grid(pos)
		if cell.x<0 or cell.y<0 or cell.x>=game.GRID.x or cell.y>=game.GRID.y:
			game.help_label.text="Wall preview exceeds map bounds"
			clear_wall_preview_nodes()
			return
		var segment_valid=true
		for building in game.buildings+game.enemy_buildings:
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
			for resource_node in game.resource_nodes:
				if wall_segment_overlaps_resource(pos,angle,resource_node):
					segment_valid=false
					has_resource_overlap=true
					break
		if segment_valid:
			for tree_position in game.tree_positions:
				if wall_segment_overlaps_tree(pos,angle,tree_position):
					segment_valid=false
					has_tree_overlap=true
					break
		if segment_valid:
			for unit in game.units:
				if wall_segment_overlaps_unit(pos,angle,unit):
					segment_valid=false
					has_unit_overlap=true
					break
		var ghost=Node2D.new()
		ghost.position=pos
		ghost.rotation=angle
		ghost.z_index=20
		var shape=Polygon2D.new()
		shape.name="Polygon2D"
		shape.polygon=wall_polygon
		shape.color=Color(0.2,0.85,1.0,0.55) if segment_valid else Color(1.0,0.08,0.08,0.62)
		ghost.add_child(shape)
		var outline=Line2D.new()
		outline.points=outline_points
		outline.width=2.0
		outline.default_color=Color(0.1,0.9,1.0,0.9) if segment_valid else Color(1.0,0.05,0.05,1.0)
		ghost.add_child(outline)
		game.add_child(ghost)
		game.wall_preview_nodes.append(ghost)
	if has_building_overlap:
		game.help_label.text="Invalid wall segments: overlapping a building"
	elif has_existing_wall_overlap:
		game.help_label.text="Invalid wall segments: overlapping an existing wall"
	elif has_resource_overlap:
		game.help_label.text="Invalid wall segments: overlapping a resource"
	elif has_tree_overlap:
		game.help_label.text="Invalid wall segments: overlapping a tree"
	elif has_unit_overlap:
		game.help_label.text="Invalid wall segments: overlapping a unit"
	else:
		game.help_label.text="Wall preview clear of all obstacles"

func clear_wall_preview_nodes()->void:
	for ghost in game.wall_preview_nodes:
		if is_instance_valid(ghost):ghost.queue_free()
	game.wall_preview_nodes.clear()

func cancel_wall_preview()->void:
	clear_wall_preview_nodes()
	game.wall_preview_mode=false
	game.wall_preview_has_start=false
	if is_instance_valid(game.preview_cancel_button):game.preview_cancel_button.queue_free()
	game.preview_cancel_button=null
	if is_instance_valid(game.wall_preview_confirm_button):game.wall_preview_confirm_button.queue_free()
	game.wall_preview_confirm_button=null
	game.help_label.text="Wall preview cancelled"

func wall_preview_positions_valid(positions:Array[Vector2],angle:float)->bool:
	if positions.is_empty():return false
	for pos in positions:
		var cell=game.world_to_grid(pos)
		if cell.x<0 or cell.y<0 or cell.x>=game.GRID.x or cell.y>=game.GRID.y:return false
		for building in game.buildings+game.enemy_buildings:
			if wall_segment_overlaps_building(pos,angle,building):
				if building.building_type=="Wall" and wall_connection_is_valid(pos,angle,building):
					continue
				return false
		for resource_node in game.resource_nodes:
			if wall_segment_overlaps_resource(pos,angle,resource_node):return false
		for tree_position in game.tree_positions:
			if wall_segment_overlaps_tree(pos,angle,tree_position):return false
		for unit in game.units:
			if wall_segment_overlaps_unit(pos,angle,unit):return false
	return true

func calculate_wall_cells(start_cell:Vector2i,end_cell:Vector2i)->Array[Vector2i]:
	# Snap the tapped endpoint to the closest of four straight screen-space grid directions.
	# Candidate directions are evaluated by their perpendicular screen-space error.
	var directions:Array[Vector2i]=[Vector2i(1,0),Vector2i(0,1),Vector2i(1,1),Vector2i(1,-1)]
	var target_screen=game.grid_to_screen(end_cell)-game.grid_to_screen(start_cell)
	var best_error=INF
	var best_direction=Vector2i(1,0)
	var best_steps=0
	for direction in directions:
		var screen_step=game.grid_to_screen(direction)
		var steps=roundi(target_screen.dot(screen_step)/screen_step.length_squared())
		var projected_cell=start_cell+direction*steps
		if projected_cell.x<0 or projected_cell.y<0 or projected_cell.x>=game.GRID.x or projected_cell.y>=game.GRID.y:
			continue
		var projected_screen=screen_step*steps
		var error=target_screen.distance_squared_to(projected_screen)
		if error<best_error:
			best_error=error
			best_direction=direction
			best_steps=steps
	var cells:Array[Vector2i]=[]
	cells.append(start_cell)
	if best_steps==0:return cells
	var signed_step=1 if best_steps>0 else -1
	for i in range(absi(best_steps)):
		cells.append(cells[-1]+best_direction*signed_step)
	return cells
