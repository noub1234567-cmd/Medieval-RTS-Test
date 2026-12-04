extends Node2D

# One small block of terrain tiles, baked into a single mesh (one draw command)
# instead of two draw commands per tile. Splitting the map into chunks still lets
# the engine skip every chunk that is outside the camera view.
var tile_width:float=64.0
var tile_height:float=32.0
var centers:PackedVector2Array=PackedVector2Array()
var colors:PackedColorArray=PackedColorArray()
var terrain_mesh:ArrayMesh

const OUTLINE_COLOR:=Color(0.12,0.18,0.1,0.24)
const OUTLINE_HALF_WIDTH:=0.5

func _ready()->void:
	terrain_mesh=build_mesh()
	queue_redraw()

func add_edge(vertices:PackedVector2Array,vertex_colors:PackedColorArray,indices:PackedInt32Array,from_point:Vector2,to_point:Vector2)->void:
	var direction:=(to_point-from_point).normalized()
	var normal:=Vector2(-direction.y,direction.x)*OUTLINE_HALF_WIDTH
	var start:=from_point
	var finish:=to_point
	var base:int=vertices.size()
	vertices.append(start+normal)
	vertices.append(finish+normal)
	vertices.append(finish-normal)
	vertices.append(start-normal)
	for k in range(4):
		vertex_colors.append(OUTLINE_COLOR)
	indices.append_array(PackedInt32Array([base,base+1,base+2,base,base+2,base+3]))

func build_mesh()->ArrayMesh:
	var half_width:float=tile_width/2.0
	var half_height:float=tile_height/2.0
	var vertices:=PackedVector2Array()
	var vertex_colors:=PackedColorArray()
	var indices:=PackedInt32Array()
	# Triangles are emitted tile by tile (fill, then outline) to keep the same
	# overlap order as drawing each tile on its own.
	for i in range(centers.size()):
		var center:Vector2=centers[i]
		var top:=center+Vector2(0,-half_height)
		var right:=center+Vector2(half_width,0)
		var bottom:=center+Vector2(0,half_height)
		var left:=center+Vector2(-half_width,0)
		var base:int=vertices.size()
		vertices.append(top)
		vertices.append(right)
		vertices.append(bottom)
		vertices.append(left)
		for k in range(4):
			vertex_colors.append(colors[i])
		indices.append_array(PackedInt32Array([base,base+1,base+2,base,base+2,base+3]))
		add_edge(vertices,vertex_colors,indices,top,right)
		add_edge(vertices,vertex_colors,indices,right,bottom)
		add_edge(vertices,vertex_colors,indices,bottom,left)
		add_edge(vertices,vertex_colors,indices,left,top)
	var arrays:Array=[]
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX]=vertices
	arrays[Mesh.ARRAY_COLOR]=vertex_colors
	arrays[Mesh.ARRAY_INDEX]=indices
	var mesh:=ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	return mesh

func _draw()->void:
	if terrain_mesh!=null:
		draw_mesh(terrain_mesh,null)
