extends RefCounted

# Ambush Cover: archers and infantry hidden beside a forest edge stay stationary for a
# short setup, then strike an approaching enemy with a critical first hit.
# Battlefield stealth rendering is left to the fog system; this script owns the
# stationary setup tracking and the one-time first-strike critical bonus.

const AMBUSHER_IDS:Array=["archer","light_infantry","heavy_infantry"]
const TREE_PROXIMITY:=90.0
const SETUP_TIME:=5.0
const APPROACH_RADIUS:=240.0
const FIRST_STRIKE_MULTIPLIER:=1.45

# Phase 14: Shadow Archer's general bonus (ambush_setup_time_seconds 2.0)
# shortens the setup while he leads ambush_cover for this detector's team.
# game.gd refreshes this from GeneralLeadership every frame; the default keeps
# the shipped 5s so standalone detector tests are untouched.
var setup_time:float=SETUP_TIME

# unit instance id -> accumulated stationary seconds beside a forest edge
var _stationary:Dictionary={}

# The team this detector works for (0 = player, 1 = enemy AI).
var own_team:int=0

func foe_team()->int:
        return 1-own_team

func _is_ambusher(unit:Variant)->bool:
        if unit==null or not is_instance_valid(unit):return false
        if int(unit.get("team"))!=own_team or int(unit.get("health"))<=0:return false
        var data:Variant=unit.get("soldier_data")
        return data!=null and AMBUSHER_IDS.has(str(data.get("unit_id")))

static func near_forest(unit:Node,tree_positions:Array)->bool:
        for tree_pos in tree_positions:
                if unit.position.distance_to(tree_pos)<=TREE_PROXIMITY:return true
        return false

# E8 (phase 19): bucket-accelerated forest proximity. The 128px tree buckets
# (built once by the game) cover the 90px proximity radius with a 3x3
# neighborhood, so a 1000-unit army stops paying unit-x-tree distance checks
# every frame. Falls back to the plain list when no bucket index exists.
func near_forest_indexed(unit:Node,tree_positions:Array,tree_bucket:Dictionary)->bool:
        if tree_bucket.is_empty():return near_forest(unit,tree_positions)
        var center:=Vector2i(int(floor(unit.position.x/128.0)),int(floor(unit.position.y/128.0)))
        for ox in range(-1,2):
                for oy in range(-1,2):
                        for tree_pos in tree_bucket.get(center+Vector2i(ox,oy),[]):
                                if unit.position.distance_to(tree_pos)<=TREE_PROXIMITY:return true
        return false

static func is_stationary(unit:Node)->bool:
        return not bool(unit.get("moving")) and not bool(unit.get("path_pending"))

# Accumulate stationary time for every candidate ambusher; movement or leaving the
# forest edge resets the setup.
func update(all_units:Array,tree_positions:Array,delta:float,tree_bucket:Dictionary={}) -> void:
        var seen:Dictionary={}
        for unit in all_units:
                if not _is_ambusher(unit):continue
                var id:int=unit.get_instance_id()
                seen[id]=true
                if not is_stationary(unit) or not near_forest_indexed(unit,tree_positions,tree_bucket):
                        _stationary.erase(id)
                        continue
                _stationary[id]=float(_stationary.get(id,0.0))+delta
        for id in _stationary.keys():
            if not seen.has(id):_stationary.erase(id)

func is_hidden(unit:Node)->bool:
        return float(_stationary.get(unit.get_instance_id(),0.0))>=setup_time

# Hidden units with an approaching enemy inside the trigger radius; [] otherwise.
func detect(all_units:Array,tree_positions:Array)->Array:
        var ambushers:Array=[]
        for unit in all_units:
                if _is_ambusher(unit) and is_hidden(unit):ambushers.append(unit)
        if ambushers.is_empty():return []
        for enemy in all_units:
                if not is_instance_valid(enemy) or int(enemy.get("team"))!=foe_team() or int(enemy.get("health"))<=0:continue
                if enemy.get("soldier_data")==null:continue
                for ambusher in ambushers:
                        if ambusher.position.distance_to(enemy.position)<=APPROACH_RADIUS:return ambushers
        return []
