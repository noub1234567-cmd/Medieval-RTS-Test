extends RefCounted
# Pure isometric-math helpers extracted from game.gd (no game state; parameters only).

const GRID := Vector2i(40, 40)
const TILE_W := 64.0
const TILE_H := 32.0

static func tile_color(x:int,y:int) -> Color:
	var v := float((x*17+y*31)%11)/100.0
	if (x+y)%9==0:
		return Color(0.28+v,0.39+v,0.2+v*0.5)
	return Color(0.23+v,0.42+v,0.22+v*0.5)

static func grid_to_screen(cell:Vector2i,tile_w:float=64.0,tile_h:float=32.0) -> Vector2:
	return Vector2((cell.x-cell.y)*tile_w/2.0,(cell.x+cell.y)*tile_h/2.0)

static func screen_to_world(p:Vector2,camera_offset:Vector2,zoom:float) -> Vector2:
	return (p-camera_offset)/zoom

static func world_to_grid(pos:Vector2)->Vector2i:
	var sx=pos.x/32.0
	var sy=pos.y/16.0
	return Vector2i(roundi((sx+sy)/2.0),roundi((sy-sx)/2.0))

static func is_position_inside_map(pos:Vector2,grid:Vector2i) -> bool:
	var cell=world_to_grid(pos)
	return cell.x>=0 and cell.y>=0 and cell.x<grid.x and cell.y<grid.y

static func snap_to_map_cell(pos:Vector2,grid:Vector2i) -> Vector2:
	var cell=world_to_grid(pos)
	cell.x=clampi(cell.x,0,grid.x-1)
	cell.y=clampi(cell.y,0,grid.y-1)
	return grid_to_screen(cell)

static func distance_to_segment(point:Vector2,a:Vector2,b:Vector2)->float:
	var ab:=b-a
	var length_squared:=ab.length_squared()
	if length_squared<0.001:return point.distance_to(a)
	var t:=clampf((point-a).dot(ab)/length_squared,0.0,1.0)
	return point.distance_to(a+ab*t)
