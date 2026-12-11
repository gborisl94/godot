extends SceneTree
# Test headless: charge et instancie scenes/enemy.tscn + l'arme GLB.
# Usage:
#   godot --headless --path . --import
#   godot --headless --path . -s res://tools/test_enemy.gd

var _errors: Array[String] = []

func _fail(msg: String) -> void:
	_errors.append(msg)
	printerr("ERREUR: " + msg)

func _init():
	print("=== TEST enemy.tscn ===")
	_test_enemy()

	print("")
	print("=== TEST arme GLB ===")
	_test_weapon()

	print("")
	if _errors.size() > 0:
		printerr("=== ECHEC (%d erreur(s)) ===" % _errors.size())
		for e in _errors:
			printerr(" - " + e)
		quit(1)
		return

	print("=== OK ===")
	quit(0)

func _test_enemy() -> void:
	var scene_path = "res://scenes/enemy.tscn"
	if not ResourceLoader.exists(scene_path):
		_fail("scene introuvable: %s" % scene_path)
		return

	var packed = load(scene_path)
	if packed == null:
		_fail("load() a retourné null pour %s" % scene_path)
		return
	if not (packed is PackedScene):
		_fail("ressource n'est pas une PackedScene: %s (type=%s)" % [scene_path, typeof(packed)])
		return

	var inst = packed.instantiate()
	if inst == null:
		_fail("instantiate() a retourné null pour %s" % scene_path)
		return

	print("Instance OK: %s (%s)" % [inst.name, inst.get_class()])
	print("Groupes: %s" % [inst.get_groups()])

	# Vérifie les nœuds attendus
	var expected = ["Model", "CollisionShape3D", "Tete", "ZoneDetection", "LigneDeVue", "NavigationAgent3D", "TimerTir"]
	for n in expected:
		var node = inst.get_node_or_null(n)
		var ok = node != null
		print("  node %-20s -> %s" % [n, "OK" if ok else "MANQUANT"])
		if not ok:
			_fail("enemy.tscn: noeud manquant: %s" % n)

	# Liste les animations
	var anim_player = _find_anim_player(inst)
	if anim_player == null:
		print("  AnimationPlayer: MANQUANT (sera créé à l'import FBX / ou absent)")
	else:
		# get_path() échoue si le node n'est pas dans l'arbre (instancié sans add_child)
		var ap_name = anim_player.name if anim_player.is_inside_tree() else str(anim_player.name)
		print("  AnimationPlayer: %s" % ap_name)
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
	var scr_path = scr.resource_path if scr else ""
	print("  Script: %s" % [scr_path if scr_path != "" else "AUCUN"])
	if scr == null:
		_fail("enemy.tscn: script manquant")
	elif scr_path != "res://enemy.gd":
		_fail("enemy.tscn: script inattendu: %s" % scr_path)

	# Vérifie que setup_patrouille existe
	if not inst.has_method("setup_patrouille"):
		_fail("enemy.tscn: méthode setup_patrouille() manquante")

	inst.free()
	print("enemy.tscn: OK")

func _test_weapon() -> void:
	var weapon_path = "res://assets/weapons/fps_pistol_animated.glb"
	if not ResourceLoader.exists(weapon_path):
		_fail("arme introuvable: %s" % weapon_path)
		return

	var packed = load(weapon_path)
	if packed == null:
		_fail("load() a retourné null pour %s" % weapon_path)
		return
	if not (packed is PackedScene):
		_fail("arme n'est pas une PackedScene: %s (type=%s)" % [weapon_path, typeof(packed)])
		return

	var inst = packed.instantiate()
	if inst == null:
		_fail("instantiate() a retourné null pour %s" % weapon_path)
		return

	print("Arme instance OK: %s (%s)" % [inst.name, inst.get_class()])

	# Compte les meshes
	var mesh_count = _count_meshes(inst)
	print("  MeshInstances: %d" % mesh_count)
	if mesh_count == 0:
		_fail("arme: aucun MeshInstance3D trouvé dans le GLB")

	# Liste les animations
	var anim_player = _find_anim_player(inst)
	if anim_player == null:
		print("  AnimationPlayer: MANQUANT")
		print("  Animations (0): []")
		# Pas bloquant: le code a un fallback Tween, mais on signale clairement.
		print("  NOTE: pas d'AnimationPlayer -> fallback Tween côté jeu")
	else:
		# get_path() échoue si le node n'est pas dans l'arbre (instancié sans add_child)
		var ap_name = anim_player.name if anim_player.is_inside_tree() else str(anim_player.name)
		print("  AnimationPlayer: %s" % ap_name)
		var anims = anim_player.get_animation_list()
		print("  Animations (%d): %s" % [anims.size(), anims])
		for a in anims:
			var anim = anim_player.get_animation(a)
			var len_s = anim.length if anim else -1.0
			print("    - %s (length=%.3fs)" % [String(a), len_s])

	inst.free()
	print("arme GLB: OK")

func _find_anim_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node
	for child in node.get_children():
		var found = _find_anim_player(child)
		if found:
			return found
	return null

func _count_meshes(node: Node) -> int:
	var n = 1 if node is MeshInstance3D else 0
	for child in node.get_children():
		n += _count_meshes(child)
	return n
