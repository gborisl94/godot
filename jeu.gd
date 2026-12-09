extends Node3D

var joueur: CharacterBody3D
var camera: Camera3D
var bouton_gauche = false
var bouton_droite = false
var bouton_haut = false
var bouton_bas = false
var bouton_sauter = false
var look_sensitivity = 0.005
var score = 0
var label_score: Label
var label_win: Label
var muzzle_flash: MeshInstance3D
var arme: Node3D
var position_initiale_arme: Vector3 = Vector3(0.3, -0.3, -0.5)
var munitions = 30
var max_munitions = 30
var label_munitions: Label
var en_rechargement = false

# Joystick virtuel
var joystick_base: TextureRect
var joystick_knob: TextureRect
var joystick_center: Vector2 = Vector2(200, 500)
var joystick_radius: float = 90.0
var joystick_touch_index: int = -1
var joystick_vector: Vector2 = Vector2.ZERO

func _ready():
	# Ciel bleu
	var env_node = WorldEnvironment.new()
	var env = Environment.new()
	var sky = Sky.new()
	var sky_mat = ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.15, 0.45, 0.9)
	sky_mat.sky_horizon_color = Color(0.6, 0.8, 1.0)
	sky_mat.ground_bottom_color = Color(0.2, 0.2, 0.2)
	sky_mat.ground_horizon_color = Color(0.5, 0.7, 0.9)
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.6
	env_node.environment = env
	add_child(env_node)

	# Création du sol (damier gris foncé)
	var sol = StaticBody3D.new()
	var mesh_sol = MeshInstance3D.new()
	mesh_sol.mesh = BoxMesh.new()
	mesh_sol.mesh.size = Vector3(20, 1, 20)
	mesh_sol.position.y = -0.5
	var mat_sol = StandardMaterial3D.new()
	var img = Image.create(2, 2, false, Image.FORMAT_RGB8)
	img.set_pixel(0, 0, Color(0.18, 0.18, 0.18))
	img.set_pixel(1, 1, Color(0.18, 0.18, 0.18))
	img.set_pixel(1, 0, Color(0.35, 0.35, 0.35))
	img.set_pixel(0, 1, Color(0.35, 0.35, 0.35))
	var tex_sol = ImageTexture.create_from_image(img)
	mat_sol.albedo_texture = tex_sol
	mat_sol.uv1_scale = Vector3(10, 5, 10)
	mat_sol.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	mesh_sol.material_override = mat_sol
	var col_sol = CollisionShape3D.new()
	col_sol.shape = BoxShape3D.new()
	col_sol.shape.size = Vector3(20, 1, 20)
	sol.add_child(mesh_sol)
	sol.add_child(col_sol)
	add_child(sol)

	# Caisses de protection (grands cubes marrons)
	_creer_caisses()

	# Création du joueur
	joueur = CharacterBody3D.new()
	joueur.position = Vector3(0, 2, 0)
	var mesh_joueur = MeshInstance3D.new()
	mesh_joueur.mesh = BoxMesh.new()
	mesh_joueur.mesh.size = Vector3(1, 1, 1)
	mesh_joueur.visible = false
	var col_joueur = CollisionShape3D.new()
	col_joueur.shape = BoxShape3D.new()
	col_joueur.shape.size = Vector3(1, 1, 1)
	joueur.add_child(mesh_joueur)
	joueur.add_child(col_joueur)
	add_child(joueur)

	# Création de la caméra (FPS : à l'intérieur du joueur)
	camera = Camera3D.new()
	camera.position = Vector3(0, 0.5, 0)
	camera.current = true
	joueur.add_child(camera)

	# Arme visible (FPS), attachée à la caméra pour suivre le regard
	arme = Node3D.new()
	arme.name = "Arme"
	arme.position = position_initiale_arme
	camera.add_child(arme)

	var mat_arme = StandardMaterial3D.new()
	mat_arme.albedo_color = Color(0.12, 0.12, 0.12)
	mat_arme.roughness = 0.6
	mat_arme.metallic = 0.3

	# Corps principal (canon / dessus)
	var corps = MeshInstance3D.new()
	var box_corps = BoxMesh.new()
	box_corps.size = Vector3(0.08, 0.1, 0.38)
	corps.mesh = box_corps
	corps.material_override = mat_arme
	corps.position = Vector3(0.0, 0.0, 0.0)
	arme.add_child(corps)

	# Poignée
	var poignee = MeshInstance3D.new()
	var box_poignee = BoxMesh.new()
	box_poignee.size = Vector3(0.07, 0.16, 0.1)
	poignee.mesh = box_poignee
	poignee.material_override = mat_arme
	poignee.position = Vector3(0.0, -0.12, 0.08)
	arme.add_child(poignee)

	# Chargeur / détail sous le corps
	var chargeur = MeshInstance3D.new()
	var box_chargeur = BoxMesh.new()
	box_chargeur.size = Vector3(0.06, 0.12, 0.08)
	chargeur.mesh = box_chargeur
	chargeur.material_override = mat_arme
	chargeur.position = Vector3(0.0, -0.1, -0.05)
	arme.add_child(chargeur)

	# Flash de tir (muzzle flash) au bout de l'arme
	muzzle_flash = MeshInstance3D.new()
	var flash_mesh = BoxMesh.new()
	flash_mesh.size = Vector3(0.06, 0.06, 0.12)
	muzzle_flash.mesh = flash_mesh
	var flash_mat = StandardMaterial3D.new()
	flash_mat.albedo_color = Color(1.0, 0.95, 0.4)
	flash_mat.emission_enabled = true
	flash_mat.emission = Color(1.0, 0.9, 0.2)
	flash_mat.emission_energy_multiplier = 4.0
	flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	muzzle_flash.material_override = flash_mat
	muzzle_flash.position = Vector3(0.0, 0.02, -0.22)
	muzzle_flash.visible = false
	arme.add_child(muzzle_flash)

	# Création de la lumière
	var lumiere = DirectionalLight3D.new()
	lumiere.rotation_degrees = Vector3(-45, -30, 0)
	lumiere.light_energy = 1.2
	lumiere.shadow_enabled = true
	add_child(lumiere)

	# Création des boutons tactiles / UI
	var canvas = CanvasLayer.new()
	add_child(canvas)

	var tex = load("res://icon.svg")

	# Ancien D-pad (masqué, conservé pour comparaison)
	var btn_gauche = TouchScreenButton.new()
	btn_gauche.position = Vector2(100, 400)
	btn_gauche.shape = RectangleShape2D.new()
	btn_gauche.shape.size = Vector2(100, 100)
	if tex: btn_gauche.texture_normal = tex
	btn_gauche.pressed.connect(func(): bouton_gauche = true)
	btn_gauche.released.connect(func(): bouton_gauche = false)
	btn_gauche.visible = false
	canvas.add_child(btn_gauche)

	var btn_droite = TouchScreenButton.new()
	btn_droite.position = Vector2(300, 400)
	btn_droite.shape = RectangleShape2D.new()
	btn_droite.shape.size = Vector2(100, 100)
	if tex: btn_droite.texture_normal = tex
	btn_droite.pressed.connect(func(): bouton_droite = true)
	btn_droite.released.connect(func(): bouton_droite = false)
	btn_droite.visible = false
	canvas.add_child(btn_droite)

	var btn_haut = TouchScreenButton.new()
	btn_haut.position = Vector2(200, 300)
	btn_haut.shape = RectangleShape2D.new()
	btn_haut.shape.size = Vector2(100, 100)
	if tex: btn_haut.texture_normal = tex
	btn_haut.pressed.connect(func(): bouton_haut = true)
	btn_haut.released.connect(func(): bouton_haut = false)
	btn_haut.visible = false
	canvas.add_child(btn_haut)

	var btn_bas = TouchScreenButton.new()
	btn_bas.position = Vector2(200, 500)
	btn_bas.shape = RectangleShape2D.new()
	btn_bas.shape.size = Vector2(100, 100)
	if tex: btn_bas.texture_normal = tex
	btn_bas.pressed.connect(func(): bouton_bas = true)
	btn_bas.released.connect(func(): bouton_bas = false)
	btn_bas.visible = false
	canvas.add_child(btn_bas)

	# Joystick virtuel (bas gauche)
	_creer_joystick(canvas)

	# Bouton Sauter (bas droite, au-dessus de Tirer)
	var btn_sauter = TouchScreenButton.new()
	btn_sauter.name = "Sauter"
	btn_sauter.position = Vector2(1000, 300)
	btn_sauter.shape = RectangleShape2D.new()
	btn_sauter.shape.size = Vector2(100, 100)
	if tex: btn_sauter.texture_normal = tex
	btn_sauter.pressed.connect(func(): bouton_sauter = true)
	btn_sauter.released.connect(func(): bouton_sauter = false)
	canvas.add_child(btn_sauter)

	# Bouton Tirer (bas droite)
	var btn_tirer = TouchScreenButton.new()
	btn_tirer.name = "Tirer"
	btn_tirer.position = Vector2(1000, 420)
	btn_tirer.shape = RectangleShape2D.new()
	btn_tirer.shape.size = Vector2(100, 100)
	if tex: btn_tirer.texture_normal = tex
	btn_tirer.pressed.connect(_on_tirer_pressed)
	canvas.add_child(btn_tirer)

	# Bouton Recharger
	var btn_recharger = Button.new()
	btn_recharger.text = "Recharger"
	btn_recharger.position = Vector2(800, 450)
	btn_recharger.size = Vector2(170, 60)
	btn_recharger.add_theme_font_size_override("font_size", 24)
	btn_recharger.pressed.connect(_on_recharger_pressed)
	canvas.add_child(btn_recharger)

	# Score (haut gauche)
	label_score = Label.new()
	label_score.position = Vector2(20, 20)
	label_score.text = "Score : 0"
	label_score.add_theme_font_size_override("font_size", 36)
	label_score.add_theme_color_override("font_color", Color(1, 1, 1))
	canvas.add_child(label_score)

	# Munitions (bas droite)
	label_munitions = Label.new()
	label_munitions.text = str(munitions) + " / " + str(max_munitions)
	label_munitions.anchor_left = 1.0
	label_munitions.anchor_top = 1.0
	label_munitions.anchor_right = 1.0
	label_munitions.anchor_bottom = 1.0
	label_munitions.offset_left = -220
	label_munitions.offset_top = -80
	label_munitions.offset_right = -20
	label_munitions.offset_bottom = -20
	label_munitions.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	label_munitions.add_theme_font_size_override("font_size", 36)
	label_munitions.add_theme_color_override("font_color", Color(1, 1, 1))
	canvas.add_child(label_munitions)

	# (Message de victoire supprimé : respawn infini des cibles)
	label_win = Label.new()
	label_win.visible = false
	canvas.add_child(label_win)

	# Viseur (crosshair) au centre de l'écran
	var crosshair = ColorRect.new()
	crosshair.color = Color(1, 0, 0, 0.9)
	crosshair.size = Vector2(10, 10)
	crosshair.anchor_left = 0.5
	crosshair.anchor_top = 0.5
	crosshair.anchor_right = 0.5
	crosshair.anchor_bottom = 0.5
	crosshair.offset_left = -5
	crosshair.offset_top = -5
	crosshair.offset_right = 5
	crosshair.offset_bottom = 5
	crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(crosshair)

	# Cibles rouges à détruire
	_creer_cibles()

	# Respawn automatique toutes les 10 secondes
	var timer_respawn = Timer.new()
	timer_respawn.wait_time = 10.0
	timer_respawn.autostart = true
	timer_respawn.one_shot = false
	timer_respawn.timeout.connect(_respawn_cibles)
	add_child(timer_respawn)

