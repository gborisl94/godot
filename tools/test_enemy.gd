extends SceneTree
# Test headless: charge et instancie scenes/enemy.tscn, liste les animations.
# Usage:
#   godot --headless --path /sdcard/Documents/monjeu-3d --import
#   godot --headless --path /sdcard/Documents/monjeu-3d -s res://tools/test_enemy.gd

func _init():
	print("=== TEST enemy.tscn ===")
	var scene_path = "res://scenes/enemy.tscn"
	if not ResourceLoader.exists(scene_path):
		printerr("ERREUR: scene introuvable: %s" % scene_path)
		quit(1)
		return

	var packed = load(scene_path)
	if packed == null:
		printerr("ERREUR: load() a retourné null pour %s" % scene_path)
		quit(1)
		return
	if not (packed is PackedScene):
		printerr("ERREUR: ressource n'est pas une PackedScene: %s" % typeof(packed))
		quit(1)
		return

	var inst = packed.instantiate()
	if inst == null:
		printerr("ERREUR: instantiate() a retourné null")
		quit(1)
		return

	print("Instance OK: %s (%s)" % [inst.name, inst.get_class()])
	print("Groupes: %s" % [inst.get_groups()])

	# Vérifie les nœuds attendus
	var expected = ["Model", "CollisionShape3D", "Tete", "ZoneDetection", "LigneDeVue", "NavigationAgent3D", "TimerTir"]
	for n in expected:
		var node = inst.get_node_or_null(n)
		print("  node %-20s -> %s" % [n, "OK" if node else "MANQUANT"])

	# Liste les animations
	var anim_player = _find_anim_player(inst)
	if anim_player == null:
		print("  AnimationPlayer: MANQUANT (sera créé à l'import FBX / ou absent)")
	else:
		print("  AnimationPlayer: %s" % anim_player.get_path())
		var anims = anim_player.get_animation_list()
		print("  Animations (%d): %s" % [anims.size(), anims])
		for wanted in ["idle", "run", "jump"]:
			var found = anim_player.has_animation(wanted)
			var loop_info = ""
			if found:
				var a = anim_player.get_animation(wanted)
				loop_info = " loop=%s" % str(a.loop_mode)
			print("    - %s: %s%s" % [wanted, "OK" if found else "ABSENT", loop_info])

	# Vérifie le script
	var scr = inst.get_script()
	print("  Script: %s" % [scr.resource_path if scr else "AUCUN"])

	inst.free()
	print("=== OK ===")
	quit(0)

func _find_anim_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node
	for child in node.get_children():
		var found = _find_anim_player(child)
		if found:
			return found
	return null
