extends CharacterBody3D

@export var vie_max: int = 3
@export var vitesse_patrouille: float = 2.0
@export var vitesse_poursuite: float = 3.5
@export var degats_tir: int = 10
@export var portee_tir: float = 25.0
@export var skin_texture: Texture2D

var vie: int
var joueur_ref: Node3D = null
var en_poursuite: bool = false
var peut_tirer: bool = true
var mort: bool = false

# Patrouille
var base_x: float = 0.0
var base_y: float = 0.75
var base_z: float = 0.0
var decalage: float = 0.0

@onready var nav_agent: NavigationAgent3D = $NavigationAgent3D
@onready var ligne_vue: RayCast3D = $LigneDeVue
@onready var timer_tir: Timer = $TimerTir
@onready var zone_detection: Area3D = $ZoneDetection
@onready var model_root: Node3D = get_node_or_null("Model")

var _anim_player: AnimationPlayer = null
var _mat_normal: StandardMaterial3D = null
var _mat_flash: StandardMaterial3D = null
var _mesh_nodes: Array[MeshInstance3D] = []
var _current_anim: String = ""

# Mapping sémantique -> nom réel dans l'AnimationPlayer
var _anim_map: Dictionary = {} # "idle"/"walk"/"run"/"attack"/"death" -> String
var _has_any_animation: bool = false
var _proc_sway_time: float = 0.0
var _death_anim_playing: bool = false

func _ready():
	vie = vie_max
	add_to_group("cibles")
	add_to_group("ennemis")
	base_x = global_position.x
	base_y = global_position.y
	base_z = global_position.z

	_anim_player = _trouver_animation_player(self)
	_collect_meshes(self)
	_masquer_meshes_armes(self)
	_desactiver_ombres()
	_appliquer_skin()
	_setup_animations()

	_mat_flash = StandardMaterial3D.new()
	_mat_flash.albedo_color = Color(1, 1, 1)
	_mat_flash.emission_enabled = true
	_mat_flash.emission = Color(1, 1, 1)
	_mat_flash.emission_energy_multiplier = 1.5

	if zone_detection:
		zone_detection.body_entered.connect(_on_zone_detection_body_entered)
		zone_detection.body_exited.connect(_on_zone_detection_body_exited)
	if timer_tir:
		timer_tir.timeout.connect(_on_timer_tir_timeout)
		timer_tir.start()

	if ligne_vue:
		ligne_vue.enabled = true
		ligne_vue.exclude_parent = true
		ligne_vue.collide_with_areas = false
		ligne_vue.collide_with_bodies = true

	if _anim_player and not _anim_player.animation_finished.is_connected(_on_animation_finished):
		_anim_player.animation_finished.connect(_on_animation_finished)

	_jouer_anim("idle")

func _trouver_animation_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node
	for child in node.get_children():
		var found = _trouver_animation_player(child)
		if found:
			return found
	return null

func _collect_meshes(node: Node) -> void:
	if node is MeshInstance3D:
		_mesh_nodes.append(node)
	for child in node.get_children():
		_collect_meshes(child)

func _masquer_meshes_armes(node: Node) -> void:
	# Masque les armes embarquées dans le modèle (réduit le coût de rendu)
	if node is MeshInstance3D:
		var n = String(node.name).to_lower()
		for kw in ["pistol", "slide", "trigger", "clip", "bullet", "gun", "weapon", "arme"]:
			if kw in n:
				node.visible = false
				node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				break
	for child in node.get_children():
		_masquer_meshes_armes(child)

func _desactiver_ombres() -> void:
	for m in _mesh_nodes:
		if is_instance_valid(m):
			m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _appliquer_skin() -> void:
	# Applique une skin PNG Kenney sur le mesh du personnage (style rétro, filtre Nearest)
	# Uniquement si une texture est explicitement fournie (ennemi Kenney).
	# Ne pas écraser les matériaux embarqués (ex: terroriste GLB).
	var tex: Texture2D = skin_texture
	if tex == null:
		return
	_mat_normal = StandardMaterial3D.new()
	_mat_normal.albedo_texture = tex
	_mat_normal.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	_mat_normal.roughness = 1.0
	for m in _mesh_nodes:
		m.material_override = _mat_normal

