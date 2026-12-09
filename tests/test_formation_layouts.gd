extends SceneTree

# Formation Layout geometry tests: every tactic deployment from the 16-tactic field
# guide is verified as pure math (no game scene needed) — rank depths, lateral
# spacing, facing direction and unit coverage.

const Layouts = preload("res://scripts/formation_layouts.gd")

var checks := 0
var failures := 0

func fail(message:String)->void:
        failures += 1
        push_error("Formation layouts test failed: "+message)

func expect(condition:bool,message:String)->void:
        checks += 1
        if not condition:fail(message)

class FakeUnit extends RefCounted:
        var position:Vector2
        var id:String
        func _init(pos:Vector2,unit_id:String="trooper"):
                position=pos
                id=unit_id
        func _get(property:StringName)->Variant:
                match str(property):
                        "soldier_data":return {"unit_id":id}
                        "health":return 10
                        "team":return 0
                return null

func make_group(count:int,center:Vector2,unit_id:String="trooper")->Array:
        var group:Array=[]
        for i in range(count):
                group.append(FakeUnit.new(center+Vector2(float(i)*7.0-14.0,float(i%3)*5.0),unit_id))
        return group

func make_enemy(pos:Vector2)->FakeUnit:
        return FakeUnit.new(pos,"enemy_infantry")

func average_x(slots:Dictionary,group:Array)->float:
        var total:float=0.0
        var count := 0
        for unit in group:
                if slots.has(unit):
                        total+=slots[unit].x
                        count+=1
        return total/float(maxi(1,count))

