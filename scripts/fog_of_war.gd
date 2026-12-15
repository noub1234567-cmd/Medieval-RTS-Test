extends Node2D

# Fog of war on the isometric grid. Each cell is hidden (0), explored (1) or visible now (2).
# Enemy units are only shown while their cell is visible; enemy buildings stay shown once explored.
#
# PvP prep: BOTH teams keep independent visibility and explored-map state,
# computed continuously from each team's own units and buildings. The public
# `state` / `explored` (and the query helpers) expose the ACTIVE PERSPECTIVE's
# pair; set_perspective() only switches which pair drives rendering and
# queries - it never recomputes or destroys the other team's data. The future
# multiplayer authority can therefore serve each client exactly its own team's
# visibility information.
#
# Performance (fog lag fix): update_fog() runs on the main thread every
# UPDATE_INTERVAL seconds, so the hot paths avoid per-cell allocations:
# - reveal() visits only the diamond-parity cells inside the vision radius
#   (the same set the old bounding-box scan produced) with hoisted scalars and
#   no temporary Vector2/Vector2i per cell;
# - the "snapshot before the pass" comparison goes through state.duplicate()
#   again (packed arrays alias their buffer on plain assignment in Godot 4.3,
#   so the previous reference-comparison variant never saw any change and the
#   world mesh froze after its first build);
# - rebuild_mesh() reuses one static vertex/index buffer for the whole grid and
#   only refills per-cell colors, keeping currently-visible cells as fully
#   transparent quads (rendered result identical to skipping them).

const HIDDEN:=0
const EXPLORED:=1
const VISIBLE:=2
const UPDATE_INTERVAL:=0.3
const HIDDEN_COLOR:=Color(0.03,0.03,0.05,0.96)
const EXPLORED_COLOR:=Color(0.03,0.03,0.05,0.5)
const TRANSPARENT_COLOR:=Color(0,0,0,0)
const UNIT_MIN_VISION:=200.0
const WORKER_VISION:=170.0
const SCOUT_VISION:=440.0
const BUILDING_VISION:={
        "Watchtower":330.0,"Beacon Tower":420.0,"Guard Tower":300.0,"Archer Tower":300.0,"Cannon Tower":300.0,
        "Keep":380.0,"Town Center":320.0
}
const DEFAULT_BUILDING_VISION:=210.0

var game:Node=null
var enabled:=true
# The team whose knowledge drives rendering and the public queries. Default 0
# keeps the classic PvE view byte-identical.
var perspective_team:int=0
# Multiplayer: when >= 0, update_fog() computes ONLY this team's pair (the
# client has no legitimate data about the hostile team, so computing the
# hostile pair from partially replicated units would be both wrong and
# useless). -1 keeps the classic both-teams pass.
var compute_team:int=-1
var grid:Vector2i=Vector2i(40,40)
# Independent per-team fog pairs (PvP prep). Index writes mutate the members
# in place; reveal() selects the pair once per team and writes through that
# alias (packed-array element writes are shared-buffer writes in Godot 4.3).
var state0:PackedByteArray=PackedByteArray()
var state1:PackedByteArray=PackedByteArray()
var explored0:PackedByteArray=PackedByteArray()
var explored1:PackedByteArray=PackedByteArray()
# Perspective-facing views of the ACTIVE team's pair (read-only for callers
# such as the minimap).
var state:PackedByteArray:
        get:
                return state0 if perspective_team==0 else state1
var explored:PackedByteArray:
        get:
                return explored0 if perspective_team==0 else explored1
# B6 (phase 13): night dims vision. The game drives this each sim tick from the
# day/night cycle; 1.0 means full daylight and every test default stays intact.
var vision_multiplier:=1.0
var mesh:ArrayMesh=null
# Static geometry shared by every mesh rebuild: cell diamonds never move, so
# only the per-cell colors change between passes. Visible cells stay in the
# buffers as fully transparent quads.
var base_vertices:PackedVector2Array=PackedVector2Array()
var base_indices:PackedInt32Array=PackedInt32Array()
var timer:=0.0
var dirty:=true
var half_w:=32.0
var half_h:=16.0

func setup(game_node:Node,grid_size:Vector2i,tile_w:float,tile_h:float)->void:
        game=game_node
        grid=grid_size
        half_w=tile_w*0.5
        half_h=tile_h*0.5
        state0.resize(grid.x*grid.y)
        state1.resize(grid.x*grid.y)
        explored0.resize(grid.x*grid.y)
        explored1.resize(grid.x*grid.y)
        base_vertices=PackedVector2Array()
        base_indices=PackedInt32Array()
        z_index=45
        update_fog()