func _creer_joystick(canvas: CanvasLayer):
	# Base du joystick (cercle extérieur)
	joystick_base = TextureRect.new()
	joystick_base.name = "JoystickBase"
	joystick_base.size = Vector2(joystick_radius * 2.0, joystick_radius * 2.0)
	joystick_base.position = joystick_center - joystick_base.size / 2.0
	joystick_base.texture = _make_circle_texture(256, Color(0.15, 0.15, 0.15, 0.35), Color(1, 1, 1, 0.6), 6.0)
	joystick_base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(joystick_base)

	# Petit repère central
	var center_dot = TextureRect.new()
	center_dot.size = Vector2(16, 16)
	center_dot.position = joystick_center - center_dot.size / 2.0
	center_dot.texture = _make_circle_texture(64, Color(1, 1, 1, 0.25), Color(1, 1, 1, 0.0), 0.0)
	center_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(center_dot)

	# Bouton/pouce du joystick
	joystick_knob = TextureRect.new()
	joystick_knob.name = "JoystickKnob"
	joystick_knob.size = Vector2(90, 90)
	joystick_knob.position = joystick_center - joystick_knob.size / 2.0
	joystick_knob.texture = _make_circle_texture(128, Color(0.9, 0.9, 0.9, 0.75), Color(1, 1, 1, 0.9), 4.0)
	joystick_knob.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(joystick_knob)

	# Label indicatif (optionnel, discret)
	var lbl = Label.new()
	lbl.text = "MOVE"
	lbl.position = joystick_center + Vector2(-28, joystick_radius + 8)
	lbl.add_theme_font_size_override("font_size", 20)
	lbl.add_theme_color_override("font_color", Color(1, 1, 1, 0.7))
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(lbl)

