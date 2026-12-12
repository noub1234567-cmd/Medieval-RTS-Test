extends SceneTree

# E6 (phase 18): CI behavioral-fingerprint gate. Runs a small deterministic
# subset of the fingerprint seed set with the fixed-step runner and compares
# every hash against tests/fingerprint_baseline.json. A changed hash means a
# gameplay change (intentional or accidental) reached a reference battle - the
# test names the seeds so the reviewer can judge intent.
#
# Regenerate the baseline ONLY for intentional behavior changes:
#   godot --headless --path . --fixed-fps 60 --script tools/fingerprint_runner.gd
#   (with FINGER_MODE unset, defaults to baseline mode)
#
# Environment knobs: FINGER_CI_SEEDS (comma list, default 6 seeds)
#
# MUST be run with: godot --headless --path . --fixed-fps 60 --script tests/test_behavioral_fingerprint.gd

const BattleScript := preload("res://tools/fingerprint_battle.gd")
const BASELINE_PATH := "res://tests/fingerprint_baseline.json"
const DEFAULT_SEEDS := "1337,60000,60001,60002,60003,60004"

func _initialize()->void:
	if not FileAccess.file_exists(BASELINE_PATH):
		push_error("FINGERPRINT: baseline missing at %s - generate it with tools/fingerprint_runner.gd (FINGER_MODE=baseline)"%BASELINE_PATH)
		print("BEHAVIORAL FINGERPRINT: FAIL (missing baseline)")
		quit(1)
		return
	var text:String=FileAccess.get_file_as_string(BASELINE_PATH)
	var baseline:Variant=JSON.parse_string(text)
	if typeof(baseline)!=TYPE_DICTIONARY or not baseline.has("entries"):
		push_error("FINGERPRINT: baseline unreadable")
		print("BEHAVIORAL FINGERPRINT: FAIL (bad baseline)")
		quit(1)
		return
	var cap:float=float(baseline.get("sim_seconds",60.0))
	var seeds_spec:String=OS.get_environment("FINGER_CI_SEEDS")
	if seeds_spec=="":seeds_spec=DEFAULT_SEEDS
	var runner:RefCounted=BattleScript.new()
	var changed:Array=[]
	var checked:Array=[]
	for chunk in seeds_spec.split(","):
		var key:String=chunk.strip_edges()
		if key=="":continue
		if not baseline["entries"].has(key):
			push_error("FINGERPRINT: seed %s is not in the baseline"%key)
			changed.append(key)
			continue
		var seed_value:int=int(key)
		var summary:Dictionary=await runner.run_battle(self,seed_value,cap)
		checked.append(key)
		if int(summary["hash"])!=int(baseline["entries"][key]["hash"]):
			changed.append(key)
			var old:Dictionary=baseline["entries"][key]["summary"]
			print("  CHANGED seed %s: %s -> %s (P %dw/%ds/%db, E %dw/%ds/%db)"%[key,str(old["result"]),str(summary["result"]),
				old["stats"]["p_workers"],old["stats"]["p_soldiers"],old["stats"]["p_buildings"],
				summary["stats"]["e_workers"],summary["stats"]["e_soldiers"],summary["stats"]["e_buildings"]])
		else:
			print("  UNCHANGED seed %s"%key)
		if int(summary["violations"])>0:
			push_error("FINGERPRINT: seed %d recorded %d sanity violations"%[seed_value,int(summary["violations"])])
			changed.append(key)
	if not changed.is_empty():
		print("BEHAVIORAL FINGERPRINT: FAIL (%d of %d reference seeds changed)"%[changed.size(),checked.size()])
		quit(1)
		return
	print("BEHAVIORAL FINGERPRINT: PASS (%d reference seeds unchanged)"%checked.size())
	quit(0)
