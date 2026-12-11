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

func _ready():
	vie = vie_max
	add_to_group("cibles")
	add_to_group("ennemis")
	base_x = global_position.x
	base_y = global_position.y
	base_z = global_position.z

	# Trouver l'AnimationPlayer et les meshes du modèle Kenney
	_anim_player = _trouver_animation_player(self)
	_collect_meshes(self)
	_appliquer_skin()
	_charger_animations_kenney()

	# Matériaux flash dégâts (appliqués sur les meshes du modèle)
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

func _appliquer_skin() -> void:
	# Applique une skin PNG Kenney sur le mesh du personnage (style rétro, filtre Nearest)
	var tex: Texture2D = skin_texture
	if tex == null:
		var skin_path = "res://assets/kenney_characters/Skins/zombieMaleA.png"
		if ResourceLoader.exists(skin_path):
			tex = load(skin_path)
	if tex == null:
		return
	_mat_normal = StandardMaterial3D.new()
	_mat_normal.albedo_texture = tex
	_mat_normal.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	_mat_normal.roughness = 1.0
	for m in _mesh_nodes:
		# Ne pas toucher au mesh "Flash"/debug, cibler le modèle
		m.material_override = _mat_normal

func _charger_animations_kenney() -> void:
	# Charge idle/run/jump depuis les fichiers FBX séparés du pack Kenney
	# et les met dans l'AnimationPlayer du modèle. Loop sur idle et run.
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
		# Ne pas écraser si déjà présent (ex: définie dans la scène)
		if _anim_player.has_animation(anim_name):
			var existing = _anim_player.get_animation(anim_name)
			if existing and anim_name in loop_anims:
				existing.loop_mode = Animation.LOOP_LINEAR
			continue
		var path = anim_files[anim_name]
		var res = load(path) if ResourceLoader.exists(path) else null
		if res == null:
			continue
		var anim: Animation = _extraire_animation(res)
		if anim == null:
			continue
		# Dupliquer pour pouvoir modifier le loop mode sans toucher la ressource importée
		anim = anim.duplicate()
		if anim_name in loop_anims:
			anim.loop_mode = Animation.LOOP_LINEAR
		else:
			anim.loop_mode = Animation.LOOP_NONE
		# Godot 4 AnimationLibrary.add_animation prend (name, animation)
		if not lib.has_animation(anim_name):
			lib.add_animation(anim_name, anim)

	# Si rien n'a été chargé, tenter de jouer la première anim dispo
	if not _anim_player.has_animation("idle"):
		var anims = _anim_player.get_animation_list()
		for an in anims:
			var al = String(an).to_lower()
			if "idle" in al or "stand" in al:
				# alias
				pass

func _extraire_animation(res: Resource) -> Animation:
	# L'FBX importé peut être une PackedScene (avec AnimationPlayer) ou autre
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
		# Parfois l'animation est directement accessible via AnimationLibrary
		inst.free()
	# Certains imports exposent une AnimationLibrary
	if res is AnimationLibrary:
		var list = res.get_animation_list()
		if list.size() > 0:
			return res.get_animation(list[0])
	return null

func _jouer_anim(nom: String) -> void:
	if _anim_player == null:
		return
	if _current_anim == nom:
		return
	if _anim_player.has_animation(nom):
		_anim_player.play(nom)
		_current_anim = nom
		return
	# Fallback: chercher une anim qui contient le nom
	var anims = _anim_player.get_animation_list()
	for an in anims:
		if nom.to_lower() in String(an).to_lower():
			_anim_player.play(an)
			_current_anim = nom
			return

func setup_patrouille(px: float, py: float, pz: float, p_decalage: float) -> void:
	base_x = px
	base_y = py
	base_z = pz
	decalage = p_decalage
	global_position = Vector3(px, py, pz)

func _physics_process(delta: float) -> void:
	if mort:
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

func _patrouiller(delta: float) -> void:
	var t = Time.get_ticks_msec() / 1000.0
	var cible_x = base_x + sin(t * 2.0 + decalage) * 2.0
	var dir_x = cible_x - global_position.x
	var step = clamp(dir_x, -vitesse_patrouille * delta, vitesse_patrouille * delta)
	global_position.x += step
	global_position.z = base_z
	# Garder l'orientation neutre en patrouille (oscillation sur X)
	if abs(step) > 0.001:
		_orienter_vers(Vector3(cible_x, global_position.y, base_z))
	_jouer_anim("idle" if abs(step) < 0.01 else "run")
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

func _orienter_vers(cible: Vector3) -> void:
	var dir = cible - global_position
	dir.y = 0
	if dir.length() < 0.001:
		return
	# Le modèle Kenney fait face à -Z ou +Z selon l'import; on ajuste via look_at
	var target = global_position + dir.normalized()
	if target.distance_to(global_position) > 0.01:
		look_at(target, Vector3.UP)
		# Kenney characters are typically facing +Z; rotate 180 if needed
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