func _make_circle_texture(size_px: int, fill: Color, stroke: Color, stroke_width: float) -> Texture2D:
	var img = Image.create(size_px, size_px, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var center = Vector2(size_px / 2.0, size_px / 2.0)
	var radius = (size_px / 2.0) - stroke_width - 2.0
	for y in range(size_px):
		for x in range(size_px):
			var d = Vector2(x + 0.5, y + 0.5).distance_to(center)
			if d <= radius:
				img.set_pixel(x, y, fill)
			elif d <= radius + stroke_width:
				img.set_pixel(x, y, stroke)
	return ImageTexture.create_from_image(img)

func _reset_joystick():
	joystick_touch_index = -1
	joystick_vector = Vector2.ZERO
	if joystick_knob:
		joystick_knob.position = joystick_center - joystick_knob.size / 2.0

func _update_joystick_from_pos(pos: Vector2):
	var delta_vec = pos - joystick_center
	var dist = delta_vec.length()
	if dist > joystick_radius:
		delta_vec = delta_vec.normalized() * joystick_radius
	joystick_knob.position = joystick_center + delta_vec - joystick_knob.size / 2.0
	# Normalisé (-1..1), Y inversé pour l'écran (haut = négatif en pixels)
	joystick_vector = delta_vec / joystick_radius

func _is_in_joystick_area(pos: Vector2) -> bool:
	return pos.distance_to(joystick_center) <= joystick_radius * 1.6

func _creer_caisses():
	var caisses = [
		{"pos": Vector3(-4, 1, 2), "size": Vector3(2, 2, 2)},
		{"pos": Vector3(4, 0.75, 3), "size": Vector3(1.5, 1.5, 1.5)},
		{"pos": Vector3(-2, 1, -2), "size": Vector3(2, 2, 2)},
		{"pos": Vector3(5, 0.75, -1), "size": Vector3(1.5, 1.5, 1.5)},
		{"pos": Vector3(0, 1, 4), "size": Vector3(2, 2, 2)}
	]
	for c in caisses:
		var caisse = StaticBody3D.new()
		caisse.position = c["pos"]
		var mesh = MeshInstance3D.new()
		var box = BoxMesh.new()
		box.size = c["size"]
		mesh.mesh = box
		var mat = StandardMaterial3D.new()
		mat.albedo_color = Color(0.45, 0.28, 0.12)
		mesh.material_override = mat
		var col = CollisionShape3D.new()
		var shape = BoxShape3D.new()
		shape.size = c["size"]
		col.shape = shape
		caisse.add_child(mesh)
		caisse.add_child(col)
		add_child(caisse)

func _creer_cibles():
	var positions = [
		Vector3(-5, 0.75, -5),
		Vector3(5, 0.75, -5),
		Vector3(0, 0.75, -8),
		Vector3(-6, 0.75, -2),
		Vector3(6, 0.75, -3)
	]
	var i = 0
	for p in positions:
		_spawn_une_cible(p, float(i) * 0.9)
		i += 1

func _spawn_une_cible(p: Vector3, decalage: float):
	var cible = CharacterBody3D.new()
	cible.add_to_group("cibles")
	cible.position = p
	cible.set_meta("base_x", p.x)
	cible.set_meta("base_y", p.y)
	cible.set_meta("base_z", p.z)
	cible.set_meta("decalage", decalage)
	var mesh = MeshInstance3D.new()
	var box = BoxMesh.new()
	box.size = Vector3(1.5, 1.5, 1.5)
	mesh.mesh = box
	var mat = StandardMaterial3D.new()
	mat.albedo_color = Color(1, 0, 0)
	mesh.material_override = mat
	var col = CollisionShape3D.new()
	var shape = BoxShape3D.new()
	shape.size = Vector3(1.5, 1.5, 1.5)
	col.shape = shape
	cible.add_child(mesh)
	cible.add_child(col)
	add_child(cible)

func _respawn_cibles():
	# Supprime les cibles restantes (si respawn par timer) pour éviter l'accumulation
	for cible in get_tree().get_nodes_in_group("cibles"):
		if is_instance_valid(cible):
			cible.queue_free()

	# Crée 5 nouvelles cibles à des positions aléatoires
	for i in range(5):
		var x = randf_range(-7.0, 7.0)
		var z = randf_range(-8.0, -2.0)
		var y = 0.75
		var pos = Vector3(x, y, z)
		_spawn_une_cible(pos, float(i) * 0.9)

func _creer_explosion(pos: Vector3, grosse: bool = false):
	var nombre = 20 if grosse else 10
	var taille = 0.4 if grosse else 0.2
	var force_min = 4.0 if grosse else 2.0
	var force_max = 10.0 if grosse else 5.0
	for i in range(nombre):
		var debris = RigidBody3D.new()
		debris.position = pos
		var mesh = MeshInstance3D.new()
		var box = BoxMesh.new()
		box.size = Vector3(taille, taille, taille)
		mesh.mesh = box
		var mat = StandardMaterial3D.new()
		mat.albedo_color = Color(1, 0, 0)
		mesh.material_override = mat
		var col = CollisionShape3D.new()
		var shape = BoxShape3D.new()
		shape.size = Vector3(taille, taille, taille)
		col.shape = shape
		debris.add_child(mesh)
		debris.add_child(col)
		add_child(debris)

		# Impulsion aléatoire
		var dir = Vector3(
			randf_range(-1.0, 1.0),
			randf_range(0.2, 1.0),
			randf_range(-1.0, 1.0)
		).normalized()
		var force = randf_range(force_min, force_max)
		debris.linear_velocity = dir * force
		debris.angular_velocity = Vector3(randf_range(-5, 5), randf_range(-5, 5), randf_range(-5, 5))

		# Disparition automatique après 1 seconde
		get_tree().create_timer(1.0).timeout.connect(func():
			if is_instance_valid(debris):
				debris.queue_free()
		)

func _on_tirer_pressed():
	# Pas de tir si plus de munitions ou en rechargement
	if munitions <= 0 or en_rechargement:
		return

	munitions -= 1
	label_munitions.text = str(munitions) + " / " + str(max_munitions)

	# Flash de tir
	if muzzle_flash:
		muzzle_flash.visible = true
		get_tree().create_timer(0.05).timeout.connect(func():
			if is_instance_valid(muzzle_flash):
				muzzle_flash.visible = false
		)

	# Recul de l'arme (kickback) : déplacement rapide vers l'arrière
	if arme:
		arme.position.z += 0.1

	# Tir hitscan (raycast) depuis le centre de la caméra
	var origine = camera.global_position
	var direction = -camera.global_transform.basis.z
	var fin = origine + direction * 100.0

	var space_state = get_world_3d().direct_space_state
	var query = PhysicsRayQueryParameters3D.create(origine, fin)
	query.exclude = [joueur]
	var result = space_state.intersect_ray(query)

	var point_impact = fin
	if result:
		point_impact = result.position
		var collider = result.collider
		if collider and collider.is_in_group("cibles"):
			var headshot = result.position.y > collider.global_position.y + 0.5
			_creer_explosion(collider.global_position, headshot)
			collider.queue_free()
			score += 3 if headshot else 1
			label_score.text = "Score : " + str(score)
			call_deferred("_check_win")

	_afficher_tracer(origine + direction * 0.3, point_impact)

func _afficher_tracer(debut: Vector3, fin: Vector3):
	# Traçante temporaire (ligne fine jaune)
	var tracer = MeshInstance3D.new()
	var mesh = ImmediateMesh.new()
	tracer.mesh = mesh
	var mat = StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 1.0, 0.5)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.9, 0.3)
	mat.emission_energy_multiplier = 2.0
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tracer.material_override = mat
	add_child(tracer)

	mesh.surface_begin(Mesh.PRIMITIVE_LINES, mat)
	mesh.surface_add_vertex(debut)
	mesh.surface_add_vertex(fin)
	mesh.surface_end()

	get_tree().create_timer(0.1).timeout.connect(func():
		if is_instance_valid(tracer):
			tracer.queue_free()
	)