func _setup_animations() -> void:
	if _anim_player == null:
		_has_any_animation = false
		push_warning("ENEMY: aucun AnimationPlayer trouvé sur '%s'. Animations procédurales utilisées." % name)
		return

	# 1) Charger les anims Kenney séparées si disponibles (compat ancien ennemi)
	_charger_animations_kenney()

	var noms: Array = []
	for a in _anim_player.get_animation_list():
		noms.append(String(a))
	_has_any_animation = noms.size() > 0

	if not _has_any_animation:
		push_warning("ENEMY: aucune animation disponible sur '%s'. Animations procédurales utilisées." % name)
		return

	print("ENEMY animations (%d): %s" % [noms.size(), noms])

	# 2) Mapper les noms sémantiques vers les noms réels
	_anim_map["idle"] = _resoudre_nom_anim(["idle", "tpose", "t-pose", "stand", "breath"])
	_anim_map["walk"] = _resoudre_nom_anim(["walk", "marche"])
	_anim_map["run"] = _resoudre_nom_anim(["run", "sprint", "jog"])
	_anim_map["attack"] = _resoudre_nom_anim(["attack", "shoot", "fire", "hit", "punch", "slash"])
	_anim_map["death"] = _resoudre_nom_anim(["death", "die", "dead", "fall", "mort"])

	# Si on n'a qu'une seule anim "tpose&idle" ou similaire, la mapper à idle
	if _anim_map["idle"] == "" and noms.size() == 1:
		_anim_map["idle"] = noms[0]

	# Warnings pour les anims attendues manquantes (utile pour debug)
	for wanted in ["idle", "walk", "run", "attack", "death"]:
		if _anim_map.get(wanted, "") == "":
			push_warning("ENEMY: animation '%s' introuvable. Disponibles: %s" % [wanted, noms])

	# 3) Configurer les loop modes
	_set_loop(_anim_map.get("idle", ""), true)
	_set_loop(_anim_map.get("walk", ""), true)
	_set_loop(_anim_map.get("run", ""), true)
	_set_loop(_anim_map.get("attack", ""), false)
	_set_loop(_anim_map.get("death", ""), false)

	# 4) Vérifier les chemins de pistes d'animation
	_verifier_pistes_animations()

func _resoudre_nom_anim(candidats: Array) -> String:
	if _anim_player == null:
		return ""
	var anims = _anim_player.get_animation_list()
	# Exact (case-insensitive)
	for c in candidats:
		for a in anims:
			if String(a).to_lower() == String(c).to_lower():
				return String(a)
	# Contient
	for c in candidats:
		for a in anims:
			if String(c).to_lower() in String(a).to_lower():
				return String(a)
	return ""

func _set_loop(anim_name: String, loop: bool) -> void:
	if anim_name == "" or _anim_player == null:
		return
	if not _anim_player.has_animation(anim_name):
		return
	var a = _anim_player.get_animation(anim_name)
	if a:
		a.loop_mode = Animation.LOOP_LINEAR if loop else Animation.LOOP_NONE

func _verifier_pistes_animations() -> void:
	if _anim_player == null:
		return
	var skeleton = _trouver_skeleton(self)
	var skel_name = skeleton.name if skeleton else ""
	for anim_key in _anim_map.keys():
		var anim_name = _anim_map.get(anim_key, "")
		if anim_name == "" or not _anim_player.has_animation(anim_name):
			continue
		var a = _anim_player.get_animation(anim_name)
		if a == null:
			continue
		var bad = 0
		for i in range(a.get_track_count()):
			var path = String(a.track_get_path(i))
			# Les pistes squelettes sont de la forme "Skeleton3D:bone" ou "../..:bone"
			# On vérifie que le nœud ciblé existe depuis l'AnimationPlayer
			var node_part = path.split(":")[0] if ":" in path else path
			if node_part == "":
				continue
			var root = _anim_player.get_node_or_null(_anim_player.root_node)
			if root == null:
				root = _anim_player
			var target = root.get_node_or_null(NodePath(node_part))
			if target == null:
				bad += 1
				if bad <= 3:
					push_warning("ENEMY: piste anim '%s' (%s) chemin introuvable: %s (root=%s)" % [anim_key, anim_name, path, str(_anim_player.root_node)])
		if bad > 0:
			push_warning("ENEMY: %d piste(s) invalide(s) pour anim '%s' (%s). Skeleton=%s" % [bad, anim_key, anim_name, skel_name])

func _trouver_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node
	for child in node.get_children():
		var found = _trouver_skeleton(child)
		if found:
			return found
	return null

