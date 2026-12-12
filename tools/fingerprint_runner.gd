extends SceneTree

# E6 (phase 18): behavioral fingerprint runner.
#
#   FINGER_MODE=baseline  run the seed set and WRITE tests/fingerprint_baseline.json
#   FINGER_MODE=forecast  run the seed set, diff against the baseline and print
#                         a per-seed report (exit code 0 always) - the pre-merge
#                         impact-forecast tool
#   FINGER_MODE=check     diff against the baseline; exit 1 on any change
#
# Environment knobs:
#   FINGER_COUNT   how many seeds starting from FINGER_BASE (default 100)
#   FINGER_BASE    first seed (default 60000); seed 1337 is always included
#   FINGER_SEEDS   explicit comma list overriding COUNT/BASE
#   FINGER_CAP     sim seconds per battle (default 60)
#
# MUST be run with: godot --headless --path . --fixed-fps 60 --script tools/fingerprint_runner.gd

const BattleScript := preload("res://tools/fingerprint_battle.gd")
const BASELINE_PATH := "res://tests/fingerprint_baseline.json"

func seed_list()->Array:
	var seeds:Array=[]
	var explicit:String=OS.get_environment("FINGER_SEEDS")
	if explicit!="":
		for chunk in explicit.split(","):
			if chunk.strip_edges()!="":seeds.append(int(chunk))
		return seeds
	seeds.append(1337)
	var base:int=int(OS.get_environment("FINGER_BASE")) if OS.get_environment("FINGER_BASE")!="" else 60000
	var count:int=int(OS.get_environment("FINGER_COUNT")) if OS.get_environment("FINGER_COUNT")!="" else 100
	for i in range(count):seeds.append(base+i)
	return seeds

func load_baseline()->Dictionary:
	if not FileAccess.file_exists(BASELINE_PATH):return {}
	var text:String=FileAccess.get_file_as_string(BASELINE_PATH)
	var parsed:Variant=JSON.parse_string(text)
	if typeof(parsed)!=TYPE_DICTIONARY:return {}
	return parsed

func _initialize()->void:
	var mode:String=OS.get_environment("FINGER_MODE")
	if mode=="":mode="baseline"
	var cap:float=float(OS.get_environment("FINGER_CAP")) if OS.get_environment("FINGER_CAP")!="" else 60.0
	var seeds:Array=seed_list()
	var runner:RefCounted=BattleScript.new()
	var baseline:Dictionary=load_baseline()
	var results:Dictionary={}
	var index:int=0
	for seed_value in seeds:
		index+=1
		var summary:Dictionary=await runner.run_battle(self,seed_value,cap)
		results[str(seed_value)]=summary
		print("  [%d/%d] seed %d -> %s (violations=%d hash=%d)"%[index,seeds.size(),seed_value,str(summary["result"]),int(summary["violations"]),int(summary["hash"])])
	if mode=="baseline":
		var payload:Dictionary={"version":1,"sim_seconds":int(cap),"entries":{}}
		for key in results:
			payload["entries"][key]={"hash":int(results[key]["hash"]),"summary":results[key]}
		var file:=FileAccess.open(BASELINE_PATH,FileAccess.WRITE)
		file.store_string(JSON.stringify(payload,"  "))
		file.close()
		print("FINGERPRINT BASELINE WRITTEN: %d seeds -> %s"%[results.size(),BASELINE_PATH])
		quit(0)
		return
	# forecast / check: diff against the baseline
	if baseline.is_empty():
		push_error("FINGERPRINT: no baseline at %s - run FINGER_MODE=baseline first"%BASELINE_PATH)
		print("FINGERPRINT %s: FAIL (missing baseline)"%mode.to_upper())
		quit(1)
		return
	var changed:Array=[]
	var added:Array=[]
	var removed:Array=[]
	for key in results:
		if not baseline["entries"].has(key):added.append(key);continue
		if int(baseline["entries"][key]["hash"])!=int(results[key]["hash"]):changed.append(key)
	for key in baseline["entries"]:
		if not results.has(key):removed.append(key)
	for key in changed:
		var old:Dictionary=baseline["entries"][key]["summary"]
		var new_summary:Dictionary=results[key]
		print("  CHANGED seed %s: %s -> %s | P %dw/%ds/%db -> %dw/%ds/%db | E %dw/%ds/%db -> %dw/%ds/%db"%[
			key,str(old["result"]),str(new_summary["result"]),
			old["stats"]["p_workers"],old["stats"]["p_soldiers"],old["stats"]["p_buildings"],
			new_summary["stats"]["p_workers"],new_summary["stats"]["p_soldiers"],new_summary["stats"]["p_buildings"],
			old["stats"]["e_workers"],old["stats"]["e_soldiers"],old["stats"]["e_buildings"],
			new_summary["stats"]["e_workers"],new_summary["stats"]["e_soldiers"],new_summary["stats"]["e_buildings"]])
	var total:int=results.size()
	var stable:int=total-changed.size()
	print("FINGERPRINT IMPACT FORECAST: %d/%d seeds unchanged, %d changed, %d added, %d removed"%[stable,total,changed.size(),added.size(),removed.size()])
	if mode=="check" and (not changed.is_empty() or not added.is_empty() or not removed.is_empty()):
		print("FINGERPRINT CHECK: FAIL")
		quit(1)
		return
	print("FINGERPRINT %s: DONE"%mode.to_upper())
	quit(0)