func _on_recharger_pressed():
	if en_rechargement or munitions == max_munitions:
		return
	en_rechargement = true
	label_munitions.text = "Rechargement..."
	get_tree().create_timer(1.5).timeout.connect(func():
		munitions = max_munitions
		en_rechargement = false
		if is_instance_valid(label_munitions):
			label_munitions.text = str(munitions) + " / " + str(max_munitions)
	)

func _check_win():
	var restantes = get_tree().get_nodes_in_group("cibles")
	var alive = 0
	for c in restantes:
		if is_instance_valid(c) and not c.is_queued_for_deletion():
			alive += 1
	if alive == 0:
		# Toutes les cibles sont détruites : on en fait réapparaître
		_respawn_cibles()

func _unhandled_input(event):
	# Joystick : touch press/release
	if event is InputEventScreenTouch:
		if event.pressed:
			# Active le joystick si on touche sa zone (et qu'aucun doigt ne le contrôle déjà)
			if joystick_touch_index == -1 and _is_in_joystick_area(event.position):
				joystick_touch_index = event.index
				_update_joystick_from_pos(event.position)
		else:
			if event.index == joystick_touch_index:
				_reset_joystick()

	# Joystick : drag
	if event is InputEventScreenDrag:
		if event.index == joystick_touch_index:
			_update_joystick_from_pos(event.position)
			return

		# Moitié droite de l'écran : glisser pour tourner la caméra (gauche/droite)
		var screen_size = get_viewport().get_visible_rect().size
		if event.position.x > screen_size.x * 0.5:
			joueur.rotation.y -= event.relative.x * look_sensitivity