func _charger_animations_kenney() -> void:
	# Charge idle/run/jump depuis les fichiers FBX séparés du pack Kenney
	# et les met dans l'AnimationPlayer du modèle. Loop sur idle et run.
	# (Compatibilité avec l'ancien ennemi Kenney.)
	if _anim_player == null:
		return

	var anim_files = {
		"idle": "res://assets/kenney_characters/Animations/idle.fbx",
		"run": "res://assets/kenney_characters/Animations/run.fbx",
		"jump": "res://assets/kenney_characters/Animations/jump.fbx",
	}
	var loop_anims = ["idle", "run"]

	# Créer/obtenir une AnimationLibrary
	var lib: AnimationLibrary
	if _anim_player.has_animation_library(""):
		lib = _anim_player.get_animation_library("")
	else:
		lib = AnimationLibrary.new()
		_anim_player.add_animation_library("", lib)

	for anim_name in anim_files.keys():
		# Ne pas écraser si déjà présent (ex: définie dans la scène/GLB)
		if _anim_player.has_animation(anim_name):
			var existing = _anim_player.get_animation(anim_name)
			if existing and anim_name in loop_anims:
				existing.loop_mode = Animation.LOOP_LINEAR
			continue
		var path = anim_files[anim_name]
		if not ResourceLoader.exists(path):
			continue
		var res = load(path)
		if res == null:
			continue
		var anim: Animation = _extraire_animation(res)
		if anim == null:
			continue
		anim = anim.duplicate()
		if anim_name in loop_anims:
			anim.loop_mode = Animation.LOOP_LINEAR
		else:
			anim.loop_mode = Animation.LOOP_NONE
		if not lib.has_animation(anim_name):
			lib.add_animation(anim_name, anim)

func _extraire_animation(res: Resource) -> Animation:
	if res is Animation:
		return res
	if res is PackedScene:
		var inst = res.instantiate()
		var player = _trouver_animation_player(inst)
		if player:
			var anims = player.get_animation_list()
			if anims.size() > 0:
				var a = player.get_animation(anims[0])
				var dup = a.duplicate() if a else null
				inst.free()
				return dup
		inst.free()
	if res is AnimationLibrary:
		var list = res.get_animation_list()
		if list.size() > 0:
			return res.get_animation(list[0])
	return null

func _nom_anim_semantique(semantic: String) -> String:
	return String(_anim_map.get(semantic, ""))

func _jouer_anim(semantic: String) -> void:
	if mort and semantic != "death":
		return
	if _anim_player == null:
		_current_anim = semantic
		return
	var real = _nom_anim_semantique(semantic)
	if real == "":
		# Fallback : si on demande walk mais qu'on n'a que run (ou l'inverse)
		if semantic == "walk":
			real = _nom_anim_semantique("run")
		elif semantic == "run":
			real = _nom_anim_semantique("walk")
	if real == "":
		# Pas d'anim pour ce sémantique -> procédural / fallback
		if _current_anim == semantic:
			return
		_current_anim = semantic
		# Si on passe en walk/run sans anim dédiée, arrêter l'anim idle pour laisser le procédural
		if semantic in ["walk", "run"] and _anim_player.is_playing():
			# Ne pas couper une anim d'attaque/mort
			var cur = String(_anim_player.current_animation)
			var death_n = _nom_anim_semantique("death")
			var attack_n = _nom_anim_semantique("attack")
			if cur != death_n and cur != attack_n:
				_anim_player.stop()
		return
	if _current_anim == semantic and _anim_player.is_playing():
		return
	if not _anim_player.has_animation(real):
		push_warning("ENEMY: animation '%s' (résolue pour '%s') introuvable. Disponibles: %s" % [real, semantic, _anim_player.get_animation_list()])
		return
	_anim_player.play(real, 0.2)
	_current_anim = semantic

func setup_patrouille(px: float, py: float, pz: float, p_decalage: float) -> void:
	base_x = px
	base_y = py
	base_z = pz
	decalage = p_decalage
	global_position = Vector3(px, py, pz)

func _physics_process(delta: float) -> void:
	if mort:
		# Laisser jouer l'anim de mort / chute procédurale
		if not _has_any_animation or _nom_anim_semantique("death") == "":
			_appliquer_chute_procedurale(delta)
		return

	if not is_on_floor():
		velocity.y -= 9.8 * delta
	else:
		velocity.y = 0.0

	if en_poursuite and is_instance_valid(joueur_ref):
		_poursuivre_joueur(delta)
	else:
		_patrouiller(delta)

	_verifier_vue_et_tirer()
	_appliquer_balancement_procedural(delta)

