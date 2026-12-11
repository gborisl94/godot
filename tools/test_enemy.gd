extends SceneTree
# Test headless: charge et instancie scenes/enemy.tscn + scenes/enemy_terrorist.tscn + l'arme GLB.
# Usage:
#   godot --headless --path . --import
#   godot --headless --path . -s res://tools/test_enemy.gd

var _errors: Array[String] = []

func _fail(msg: String) -> void:
	_errors.append(msg)
	printerr("ERREUR: " + msg)

func _ok(msg: String) -> void:
	print("OK: " + msg)

func _init():
	print("=== TEST enemy.tscn (Kenney) ===")
	_test_enemy_scene("res://scenes/enemy.tscn", ["idle", "run", "jump"], false)

	print("")
	print("=== TEST enemy_terrorist.tscn ===")
	_test_terrorist()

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

func _test_enemy_scene(scene_path: String, wanted_anims: Array, require_wanted: bool) -> Node:
	if not ResourceLoader.exists(scene_path):
		_fail("scene introuvable: %s" % scene_path)
		return null

	var packed = load(scene_path)
	if packed == null:
		_fail("load() a retourné null pour %s" % scene_path)
		return null
	if not (packed is PackedScene):
		_fail("ressource n'est pas une PackedScene: %s (type=%s)" % [scene_path, typeof(packed)])
		return null

	var inst = packed.instantiate()
	if inst == null:
		_fail("instantiate() a retourné null pour %s" % scene_path)
		return null

	print("Instance OK: %s (%s)" % [inst.name, inst.get_class()])
	print("Groupes: %s" % [inst.get_groups()])

	var expected = ["Model", "CollisionShape3D", "Tete", "ZoneDetection", "LigneDeVue", "NavigationAgent3D", "TimerTir"]
	for n in expected:
		var node = inst.get_node_or_null(n)
		var ok = node != null
		print("  node %-20s -> %s" % [n, "OK" if ok else "MANQUANT"])
		if not ok:
			_fail("%s: noeud manquant: %s" % [scene_path, n])

	var anim_player = _find_anim_player(inst)
	if anim_player == null:
		print("  AnimationPlayer: MANQUANT")
		if require_wanted:
			_fail("%s: AnimationPlayer manquant" % scene_path)
	else:
		var ap_name = anim_player.name if anim_player.is_inside_tree() else str(anim_player.name)
		print("  AnimationPlayer: %s" % ap_name)
		var anims = anim_player.get_animation_list()
		print("  Animations (%d): %s" % [anims.size(), anims])
		for wanted in wanted_anims:
			var found = anim_player.has_animation(wanted)
			var loop_info = ""
			if found:
				var a = anim_player.get_animation(wanted)
				loop_info = " loop=%s length=%.3f" % [str(a.loop_mode), a.length]
			print("    - %s: %s%s" % [wanted, "OK" if found else "ABSENT", loop_info])
			if require_wanted and not found:
				_fail("%s: animation attendue manquante: %s (disponibles: %s)" % [scene_path, wanted, anims])

	var scr = inst.get_script()
	var scr_path = scr.resource_path if scr else ""
	print("  Script: %s" % [scr_path if scr_path != "" else "AUCUN"])
	if scr == null:
		_fail("%s: script manquant" % scene_path)
	elif scr_path != "res://enemy.gd":
		_fail("%s: script inattendu: %s" % [scene_path, scr_path])

	if not inst.has_method("setup_patrouille"):
		_fail("%s: méthode setup_patrouille() manquante" % scene_path)

	return inst

