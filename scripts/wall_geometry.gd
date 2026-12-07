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
	positions: Array[Vector2]=[]