func _patrouiller(delta: float) -> void:
	var t = Time.get_ticks_msec() / 1000.0
	var cible_x = base_x + sin(t * 2.0 + decalage) * 2.0
	var dir_x = cible_x - global_position.x
	var step = clamp(dir_x, -vitesse_patrouille * delta, vitesse_patrouille * delta)
	global_position.x += step
	global_position.z = base_z
	if abs(step) > 0.001:
		_orienter_vers(Vector3(cible_x, global_position.y, base_z))
	_jouer_anim("idle" if abs(step) < 0.01 else "walk")
	velocity = Vector3.ZERO
	move_and_slide()

func _poursuivre_joueur(delta: float) -> void:
	var cible_pos = joueur_ref.global_position
	cible_pos.y = global_position.y

	var direction = Vector3.ZERO
	var nav_prete = false
	if nav_agent:
		nav_agent.target_position = cible_pos
		var map_rid = nav_agent.get_navigation_map()
		if map_rid.is_valid() and NavigationServer3D.map_get_iteration_id(map_rid) > 0:
			if not nav_agent.is_navigation_finished():
				var next_pos = nav_agent.get_next_path_position()
				next_pos.y = global_position.y
				direction = (next_pos - global_position)
				direction.y = 0.0
				nav_prete = direction.length() > 0.05

	if not nav_prete:
		direction = cible_pos - global_position
		direction.y = 0.0

	if direction.length() > 0.2:
		direction = direction.normalized()
		velocity.x = direction.x * vitesse_poursuite
		velocity.z = direction.z * vitesse_poursuite
		_orienter_vers(global_position + direction)
		_jouer_anim("run")
	else:
		velocity.x = move_toward(velocity.x, 0, vitesse_poursuite)
		velocity.z = move_toward(velocity.z, 0, vitesse_poursuite)
		_jouer_anim("idle")
	move_and_slide()

func _appliquer_balancement_procedural(delta: float) -> void:
	# Balancement uniquement si pas d'animation jouable (modèle sans anim)
	if _has_any_animation and _nom_anim_semantique(_current_anim) != "":
		return
	if model_root == null:
		return
	_proc_sway_time += delta
	var amp = 0.06 if abs(velocity.x) + abs(velocity.z) > 0.1 else 0.02
	model_root.rotation.z = sin(_proc_sway_time * 4.0) * amp

func _appliquer_chute_procedurale(delta: float) -> void:
	if model_root == null:
		return
	# Chute simple vers l'arrière
	model_root.rotation.x = move_toward(model_root.rotation.x, -PI / 2.0, delta * 4.0)

func _orienter_vers(cible: Vector3) -> void:
	var dir = cible - global_position
	dir.y = 0
	if dir.length() < 0.001:
		return
	var target = global_position + dir.normalized()
	if target.distance_to(global_position) > 0.01:
		look_at(target, Vector3.UP)
		# Beaucoup de modèles (Kenney/Sketchfab) font face à +Z ; rotate 180 si besoin
		rotate_y(PI)

func _verifier_vue_et_tirer() -> void:
	if not en_poursuite or not is_instance_valid(joueur_ref) or not ligne_vue:
		return

	var cible = joueur_ref.global_position + Vector3(0, 0.5, 0)
	ligne_vue.target_position = ligne_vue.to_local(cible)
	ligne_vue.force_raycast_update()

	if ligne_vue.is_colliding():
		var collider = ligne_vue.get_collider()
		if collider and collider.is_in_group("Joueur"):
			if peut_tirer:
				_tirer_sur_joueur()

func _tirer_sur_joueur() -> void:
	if not is_instance_valid(joueur_ref) or mort:
		return
	peut_tirer = false
	if timer_tir:
		timer_tir.start()

	# Animation d'attaque si disponible
	var attack_name = _nom_anim_semantique("attack")
	if attack_name != "":
		_jouer_anim("attack")

	var scene = get_tree().current_scene
	if joueur_ref.has_method("prendre_degats"):
		joueur_ref.prendre_degats(degats_tir)
	elif scene and scene.has_method("prendre_degats_joueur"):
		scene.prendre_degats_joueur(degats_tir)

	_afficher_tracer_tir()

func _afficher_tracer_tir() -> void:
	if not is_instance_valid(joueur_ref):
		return
	var debut = global_position + Vector3(0, 0.5, 0)
	var fin = joueur_ref.global_position + Vector3(0, 0.5, 0)
	var tracer = MeshInstance3D.new()
	var imesh = ImmediateMesh.new()
	tracer.mesh = imesh
	var mat = StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.3, 0.1)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.2, 0.0)
	mat.emission_energy_multiplier = 2.0
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tracer.material_override = mat
	get_tree().current_scene.add_child(tracer)
	imesh.surface_begin(Mesh.PRIMITIVE_LINES, mat)
	imesh.surface_add_vertex(debut)
	imesh.surface_add_vertex(fin)
	imesh.surface_end()
	get_tree().create_timer(0.08).timeout.connect(func():
		if is_instance_valid(tracer):
			tracer.queue_free()
	)

