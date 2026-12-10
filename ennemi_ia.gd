extends CharacterBody3D

@export var vie_max: int = 3
@export var vitesse_patrouille: float = 2.0
@export var vitesse_poursuite: float = 3.5
@export var degats_tir: int = 10
@export var portee_tir: float = 25.0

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
@onready var mesh: MeshInstance3D = $Mesh

var _mat_normal: StandardMaterial3D
var _mat_flash: StandardMaterial3D

func _ready():
	vie = vie_max
	add_to_group("cibles")
	add_to_group("ennemis")
	base_x = global_position.x
	base_y = global_position.y
	base_z = global_position.z

	# Matériaux pour le flash de dégât
	_mat_normal = StandardMaterial3D.new()
	_mat_normal.albedo_color = Color(1, 0, 0)
	_mat_flash = StandardMaterial3D.new()
	_mat_flash.albedo_color = Color(1, 1, 1)
	_mat_flash.emission_enabled = true
	_mat_flash.emission = Color(1, 1, 1)
	_mat_flash.emission_energy_multiplier = 1.5
	if mesh:
		mesh.material_override = _mat_normal

	if zone_detection:
		zone_detection.body_entered.connect(_on_zone_detection_body_entered)
		zone_detection.body_exited.connect(_on_zone_detection_body_exited)
	if timer_tir:
		timer_tir.timeout.connect(_on_timer_tir_timeout)
		timer_tir.start()

	# S'assurer que le RayCast ne détecte pas l'ennemi lui-même
	if ligne_vue:
		ligne_vue.enabled = true
		ligne_vue.exclude_parent = true
		ligne_vue.collide_with_areas = false
		ligne_vue.collide_with_bodies = true

func setup_patrouille(px: float, py: float, pz: float, p_decalage: float) -> void:
	base_x = px
	base_y = py
	base_z = pz
	decalage = p_decalage
	global_position = Vector3(px, py, pz)

func _physics_process(delta: float) -> void:
	if mort:
		return

	if en_poursuite and is_instance_valid(joueur_ref):
		_poursuivre_joueur(delta)
	else:
		_patrouiller(delta)

	# Vérifie la ligne de vue et tire si possible
	_verifier_vue_et_tirer()

func _patrouiller(delta: float) -> void:
	var t = Time.get_ticks_msec() / 1000.0
	var cible_x = base_x + sin(t * 2.0 + decalage) * 2.0
	var dir_x = cible_x - global_position.x
	# Déplacement direct (pas de gravité sur les cibles flottantes)
	var step = clamp(dir_x, -vitesse_patrouille * delta, vitesse_patrouille * delta)
	global_position.x += step
	global_position.y = base_y
	global_position.z = base_z
	velocity = Vector3.ZERO

func _poursuivre_joueur(delta: float) -> void:
	var cible_pos = joueur_ref.global_position
	cible_pos.y = base_y

	var direction = Vector3.ZERO
	var nav_prete = false
	if nav_agent:
		# Configure la cible de navigation
		nav_agent.target_position = cible_pos
		# NavMesh disponible ?
		var map_rid = nav_agent.get_navigation_map()
		if map_rid.is_valid() and NavigationServer3D.map_get_iteration_id(map_rid) > 0:
			if not nav_agent.is_navigation_finished():
				var next_pos = nav_agent.get_next_path_position()
				next_pos.y = base_y
				direction = (next_pos - global_position)
				direction.y = 0.0
				nav_prete = direction.length() > 0.05

	# Fallback : déplacement direct vers le joueur (si pas de NavMesh cuit)
	if not nav_prete:
		direction = cible_pos - global_position
		direction.y = 0.0

	if direction.length() > 0.2:
		direction = direction.normalized()
		var new_pos = global_position + direction * vitesse_poursuite * delta
		new_pos.y = base_y
		global_position = new_pos
	else:
		global_position.y = base_y

func _verifier_vue_et_tirer() -> void:
	if not en_poursuite or not is_instance_valid(joueur_ref) or not ligne_vue:
		return

	# Oriente le raycast vers le centre du joueur
	var cible = joueur_ref.global_position + Vector3(0, 0.5, 0)
	# target_position est en espace local du RayCast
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

	# Inflige des dégâts au joueur
	var scene = get_tree().current_scene
	if joueur_ref.has_method("prendre_degats"):
		joueur_ref.prendre_degats(degats_tir)
	elif scene and scene.has_method("prendre_degats_joueur"):
		scene.prendre_degats_joueur(degats_tir)

	# Petit feedback visuel : tracer vers le joueur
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
	if not mesh:
		return
	mesh.material_override = _mat_flash
	var t = get_tree().create_timer(0.08)
	t.timeout.connect(func():
		if is_instance_valid(self) and is_instance_valid(mesh) and not mort:
			mesh.material_override = _mat_normal
	)

func mourir(headshot: bool = false) -> void:
	if mort:
		return
	mort = true
	# Notifie la scène principale pour le score / explosion
	var scene = get_tree().current_scene
	if scene and scene.has_method("ennemi_tue"):
		scene.ennemi_tue(global_position, headshot)
	else:
		_spawn_explosion_locale(headshot)
	queue_free()

func _spawn_explosion_locale(grosse: bool) -> void:
	# Sécurité : si la scène principale ne gère pas l'explosion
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
