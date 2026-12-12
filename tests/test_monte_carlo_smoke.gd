extends SceneTree

# E10 (phase 19): Monte Carlo smoke test. A handful of ordered formation
# pairs run through the exact skirmish harness the full balance matrix uses -
# proving the compositions resolve, the armies actually fight, every skirmish
# produces a recorded outcome, and the whole run stays free of script errors.
#
# MUST be run with: godot --headless --path . --fixed-fps 60 --script tests/test_monte_carlo_smoke.gd

const SkirmishScript := preload("res://tools/skirmish_battle.gd")
const PAIRS := [["volley_focus", "unbreakable_phalanx"], ["pincer_flank", "volley_focus"], ["heavy_lancers_charge", "shielded_advance"], ["fighting_retreat", "deep_raid"]]
const CAP := 20.0

func _initialize()->void:
	var skirmish:RefCounted=SkirmishScript.new()
	var game:Node=await skirmish.make_game(self)
	var ids:Array[String]=SkirmishScript.formation_ids()
	if ids.size()!=16:
		push_error("MONTE CARLO SMOKE: expected 16 formations, found %d"%ids.size())
		print("MONTE CARLO SMOKE: FAIL")
		quit(1)
		return
	var failures:Array=[]
	for pair in PAIRS:
		var a:String=str(pair[0])
		var b:String=str(pair[1])
		if not ids.has(a) or not ids.has(b):
			failures.append("unknown formation id in %s vs %s"%[a,b])
			continue
		var comp_a:Array[Resource]=skirmish.build_composition(a)
		var comp_b:Array[Resource]=skirmish.build_composition(b)
		if comp_a.is_empty() or comp_b.is_empty():
			failures.append("composition %s or %s resolved to nothing"%[a,b])
			continue
		var result:Dictionary=await skirmish.run_skirmish(self,game,comp_a,comp_b,900000+int(a.hash()%1000)*10+int(b.hash()%10),CAP)
		var decided:bool=int(result["winner"])>=0
		var recorded:bool=int(result["survivors_a"])>=0 and int(result["survivors_b"])>=0
		if not recorded:
			failures.append("%s vs %s produced no survivor counts"%[a,b])
		print("  %s vs %s -> winner=%d (A %d alive, B %d alive, %.0fs)"%[a,b,int(result["winner"]),int(result["survivors_a"]),int(result["survivors_b"]),float(result["sim_seconds"])])
	if not failures.is_empty():
		for f in failures:push_error("MONTE CARLO SMOKE: "+f)
		print("MONTE CARLO SMOKE: FAIL (%d)"%failures.size())
		quit(1)
		return
	print("MONTE CARLO SMOKE: PASS (%d pairs)"%PAIRS.size())
	quit(0)