func _test_terrorist() -> void:
	var scene_path = "res://scenes/enemy_terrorist.tscn"
	var inst = _test_enemy_scene(scene_path, ["Tpose&Idle"], false)
	if inst == null:
		return

	# Vérifier que le modèle a des meshes
	var mesh_count = _count_meshes(inst)
	print("  MeshInstances: %d" % mesh_count)
	if mesh_count == 0:
		_fail("%s: aucun MeshInstance3D trouvé" % scene_path)
	else:
		_ok("%s: %d MeshInstance3D trouvés" % [scene_path, mesh_count])

	# Vérifier AnimationPlayer + pistes
	var anim_player = _find_anim_player(inst)
	if anim_player == null:
		_fail("%s: AnimationPlayer manquant (le modèle doit avoir ses animations)" % scene_path)
		inst.free()
		return

	var anims = anim_player.get_animation_list()
	print("  Animations terroriste (%d): %s" % [anims.size(), anims])
	if anims.size() == 0:
		_fail("%s: aucune animation trouvée" % scene_path)

	# L'animation utilisée par enemy.gd doit exister (idle -> Tpose&Idle)
	var idle_name = _resolve_anim_name(anim_player, ["idle", "tpose", "t-pose", "stand", "breath"])
	if idle_name == "":
		_fail("%s: aucune animation idle/Tpose trouvée (disponibles: %s)" % [scene_path, anims])
	else:
		_ok("%s: animation idle résolue -> '%s'" % [scene_path, idle_name])
		var a = anim_player.get_animation(idle_name)
		if a:
			print("    idle loop=%s length=%.3fs tracks=%d" % [str(a.loop_mode), a.length, a.get_track_count()])
			# Loop attendu sur idle
			if a.loop_mode != Animation.LOOP_LINEAR and a.loop_mode != Animation.LOOP_PINGPONG:
				print("    NOTE: idle loop_mode=%s (sera forcé à LOOP_LINEAR par enemy.gd)" % str(a.loop_mode))

	# Vérifier que les chemins de pistes se résolvent
	_verifier_pistes(anim_player, scene_path)

	# Vérifier présence d'un Skeleton3D
	var skeleton = _find_skeleton(inst)
	if skeleton == null:
		_fail("%s: Skeleton3D manquant" % scene_path)
	else:
		_ok("%s: Skeleton3D trouvé (%s, %d os)" % [scene_path, skeleton.name, skeleton.get_bone_count()])

	# Test d'intégration rapide: ajouter à l'arbre pour déclencher _ready() (mapping enemy.gd)
	# On le fait dans un sous-test best-effort.
	var root = Node3D.new()
	root.name = "TestRoot"
	get_root().add_child(root)
	root.add_child(inst)
	# Après add_child, _ready() a été appelé.
	# Vérifier que l'ennemi est bien dans les groupes
	if not inst.is_in_group("ennemis"):
		_fail("%s: pas dans le groupe 'ennemis' après _ready()" % scene_path)
	else:
		_ok("%s: groupe 'ennemis' OK" % scene_path)
	if not inst.is_in_group("cibles"):
		_fail("%s: pas dans le groupe 'cibles' après _ready()" % scene_path)
	else:
		_ok("%s: groupe 'cibles' OK" % scene_path)

	# Vérifier que setup_patrouille fonctionne
	inst.setup_patrouille(1.0, 0.75, -2.0, 0.5)
	if abs(inst.global_position.x - 1.0) > 0.01:
		_fail("%s: setup_patrouille n'a pas positionné X correctement" % scene_path)
	else:
		_ok("%s: setup_patrouille OK" % scene_path)

	# L'AnimationPlayer doit jouer l'anim idle après _ready()
	if anim_player.is_playing():
		_ok("%s: AnimationPlayer joue '%s' après _ready()" % [scene_path, String(anim_player.current_animation)])
	else:
		# Pas bloquant si l'anim a un nom exotique mais on signale
		print("  NOTE: AnimationPlayer ne joue pas après _ready() (current=%s)" % String(anim_player.current_animation))

	inst.queue_free()
	root.queue_free()
	print("enemy_terrorist.tscn: OK")

func _verifier_pistes(anim_player: AnimationPlayer, scene_path: String) -> void:
	var anims = anim_player.get_animation_list()
	var bad_total = 0
	var checked = 0
	for an in anims:
		var a = anim_player.get_animation(an)
		if a == null:
			continue
		for i in range(a.get_track_count()):
			checked += 1
			var path = a.track_get_path(i)
			var node_part = String(path).split(":")[0] if ":" in String(path) else String(path)
			if node_part == "":
				continue
			var target = anim_player.get_node_or_null(NodePath(node_part))
			if target == null:
				bad_total += 1
				if bad_total <= 5:
					_fail("%s: piste anim '%s' chemin invalide: %s" % [scene_path, String(an), String(path)])
	if bad_total == 0:
		_ok("%s: %d pistes d'animation vérifiées, toutes résolues" % [scene_path, checked])
	else:
		_fail("%s: %d piste(s) invalide(s) sur %d vérifiées" % [scene_path, bad_total, checked])

func _resolve_anim_name(player: AnimationPlayer, candidats: Array) -> String:
	var anims = player.get_animation_list()
	for c in candidats:
		for a in anims:
			if String(a).to_lower() == String(c).to_lower():
				return String(a)
	for c in candidats:
		for a in anims:
			if String(c).to_lower() in String(a).to_lower():
				return String(a)
	return ""

func _find_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node
	for child in node.get_children():
		var found = _find_skeleton(child)
		if found:
			return found
	return null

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

	var mesh_count = _count_meshes(inst)
	print("  MeshInstances: %d" % mesh_count)
	if mesh_count == 0:
		_fail("arme: aucun MeshInstance3D trouvé dans le GLB")

	var anim_player = _find_anim_player(inst)
	if anim_player == null:
		print("  AnimationPlayer: MANQUANT")
		print("  Animations (0): []")
		print("  NOTE: pas d'AnimationPlayer -> fallback Tween côté jeu")
	else:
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