func prendre_degats(montant: int, headshot: bool = false) -> void:
	if mort:
		return
	var degats = montant * 2 if headshot else montant
	vie -= degats
	_flash_blanc()
	if vie <= 0:
		mourir(headshot)

func _flash_blanc() -> void:
	for m in _mesh_nodes:
		if is_instance_valid(m):
			m.material_override = _mat_flash
	var t = get_tree().create_timer(0.08)
	t.timeout.connect(func():
		if is_instance_valid(self) and not mort:
			for m in _mesh_nodes:
				if is_instance_valid(m):
					m.material_override = _mat_normal
	)

func mourir(headshot: bool = false) -> void:
	if mort:
		return
	mort = true
	var scene = get_tree().current_scene
	if scene and scene.has_method("ennemi_tue"):
		scene.ennemi_tue(global_position, headshot)
	else:
		_spawn_explosion_locale(headshot)

	# Jouer l'animation de mort si disponible, sinon chute procédurale puis disparition
	var death_name = _nom_anim_semantique("death")
	if death_name != "" and _anim_player and _anim_player.has_animation(death_name):
		_death_anim_playing = true
		_current_anim = "" # forcer la lecture
		_anim_player.play(death_name, 0.2)
		_current_anim = "death"
		# Sécurité: si animation_finished ne se déclenche pas
		var t = get_tree().create_timer(max(0.5, _anim_player.get_animation(death_name).length + 0.2))
		t.timeout.connect(func():
			if is_instance_valid(self) and _death_anim_playing:
				_death_anim_playing = false
				queue_free()
		)
		return

	# Pas d'anim de mort : chute procédurale puis disparition
	_death_anim_playing = false
	if not _has_any_animation:
		# laisser la chute procédurale se jouer un court instant
		var t2 = get_tree().create_timer(0.5)
		t2.timeout.connect(func():
			if is_instance_valid(self):
				queue_free()
		)
		return
	queue_free()

func _on_animation_finished(anim_name: StringName) -> void:
	if not mort:
		# Après une anim d'attaque (non loop), revenir à idle/run selon état
		if _current_anim == "attack":
			if en_poursuite:
				_current_anim = ""
				_jouer_anim("run")
			else:
				_current_anim = ""
				_jouer_anim("idle")
		return
	# Mort : attendre la fin de l'anim de mort avant de supprimer
	if _death_anim_playing:
		var death_name = _nom_anim_semantique("death")
		if death_name != "" and String(anim_name) == death_name:
			_death_anim_playing = false
			queue_free()

func _spawn_explosion_locale(grosse: bool) -> void:
	var scene = get_tree().current_scene
	if scene and scene.has_method("_creer_explosion"):
		scene._creer_explosion(global_position, grosse)
		return
	var nombre = 20 if grosse else 10
	var taille = 0.4 if grosse else 0.2
	for i in range(nombre):
		var debris = RigidBody3D.new()
		debris.position = global_position
		var m = MeshInstance3D.new()
		var box = BoxMesh.new()
		box.size = Vector3(taille, taille, taille)
		m.mesh = box
		var mat = StandardMaterial3D.new()
		mat.albedo_color = Color(1, 0, 0)
		m.material_override = mat
		var col = CollisionShape3D.new()
		var sh = BoxShape3D.new()
		sh.size = Vector3(taille, taille, taille)
		col.shape = sh
		debris.add_child(m)
		debris.add_child(col)
		scene.add_child(debris)
		var dir = Vector3(randf_range(-1, 1), randf_range(0.2, 1), randf_range(-1, 1)).normalized()
		debris.linear_velocity = dir * randf_range(2.0, 5.0)
		get_tree().create_timer(1.0).timeout.connect(func():
			if is_instance_valid(debris):
				debris.queue_free()
		)

func _on_zone_detection_body_entered(body: Node) -> void:
	if body.is_in_group("Joueur"):
		joueur_ref = body
		en_poursuite = true

func _on_zone_detection_body_exited(body: Node) -> void:
	if body == joueur_ref:
		en_poursuite = false
		joueur_ref = null

func _on_timer_tir_timeout() -> void:
	peut_tirer = true