func _physics_process(delta):
	# Retour progressif de l'arme à sa position initiale (effet de recul)
	if arme:
		arme.position = arme.position.lerp(position_initiale_arme, 10.0 * delta)

	# Mouvement des cibles rouges (va-et-vient gauche/droite)
	var t = Time.get_ticks_msec() / 1000.0
	for cible in get_tree().get_nodes_in_group("cibles"):
		if is_instance_valid(cible) and not cible.is_queued_for_deletion():
			var base_x = cible.get_meta("base_x")
			var decalage = cible.get_meta("decalage")
			cible.position.x = base_x + sin(t * 2.0 + decalage) * 2.0
			# On garde la position Y/Z d'origine (pas de gravité sur les cibles)
			cible.position.y = cible.get_meta("base_y")
			cible.position.z = cible.get_meta("base_z")

	if not joueur:
		return
	if not joueur.is_on_floor():
		joueur.velocity.y -= 9.8 * delta
	if bouton_sauter and joueur.is_on_floor():
		joueur.velocity.y = 8.0

	var direction = Vector3.ZERO
	# Déplacement relatif à l'orientation du joueur (FPS)
	# Priorité au joystick ; fallback sur les anciens boutons (masqués) si besoin
	var input_vec = joystick_vector
	if input_vec == Vector2.ZERO:
		var bx = 0.0
		var by = 0.0
		if bouton_gauche: bx -= 1.0
		if bouton_droite: bx += 1.0
		if bouton_haut: by -= 1.0
		if bouton_bas: by += 1.0
		input_vec = Vector2(bx, by)

	if input_vec != Vector2.ZERO:
		# input_vec.y : négatif = vers le haut de l'écran = avancer
		direction += -joueur.global_transform.basis.z * (-input_vec.y)
		direction += joueur.global_transform.basis.x * input_vec.x

	direction.y = 0
	if direction != Vector3.ZERO:
		# On conserve l'intensité analogique (petit mouvement = marche lente)
		var intensity = clamp(input_vec.length(), 0.0, 1.0)
		direction = direction.normalized() * intensity

	joueur.velocity.x = direction.x * 5.0
	joueur.velocity.z = direction.z * 5.0
	joueur.move_and_slide()
