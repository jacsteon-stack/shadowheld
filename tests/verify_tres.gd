extends SceneTree


func _initialize() -> void:
	var paths := [
		["res://assets/config/balance_config.tres", "BalanceConfig"],
		["res://assets/data/affixes/affix_example.tres", "AffixData"],
		["res://assets/data/classes/class_example.tres", "ClassData"],
		["res://assets/data/enemies/enemy_example.tres", "EnemyData"],
		["res://assets/data/enemies/swarmer.tres", "EnemyData"],
		["res://assets/data/enemies/runner.tres", "EnemyData"],
		["res://assets/data/enemies/brute.tres", "EnemyData"],
		["res://assets/data/enemies/boss.tres", "EnemyData"],
		["res://assets/data/floors/floor_example.tres", "FloorData"],
		["res://assets/data/gear/gear_example.tres", "GearData"],
		["res://assets/data/relics/relic_example.tres", "RelicData"],
		["res://assets/data/talents/talent_node_example.tres", "TalentNodeData"],
		["res://assets/data/waves/wave_example.tres", "WaveData"],
	]
	var failures := 0
	for entry: Array in paths:
		var path: String = entry[0]
		var expected: String = entry[1]
		var res: Resource = load(path)
		if res == null:
			print("FAIL  %s — load returned null" % path)
			failures += 1
			continue
		var script: Script = res.get_script()
		var actual: String = "<no script>" if script == null else script.get_global_name()
		if actual != expected:
			print("FAIL  %s — expected %s, got %s" % [path, expected, actual])
			failures += 1
		else:
			print("OK    %s (%s)" % [path, actual])
	if failures > 0:
		print("\n%d failure(s)" % failures)
		quit(1)
	else:
		print("\nAll %d .tres files deserialised cleanly." % paths.size())
		quit(0)