func cell_index(cell:Vector2i)->int:
        return cell.y*grid.x+cell.x

func in_grid(cell:Vector2i)->bool:
        return cell.x>=0 and cell.y>=0 and cell.x<grid.x and cell.y<grid.y

func world_cell(pos:Vector2)->Vector2i:
        var sx:=pos.x/half_w
        var sy:=pos.y/half_h
        return Vector2i(roundi((sx+sy)/2.0),roundi((sy-sx)/2.0))

func is_visible_at(pos:Vector2)->bool:
        if not enabled:return true
        var cell:=world_cell(pos)
        return in_grid(cell) and state[cell_index(cell)]==VISIBLE

func is_explored_at(pos:Vector2)->bool:
        if not enabled:return true
        var cell:=world_cell(pos)
        return in_grid(cell) and explored[cell_index(cell)]==1

# Team-specific queries (multiplayer authority + privacy filter): read the
# requested team's pair directly instead of the perspective-facing views.
func is_visible_for_team(pos:Vector2,team:int)->bool:
        if not enabled:return true
        var cell:=world_cell(pos)
        if not in_grid(cell):return false
        var index:=cell_index(cell)
        var team_state:=state0 if team==0 else state1
        return team_state[index]==VISIBLE

func is_explored_for_team(pos:Vector2,team:int)->bool:
        if not enabled:return true
        var cell:=world_cell(pos)
        if not in_grid(cell):return false
        var index:=cell_index(cell)
        var team_explored:=explored0 if team==0 else explored1
        return team_explored[index]==1

func set_enabled(value:bool)->void:
        enabled=value
        update_fog()

func set_perspective(team:int)->void:
        if team==perspective_team:return
        perspective_team=team
        # No recomputation or destruction: both teams' pairs are maintained
        # continuously by update_fog(); this only re-renders the new perspective.
        update_fog()

func vision_radius_for_unit(unit:Node2D)->float:
        var radius:=0.0
        if unit.soldier_data==null:radius=WORKER_VISION
        elif unit.soldier_data.unit_id=="scout":radius=SCOUT_VISION
        else:radius=maxf(UNIT_MIN_VISION,unit.detection_range)
        return radius*vision_multiplier

func reveal(center:Vector2,radius:float,seen:Dictionary,team:int)->void:
        var origin:=world_cell(center)
        var key:=Vector3i(origin.x,origin.y,int(radius))
        if seen.has(key):return
        seen[key]=true
        var max_u:=int(ceil(radius/half_w))
        var max_v:=int(ceil(radius/half_h))
        var radius_squared:=radius*radius
        # Hot loop: hoisted per-team arrays and scalars, diamond-parity
        # stepping (only (u+v) even cells exist, so odd columns are never
        # visited instead of being skipped) and scalar distance math with the
        # exact same operation order as the old Vector2.length_squared(). The
        # visited cell set and the written values are identical to the
        # previous bounding-box scan.
        var state_arr:=state0 if team==0 else state1
        var explored_arr:=explored0 if team==0 else explored1
        var origin_x:=origin.x
        var origin_y:=origin.y
        var grid_x:=grid.x
        var grid_y:=grid.y
        var hw:=half_w
        var hh:=half_h
        var r2:=radius_squared
        for u in range(-max_u,max_u+1):
                var du:=float(u)*hw
                var du2:=du*du
                var v_start:=-max_v
                if (u+v_start)%2!=0:v_start+=1
                for v in range(v_start,max_v+1,2):
                        var dv:=float(v)*hh
                        if du2+dv*dv>r2:continue
                        var cx:=origin_x+(u+v)/2
                        var cy:=origin_y+(v-u)/2
                        if cx<0 or cy<0 or cx>=grid_x or cy>=grid_y:continue
                        var index:=cy*grid_x+cx
                        state_arr[index]=VISIBLE
                        explored_arr[index]=1

