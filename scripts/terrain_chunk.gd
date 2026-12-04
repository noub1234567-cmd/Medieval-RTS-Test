extends Node2D

# One small block of terrain tiles. Keeping the map split into chunks lets the
# engine skip every chunk that is outside the camera view.
var tile_width:float=64.0
var tile_height:float=32.0
var centers:PackedVector2Array=PackedVector2Array()
var colors:PackedColorArray=PackedColorArray()

func _draw()->void:
	var half_width:float=tile_width/2.0
	var half_height:float=tile_height/2.0
	var outline_color:=Color(0.12,0.18,0.1,0.24)
	for i in range(centers.size()):
		var center:Vector2=centers[i]
		var top:=center+Vector2(0,-half_height)
		var right:=center+Vector2(half_width,0)
		var bottom:=center+Vector2(0,half_height)
		var left:=center+Vector2(-half_width,0)
		draw_colored_polygon(PackedVector2Array([top,right,bottom,left]),colors[i])
		draw_polyline(PackedVector2Array([top,right,bottom,left,top]),outline_color,1.0)