func _initialize()->void:
        var spacing:float=Layouts.SLOT_SPACING
        var depth:float=Layouts.ROW_DEPTH
        var enemy:=make_enemy(Vector2(400,0))

        # 7 — Unbreakable Phalanx: spearmen in front, shields behind.
        var spearmen:=make_group(3,Vector2(0,0),"spearman")
        var shields:=make_group(2,Vector2(10,4),"large_shield_bearer")
        var slots:Dictionary=Layouts.phalanx_layout(spearmen,shields,[enemy])
        expect(slots.size()==spearmen.size()+shields.size(),"phalanx covers every member")
        var spear_x:float=average_x(slots,spearmen)
        var shield_x:float=average_x(slots,shields)
        expect(spear_x>shield_x,"phalanx spearmen rank is in front of the shield rank")
        expect(absf((spear_x-shield_x)-depth)<1.0,"phalanx ranks are one row depth apart")
        var spear_spread:float=0.0
        var min_y:=INF
        var max_y:=-INF
        for unit in spearmen:
                min_y=minf(min_y,slots[unit].y)
                max_y=maxf(max_y,slots[unit].y)
        spear_spread=max_y-min_y
        expect(absf(spear_spread-float(spearmen.size()-1)*spacing)<0.01,"phalanx front rank uses the standard spacing")

        # 13 — Vanguard Perimeter Hold: shields / spearmen / archers, three ranks.
        var hold_shields:=make_group(2,Vector2(0,0),"large_shield_bearer")
        var hold_spears:=make_group(2,Vector2(5,5),"spearman")
        var hold_archers:=make_group(2,Vector2(-4,9),"archer")
        slots=Layouts.vanguard_layout(hold_shields,hold_spears,hold_archers,[enemy])
        expect(slots.size()==6,"vanguard covers all three groups")
        var shield_row_x:float=average_x(slots,hold_shields)
        var spear_row_x:float=average_x(slots,hold_spears)
        var archer_row_x:float=average_x(slots,hold_archers)
        expect(shield_row_x>spear_row_x and spear_row_x>archer_row_x,"vanguard ranks stack shields, spearmen, archers toward the enemy")
        expect(absf((shield_row_x-archer_row_x)-2.0*depth)<1.0,"vanguard spans exactly two row depths")

        # 8 — Tower Support Defense: line in front of the tower, archers flanking it.
        var tower_line:=make_group(2,Vector2(100,0),"spearman")
        var tower_archers:=make_group(2,Vector2(108,6),"archer")
        var tower:=Vector2(100,0)
        slots=Layouts.tower_support_layout(tower_line,tower_archers,[enemy],tower)
        expect(slots.size()==4,"tower support covers every defender")
        expect(slots[tower_line[0]].x>tower.x,"tower support line stands toward the enemy")
        expect(absf(slots[tower_archers[0]].y-slots[tower_archers[1]].y)>spacing*2.0,"tower archers split on both sides of the tower")

        # 9 — Last Stand at the Gate: shields on the gate line, infantry behind.
        var gate_shields:=make_group(2,Vector2(200,0),"large_shield_bearer")
        var gate_infantry:=make_group(2,Vector2(210,8),"heavy_infantry")
        var gate:=Vector2(200,0)
        slots=Layouts.last_stand_layout(gate_shields,gate_infantry,[enemy],gate)
        expect(slots.size()==4,"last stand covers every defender")
        expect(slots[gate_shields[0]].x>slots[gate_infantry[0]].x,"gate shields hold the forward line, infantry behind")

        # 10 — Citadel Last Bastion: front line toward the enemy, archers flanking the keep.
        var keep_front:=make_group(2,Vector2(300,0),"heavy_infantry")
        var keep_archers:=make_group(2,Vector2(306,5),"archer")
        var keep:=Vector2(300,0)
        slots=Layouts.citadel_layout(keep_front,keep_archers,[enemy],keep)
        expect(slots.size()==4,"citadel covers every defender")
        expect(slots[keep_front[0]].x>keep.x,"citadel front line stands toward the enemy")
        expect(absf(slots[keep_archers[0]].y-slots[keep_archers[1]].y)>spacing*2.0,"keep archers flank the building on both sides")

        # 11 — Ambush Cover: infantry ambush line in front, archers behind.
        var ambush_infantry:=make_group(2,Vector2(0,0),"light_infantry")
        var ambush_archers:=make_group(2,Vector2(8,4),"archer")
        slots=Layouts.ambush_layout(ambush_infantry,ambush_archers,[enemy],Vector2(0,0))
        expect(slots.size()==4,"ambush covers every ambusher")
        expect(slots[ambush_infantry[0]].x>slots[ambush_archers[0]].x,"ambush infantry strike from the front line, archers cover behind")

        # 12 — Bait & Flank Hammer: cavalry reserve on the flank, behind the bait.
        var bait:=make_group(2,Vector2(0,0),"large_shield_bearer")
        var riders:=make_group(2,Vector2(6,3),"light_cavalry")
        slots=Layouts.bait_reserve_slot(riders,Layouts.centroid(bait),Vector2.RIGHT)
        expect(slots.size()==2,"bait reserve places every rider")
        expect(slots[riders[0]].x<0.0,"reserve waits behind the bait line")
        expect(absf(slots[riders[0]].y)>1.0,"reserve is shifted to the flank, not the middle")

        # 4 — Breach & Storm: infantry ranks behind the breach.
        var storm_siege:=make_group(1,Vector2(500,0),"battering_ram")
        var storm_foot:=make_group(4,Vector2(430,10),"heavy_infantry")
        var breach:=Vector2(500,0)
        slots=Layouts.breach_storm_layout(storm_siege,storm_foot,breach)
        expect(slots.size()==4,"breach storm covers every infantry unit")
        var storm_x:float=average_x(slots,storm_foot)
        expect(storm_x<breach.x,"storm infantry ranks up behind the breach, not inside the wall")

        # 14 — Fighting Retreat: shield cover line facing the enemy, archers behind.
        var ret_archers:=make_group(3,Vector2(0,0),"archer")
        var ret_shields:=make_group(2,Vector2(20,-60),"large_shield_bearer")
        var ret_point:=Vector2(0,-240)
        slots=Layouts.fighting_retreat_layout(ret_archers,ret_shields,ret_point,Vector2.RIGHT)
        expect(slots.size()==5,"fighting retreat covers archers and shields")
        expect(average_x(slots,ret_shields)>average_x(slots,ret_archers),"shields form the enemy-facing cover line ahead of the archers")
        var archer_spread:float=absf(slots[ret_archers[1]].y-slots[ret_archers[0]].y)
        expect(absf(archer_spread-spacing)<0.01,"retreating archers line up with standard spacing")

        # 15 — Siege Escort: shields front rank toward the target, spearmen flanking.
        var esc_shields:=make_group(2,Vector2(0,0),"large_shield_bearer")
        var esc_spears:=make_group(2,Vector2(9,5),"spearman")
        slots=Layouts.siege_escort_slots(esc_shields,esc_spears,Vector2.RIGHT,95.0)
        expect(slots.size()==4,"siege escort places every escort")
        expect(slots[esc_shields[0]].x>0.0,"shield rank stands in front of the engine")
        expect(slots[esc_spears[0]].y*slots[esc_spears[1]].y<0.0,"spearmen flank the engine on opposite sides")

        # 16 — Double-Front Pressure: melee toward the enemy, ranged behind, cavalry abreast.
        var front_melee:=make_group(2,Vector2(0,0),"heavy_infantry")
        var front_ranged:=make_group(2,Vector2(7,4),"archer")
        slots=Layouts.double_front_layout(front_melee+front_ranged,[enemy])
        expect(slots.size()==4,"double front covers every participant")
        expect(average_x(slots,front_melee)>average_x(slots,front_ranged),"infantry front faces the enemy with ranged support behind")
        var cavalry_front:=make_group(3,Vector2(0,0),"light_cavalry")
        slots=Layouts.double_front_layout(cavalry_front,[enemy])
        expect(slots.size()==3,"cavalry front covers every rider")
        expect(absf(slots[cavalry_front[1]].y-slots[cavalry_front[0]].y-spacing)<0.01,"cavalry front rides abreast")

        # 5 / 6 — cavalry move-order ranks.
        var light_wing:=make_group(3,Vector2(0,0),"light_cavalry")
        slots=Layouts.cavalry_move_rows(light_wing,Vector2(600,0))
        expect(slots.size()==3,"light cavalry ride as one abreast row")
        expect(absf(slots[light_wing[1]].y-slots[light_wing[0]].y-spacing)<0.01,"light cavalry row keeps the standard spacing")
        var mixed:=make_group(2,Vector2(0,0),"light_cavalry")+make_group(1,Vector2(4,0),"heavy_cavalry")
        expect(Layouts.cavalry_move_rows(mixed,Vector2(600,0)).is_empty(),"mixed cavalry keeps the default move distribution")
        var worker_like:=make_group(2,Vector2(0,0),"worker")
        expect(Layouts.cavalry_move_rows(worker_like,Vector2(600,0)).is_empty(),"non-cavalry groups keep the default move distribution")
        var heavy_squad:=make_group(4,Vector2(0,0),"heavy_cavalry")
        slots=Layouts.cavalry_move_rows(heavy_squad,Vector2(600,0))
        expect(slots.size()==4,"heavy cavalry two-rank charge covers every rider")
        expect(slots[heavy_squad[0]].x>slots[heavy_squad[1]].x,"the leading rank rides ahead of the second rank")

        # Facing: rows turn with the enemy direction.
        var north_enemy:=make_enemy(Vector2(0,-400))
        var north_spearmen:=make_group(2,Vector2(0,0),"spearman")
        var north_shields:=make_group(2,Vector2(3,3),"large_shield_bearer")
        slots=Layouts.phalanx_layout(north_spearmen,north_shields,[north_enemy])
        expect(slots[north_spearmen[0]].y<slots[north_shields[0]].y,"the front rank faces the enemy whatever the direction is")

        if failures>0:
                quit(1)
                return
        print("Formation layout tests: PASS (%d checks)"%checks)
        quit(0)