func update_fog()->void:
        if game==null:return
        if not enabled:
                for i in state0.size():state0[i]=VISIBLE
                for i in state1.size():state1[i]=VISIBLE
                mesh=null
                queue_redraw()
                apply_enemy_visibility()
                return
        # Snapshot the ACTIVE pair BEFORE the pass. packed arrays alias their
        # buffer on plain assignment, so the snapshot must be a real copy for
        # the comparison below to notice any change (frozen-mesh regression).
        var previous:=state.duplicate()
        # Both teams' visibility is computed from their OWN units and buildings.
        # The client (compute_team >= 0) skips the hostile pass entirely: its
        # hostile unit set is partial (privacy-filtered replication), so any
        # hostile pair it could compute here would be meaningless anyway.
        for team in [0,1]:
                if compute_team>=0 and team!=compute_team:continue
                if team==0:
                        for i in state0.size():state0[i]=EXPLORED if explored0[i]==1 else HIDDEN
                else:
                        for i in state1.size():state1[i]=EXPLORED if explored1[i]==1 else HIDDEN
                var seen:={}
                for unit in game.units:
                        if is_instance_valid(unit) and unit.team==team and unit.health>0:reveal(unit.position,vision_radius_for_unit(unit),seen,team)
                for structure in game.team_buildings(team):
                        if is_instance_valid(structure) and structure.health>0 and structure.is_complete and not structure.is_terrain_work():
                                reveal(structure.position,float(BUILDING_VISION.get(structure.building_type,DEFAULT_BUILDING_VISION))*vision_multiplier,seen,team)
        if previous!=state or mesh==null:
                rebuild_mesh()
        apply_enemy_visibility()

func apply_enemy_visibility()->void:
        for unit in game.units:
                if is_instance_valid(unit) and unit.team!=perspective_team:unit.visible=is_visible_at(unit.position)
        for structure in game.team_buildings(1-perspective_team):
                # Traps manage their own camouflage visibility.
                if is_instance_valid(structure) and not structure.is_trap():structure.visible=is_explored_at(structure.position)

func build_base_geometry()->void:
        # One-time static buffers: every cell contributes its (slightly
        # oversized) diamond quad so neighbouring diamonds overlap without
        # seams, plus two triangles. Vertex positions never change.
        var count:=grid.x*grid.y
        base_vertices=PackedVector2Array()
        base_indices=PackedInt32Array()
        base_vertices.resize(count*4)
        base_indices.resize(count*6)
        var vi:=0
        var ii:=0
        for y in grid.y:
                for x in grid.x:
                        var center:=Vector2(float(x-y)*half_w,float(x+y)*half_h)
                        base_vertices[vi]=center+Vector2(0,-half_h-1.0)
                        base_vertices[vi+1]=center+Vector2(half_w+1.0,0)
                        base_vertices[vi+2]=center+Vector2(0,half_h+1.0)
                        base_vertices[vi+3]=center+Vector2(-half_w-1.0,0)
                        base_indices[ii]=vi
                        base_indices[ii+1]=vi+1
                        base_indices[ii+2]=vi+2
                        base_indices[ii+3]=vi
                        base_indices[ii+4]=vi+2
                        base_indices[ii+5]=vi+3
                        vi+=4
                        ii+=6

func rebuild_mesh()->void:
        if base_vertices.is_empty():build_base_geometry()
        # Per-rebuild work is a flat color fill over the static buffers.
        # Visible cells keep their quads fully transparent - identical output
        # to the old skip-visible geometry, without rebuilding vertices each pass.
        var colors:=PackedColorArray()
        colors.resize(base_vertices.size())
        var s:=state
        var ci:=0
        for y in grid.y:
                var row:=y*grid.x
                for x in grid.x:
                        var value:=s[row+x]
                        var color:=EXPLORED_COLOR if value==EXPLORED else HIDDEN_COLOR
                        if value==VISIBLE:color=TRANSPARENT_COLOR
                        colors[ci]=color
                        colors[ci+1]=color
                        colors[ci+2]=color
                        colors[ci+3]=color
                        ci+=4
        mesh=ArrayMesh.new()
        if not colors.is_empty():
                var arrays:=[]
                arrays.resize(Mesh.ARRAY_MAX)
                arrays[Mesh.ARRAY_VERTEX]=base_vertices
                arrays[Mesh.ARRAY_COLOR]=colors
                arrays[Mesh.ARRAY_INDEX]=base_indices
                mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
        queue_redraw()

func _draw()->void:
        if enabled and mesh!=null and mesh.get_surface_count()>0:draw_mesh(mesh,null)

func _process(delta:float)->void:
        timer-=delta
        if timer>0.0:return
        timer=UPDATE_INTERVAL
        update_fog()
