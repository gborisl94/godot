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

# Arme GLB / animations
var arme_anim_player: AnimationPlayer = null
var arme_anim_shoot: String = ""
var arme_anim_reload: String = ""
var arme_anim_idle: String = ""
var arme_sway_time: float = 0.0

# Déplacement
var vitesse_normale = 5.0
var vitesse_sprint = 12.0
var en_sprint = false

# Joueur - vie
var vie_joueur: int = 100
var vie_max_joueur: int = 100
var label_vie: Label
var barre_vie: ProgressBar
var ecran_degats: ColorRect

# Joystick virtuel
var joystick_base: TextureRect
var joystick_knob: TextureRect
var joystick_center: Vector2 = Vector2(200, 500)
var joystick_radius: float = 90.0
var joystick_touch_index: int = -1
var joystick_vector: Vector2 = Vector2.ZERO

# Menu principal
var ui_canvas: CanvasLayer
var menu_canvas: CanvasLayer
var jeu_demarre: bool = false

# Menu pause
var pause_canvas: CanvasLayer
var pause_menu_visible: bool = false

const EnnemiIA = preload("res://ennemi_ia.gd")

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

	# S'assurer que la NavigationRegion3D existe (doit exister avant de créer sol/caisses,
	# car le bake du NavMesh parse les enfants de la NavigationRegion3D)
	var nav_region: NavigationRegion3D = get_node_or_null("NavigationRegion3D")
	if nav_region == null:
		nav_region = NavigationRegion3D.new()
		nav_region.name = "NavigationRegion3D"
		add_child(nav_region)

	# Sol : utiliser le nœud de scène s'il existe (pour le bake NavMesh), sinon le créer en code
	# IMPORTANT : le sol doit être enfant de la NavigationRegion3D pour être pris en compte par le bake.
	var sol: StaticBody3D = nav_region.get_node_or_null("Sol")
	if sol == null:
		sol = StaticBody3D.new()
		sol.name = "Sol"
		var mesh_sol = MeshInstance3D.new()
		mesh_sol.mesh = BoxMesh.new()
		mesh_sol.mesh.size = Vector3(500, 1, 500)
		mesh_sol.position.y = -0.5
		var col_sol = CollisionShape3D.new()
		col_sol.shape = BoxShape3D.new()
		col_sol.shape.size = Vector3(500, 1, 500)
		sol.add_child(mesh_sol)
		sol.add_child(col_sol)
		nav_region.add_child(sol)
	# Appliquer le matériau damier au sol (scène ou code)
	var mesh_sol_node: MeshInstance3D = sol.get_node_or_null("MeshSol")
	if mesh_sol_node == null:
		# sol créé en code : premier MeshInstance3D
		for child in sol.get_children():
			if child is MeshInstance3D:
				mesh_sol_node = child
				break
	if mesh_sol_node:
		var mat_sol = StandardMaterial3D.new()
		var img = Image.create(2, 2, false, Image.FORMAT_RGB8)
		img.set_pixel(0, 0, Color(0.18, 0.18, 0.18))
		img.set_pixel(1, 1, Color(0.18, 0.18, 0.18))
		img.set_pixel(1, 0, Color(0.35, 0.35, 0.35))
		img.set_pixel(0, 1, Color(0.35, 0.35, 0.35))
		var tex_sol = ImageTexture.create_from_image(img)
		mat_sol.albedo_texture = tex_sol
		mat_sol.uv1_scale = Vector3(250, 125, 250)
		mat_sol.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		mesh_sol_node.material_override = mat_sol

	# Caisses de protection : utiliser les nœuds de scène s'ils existent (pour le bake NavMesh), sinon les créer
	# IMPORTANT : les caisses doivent être enfants de la NavigationRegion3D pour être "gravées" dans le NavMesh.
	if nav_region.get_node_or_null("Caisse1") == null:
		_creer_caisses(nav_region)

	# NavigationRegion3D + NavMesh (bake avec prise en compte des caisses/sol)
	_creer_navigation()

	# Joueur
	joueur = CharacterBody3D.new()
	joueur.name = "Joueur"
	joueur.position = Vector3(0, 2, 0)
	joueur.add_to_group("Joueur")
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

	# Caméra FPS
	camera = Camera3D.new()
	camera.position = Vector3(0, 0.5, 0)
	camera.current = true
	joueur.add_child(camera)

	# Arme FPS (modèle GLB) - enfant de la caméra
	arme = Node3D.new()
	arme.name = "Arme"
	arme.position = position_initiale_arme  # bas à droite
	camera.add_child(arme)

	var arme_scene_path = "res://assets/weapons/fps_pistol_animated.glb"
	var arme_packed = load(arme_scene_path) if ResourceLoader.exists(arme_scene_path) else null
	var arme_model: Node3D = null
	if arme_packed is PackedScene:
		arme_model = arme_packed.instantiate()
		arme_model.name = "PistolModel"
		# Vue FPS : canon vers l'avant (-Z), en bas à droite.
		# Le GLB (Sketchfab, échelle cm) est réduit ; rotation 180° Y pour orienter le canon vers -Z.
		arme_model.position = Vector3(0.0, -0.05, -0.05)
		arme_model.rotation_degrees = Vector3(0.0, 180.0, 0.0)
		arme_model.scale = Vector3(0.012, 0.012, 0.012)
		arme.add_child(arme_model)
		_configurer_arme_no_clip(arme_model)
		arme_anim_player = _trouver_animation_player(arme_model)
		if arme_anim_player:
			var anims = arme_anim_player.get_animation_list()
			print("ARME animations (%d): %s" % [anims.size(), anims])
			for a in anims:
				var al = String(a).to_lower()
				if arme_anim_shoot == "" and ("shoot" in al or "fire" in al or "shot" in al or "attack" in al):
					arme_anim_shoot = String(a)
				if arme_anim_reload == "" and ("reload" in al or "charge" in al):
					arme_anim_reload = String(a)
				if arme_anim_idle == "" and ("idle" in al or "rest" in al or "still" in al):
					arme_anim_idle = String(a)
			# Fallback: une seule anim -> idle loop (souvent "allanims")
			if arme_anim_idle == "" and anims.size() > 0:
				arme_anim_idle = String(anims[0])
			# Boucle idle
			if arme_anim_idle != "" and arme_anim_player.has_animation(arme_anim_idle):
				var idle_a = arme_anim_player.get_animation(arme_anim_idle)
				if idle_a:
					idle_a.loop_mode = Animation.LOOP_LINEAR
				arme_anim_player.play(arme_anim_idle)
			# Revenir à idle quand une anim non bouclée se termine
			if not arme_anim_player.animation_finished.is_connected(_on_arme_anim_finished):
				arme_anim_player.animation_finished.connect(_on_arme_anim_finished)
			print("ARME mapping -> shoot=%s reload=%s idle=%s" % [arme_anim_shoot, arme_anim_reload, arme_anim_idle])
		else:
			print("ARME: aucun AnimationPlayer trouvé dans le GLB")
	else:
		push_warning("ARME: impossible de charger '%s' (exists=%s). Fallback cylindre." % [arme_scene_path, ResourceLoader.exists(arme_scene_path)])
		_creer_arme_fallback()

	# Flash de tir au bout du canon (child du wrapper arme, pas du modèle scalé)
	muzzle_flash = MeshInstance3D.new()
	muzzle_flash.name = "MuzzleFlash"
	var flash_mesh = BoxMesh.new()
	flash_mesh.size = Vector3(0.05, 0.05, 0.08)
	muzzle_flash.mesh = flash_mesh
	var flash_mat = StandardMaterial3D.new()
	flash_mat.albedo_color = Color(1.0, 0.95, 0.4)
	flash_mat.emission_enabled = true
	flash_mat.emission = Color(1.0, 0.9, 0.2)
	flash_mat.emission_energy_multiplier = 4.0
	flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flash_mat.no_depth_test = true
	muzzle_flash.material_override = flash_mat
	muzzle_flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	muzzle_flash.position = Vector3(0.0, 0.02, -0.55)
	muzzle_flash.visible = false
	arme.add_child(muzzle_flash)

	# Lumière
	var lumiere = DirectionalLight3D.new()
	lumiere.rotation_degrees = Vector3(-45, -30, 0)
	lumiere.light_energy = 1.2
	lumiere.shadow_enabled = true
	add_child(lumiere)

	# UI
	ui_canvas = CanvasLayer.new()
	ui_canvas.name = "UI"
	add_child(ui_canvas)
	var canvas = ui_canvas
	ui_canvas.visible = false  # caché jusqu'au clic sur JOUER

	# Icônes UI (PNG réels dans assets/ui/, pas icon.svg Godot par défaut)
	var tex_sprint = load("res://assets/ui/icon_sprint.png")
	var tex_sauter = load("res://assets/ui/icon_jump.png")
	var tex_tirer = load("res://assets/ui/icon_shoot.png")
	# Fallback génération si une texture manque
	if tex_sprint == null: tex_sprint = _make_button_texture(128, Color(0.25, 0.55, 0.2, 0.85), "sprint")
	if tex_sauter == null: tex_sauter = _make_button_texture(128, Color(0.2, 0.45, 0.8, 0.85), "jump")
	if tex_tirer == null: tex_tirer = _make_button_texture(128, Color(0.8, 0.25, 0.2, 0.85), "shoot")

	# Ancien D-pad (masqué)
	for cfg in [[Vector2(100,400),"gauche"], [Vector2(300,400),"droite"], [Vector2(200,300),"haut"], [Vector2(200,500),"bas"]]:
		var b = TouchScreenButton.new()
		b.position = cfg[0]
		b.shape = RectangleShape2D.new()
		b.shape.size = Vector2(100, 100)
		var nom = cfg[1]
		b.pressed.connect(func(): _set_dir(nom, true))
		b.released.connect(func(): _set_dir(nom, false))
		b.visible = false
		canvas.add_child(b)

	_creer_joystick(canvas)

	# Bouton Sprint
	var btn_sprint = TouchScreenButton.new()
	btn_sprint.name = "Sprint"
	btn_sprint.position = Vector2(880, 300)
	btn_sprint.shape = RectangleShape2D.new()
	btn_sprint.shape.size = Vector2(100, 100)
	btn_sprint.texture_normal = tex_sprint
	btn_sprint.pressed.connect(func(): en_sprint = true)
	btn_sprint.released.connect(func(): en_sprint = false)
	canvas.add_child(btn_sprint)

	var label_sprint = Label.new()
	label_sprint.text = "SPRINT"
	label_sprint.position = Vector2(885, 275)
	label_sprint.add_theme_font_size_override("font_size", 22)
	label_sprint.add_theme_color_override("font_color", Color(1, 1, 0.4))
	canvas.add_child(label_sprint)

	# Bouton Sauter
	var btn_sauter = TouchScreenButton.new()
	btn_sauter.name = "Sauter"
	btn_sauter.position = Vector2(1000, 300)
	btn_sauter.shape = RectangleShape2D.new()
	btn_sauter.shape.size = Vector2(100, 100)
	btn_sauter.texture_normal = tex_sauter
	btn_sauter.pressed.connect(func(): bouton_sauter = true)
	btn_sauter.released.connect(func(): bouton_sauter = false)
	canvas.add_child(btn_sauter)

	var label_sauter = Label.new()
	label_sauter.text = "SAUTER"
	label_sauter.position = Vector2(1005, 275)
	label_sauter.add_theme_font_size_override("font_size", 22)
	label_sauter.add_theme_color_override("font_color", Color(0.6, 0.85, 1.0))
	canvas.add_child(label_sauter)

	# Bouton Tirer
	var btn_tirer = TouchScreenButton.new()
	btn_tirer.name = "Tirer"
	btn_tirer.position = Vector2(1000, 420)
	btn_tirer.shape = RectangleShape2D.new()
	btn_tirer.shape.size = Vector2(100, 100)
	btn_tirer.texture_normal = tex_tirer
	btn_tirer.pressed.connect(_on_tirer_pressed)
	canvas.add_child(btn_tirer)

	var label_tirer = Label.new()
	label_tirer.text = "TIRER"
	label_tirer.position = Vector2(1015, 395)
	label_tirer.add_theme_font_size_override("font_size", 22)
	label_tirer.add_theme_color_override("font_color", Color(1.0, 0.7, 0.6))
	canvas.add_child(label_tirer)

	# Bouton Recharger
	var btn_recharger = Button.new()
	btn_recharger.text = "Recharger"
	btn_recharger.position = Vector2(800, 450)
	btn_recharger.size = Vector2(170, 60)
	btn_recharger.add_theme_font_size_override("font_size", 24)
	btn_recharger.pressed.connect(_on_recharger_pressed)
	canvas.add_child(btn_recharger)

	# Score
	label_score = Label.new()
	label_score.position = Vector2(20, 20)
	label_score.text = "Score : 0"
	label_score.add_theme_font_size_override("font_size", 36)
	label_score.add_theme_color_override("font_color", Color(1, 1, 1))
	canvas.add_child(label_score)

	# Vie (HUD)
	label_vie = Label.new()
	label_vie.position = Vector2(20, 60)
	label_vie.text = "Vie : 100"
	label_vie.add_theme_font_size_override("font_size", 28)
	label_vie.add_theme_color_override("font_color", Color(0.4, 1.0, 0.4))
	canvas.add_child(label_vie)

	barre_vie = ProgressBar.new()
	barre_vie.position = Vector2(20, 95)
	barre_vie.size = Vector2(260, 22)
	barre_vie.min_value = 0
	barre_vie.max_value = vie_max_joueur
	barre_vie.value = vie_joueur
	barre_vie.show_percentage = false
	canvas.add_child(barre_vie)

	# Munitions (en haut à droite)
	label_munitions = Label.new()
	label_munitions.text = str(munitions) + " / " + str(max_munitions)
	label_munitions.anchor_left = 1.0
	label_munitions.anchor_top = 0.0
	label_munitions.anchor_right = 1.0
	label_munitions.anchor_bottom = 0.0
	label_munitions.offset_left = -220
	label_munitions.offset_top = 20
	label_munitions.offset_right = -20
	label_munitions.offset_bottom = 70
	label_munitions.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	label_munitions.add_theme_font_size_override("font_size", 36)
	label_munitions.add_theme_color_override("font_color", Color(1, 1, 1))
	canvas.add_child(label_munitions)

	# Bouton Pause (en haut à droite, à côté des munitions)
	var btn_pause = Button.new()
	btn_pause.name = "BoutonPause"
	btn_pause.text = "II"
	btn_pause.anchor_left = 1.0
	btn_pause.anchor_top = 0.0
	btn_pause.anchor_right = 1.0
	btn_pause.anchor_bottom = 0.0
	btn_pause.offset_left = -300
	btn_pause.offset_top = 20
	btn_pause.offset_right = -230
	btn_pause.offset_bottom = 70
	btn_pause.add_theme_font_size_override("font_size", 30)
	btn_pause.pressed.connect(_on_pause_pressed)
	canvas.add_child(btn_pause)

	# Overlay dégâts (flash rouge)
	ecran_degats = ColorRect.new()
	ecran_degats.color = Color(1, 0, 0, 0)
	ecran_degats.anchor_left = 0.0
	ecran_degats.anchor_top = 0.0
	ecran_degats.anchor_right = 1.0
	ecran_degats.anchor_bottom = 1.0
	ecran_degats.offset_left = 0
	ecran_degats.offset_top = 0
	ecran_degats.offset_right = 0
	ecran_degats.offset_bottom = 0
	ecran_degats.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(ecran_degats)

	label_win = Label.new()
	label_win.visible = false
	canvas.add_child(label_win)

	# Viseur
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

	# Ennemis
	_creer_cibles()

	# Respawn automatique toutes les 10 secondes
	var timer_respawn = Timer.new()
	timer_respawn.wait_time = 10.0
	timer_respawn.autostart = true
	timer_respawn.one_shot = false
	timer_respawn.timeout.connect(_respawn_cibles)
	add_child(timer_respawn)

	# Menu pause (caché par défaut)
	_creer_menu_pause()

	# Menu principal (affiché au démarrage)
	_creer_menu_principal()
	get_tree().paused = true

func _creer_menu_principal() -> void:
	menu_canvas = CanvasLayer.new()
	menu_canvas.name = "MenuPrincipal"
	menu_canvas.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(menu_canvas)

	var fond = ColorRect.new()
	fond.color = Color(0.05, 0.07, 0.1, 0.92)
	fond.anchor_left = 0.0
	fond.anchor_top = 0.0
	fond.anchor_right = 1.0
	fond.anchor_bottom = 1.0
	fond.offset_left = 0
	fond.offset_top = 0
	fond.offset_right = 0
	fond.offset_bottom = 0
	menu_canvas.add_child(fond)

	var titre = Label.new()
	titre.text = "MON JEU FPS"
	titre.anchor_left = 0.5
	titre.anchor_top = 0.0
	titre.anchor_right = 0.5
	titre.anchor_bottom = 0.0
	titre.offset_left = -300
	titre.offset_top = 120
	titre.offset_right = 300
	titre.offset_bottom = 220
	titre.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	titre.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	titre.add_theme_font_size_override("font_size", 72)
	titre.add_theme_color_override("font_color", Color(1, 1, 1))
	menu_canvas.add_child(titre)

	var sous_titre = Label.new()
	sous_titre.text = "Prêt pour le combat ?"
	sous_titre.anchor_left = 0.5
	sous_titre.anchor_top = 0.0
	sous_titre.anchor_right = 0.5
	sous_titre.anchor_bottom = 0.0
	sous_titre.offset_left = -250
	sous_titre.offset_top = 210
	sous_titre.offset_right = 250
	sous_titre.offset_bottom = 260
	sous_titre.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sous_titre.add_theme_font_size_override("font_size", 28)
	sous_titre.add_theme_color_override("font_color", Color(0.8, 0.85, 1.0))
	menu_canvas.add_child(sous_titre)

	var btn_jouer = Button.new()
	btn_jouer.text = "JOUER"
	btn_jouer.anchor_left = 0.5
	btn_jouer.anchor_top = 0.5
	btn_jouer.anchor_right = 0.5
	btn_jouer.anchor_bottom = 0.5
	btn_jouer.offset_left = -160
	btn_jouer.offset_top = -40
	btn_jouer.offset_right = 160
	btn_jouer.offset_bottom = 40
	btn_jouer.add_theme_font_size_override("font_size", 42)
	btn_jouer.process_mode = Node.PROCESS_MODE_ALWAYS
	btn_jouer.pressed.connect(_on_jouer_pressed)
	menu_canvas.add_child(btn_jouer)

	var btn_quitter = Button.new()
	btn_quitter.text = "QUITTER"
	btn_quitter.anchor_left = 0.5
	btn_quitter.anchor_top = 0.5
	btn_quitter.anchor_right = 0.5
	btn_quitter.anchor_bottom = 0.5
	btn_quitter.offset_left = -160
	btn_quitter.offset_top = 70
	btn_quitter.offset_right = 160
	btn_quitter.offset_bottom = 140
	btn_quitter.add_theme_font_size_override("font_size", 34)
	btn_quitter.process_mode = Node.PROCESS_MODE_ALWAYS
	btn_quitter.pressed.connect(_on_quitter_pressed)
	menu_canvas.add_child(btn_quitter)

func _on_jouer_pressed() -> void:
	jeu_demarre = true
	if menu_canvas:
		menu_canvas.visible = false
	if ui_canvas:
		ui_canvas.visible = true
	get_tree().paused = false

func _on_quitter_pressed() -> void:
	get_tree().quit()

func _creer_menu_pause() -> void:
	pause_canvas = CanvasLayer.new()
	pause_canvas.name = "MenuPause"
	pause_canvas.process_mode = Node.PROCESS_MODE_ALWAYS
	pause_canvas.visible = false
	add_child(pause_canvas)

	var fond = ColorRect.new()
	fond.color = Color(0, 0, 0, 0.55)
	fond.anchor_left = 0.0
	fond.anchor_top = 0.0
	fond.anchor_right = 1.0
	fond.anchor_bottom = 1.0
	fond.offset_left = 0
	fond.offset_top = 0
	fond.offset_right = 0
	fond.offset_bottom = 0
	pause_canvas.add_child(fond)

	var titre = Label.new()
	titre.text = "PAUSE"
	titre.anchor_left = 0.5
	titre.anchor_top = 0.0
	titre.anchor_right = 0.5
	titre.anchor_bottom = 0.0
	titre.offset_left = -200
	titre.offset_top = 120
	titre.offset_right = 200
	titre.offset_bottom = 200
	titre.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	titre.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	titre.add_theme_font_size_override("font_size", 64)
	titre.add_theme_color_override("font_color", Color(1, 1, 1))
	pause_canvas.add_child(titre)

	var btn_reprendre = Button.new()
	btn_reprendre.text = "Reprendre"
	btn_reprendre.anchor_left = 0.5
	btn_reprendre.anchor_top = 0.5
	btn_reprendre.anchor_right = 0.5
	btn_reprendre.anchor_bottom = 0.5
	btn_reprendre.offset_left = -160
	btn_reprendre.offset_top = -90
	btn_reprendre.offset_right = 160
	btn_reprendre.offset_bottom = -20
	btn_reprendre.add_theme_font_size_override("font_size", 34)
	btn_reprendre.process_mode = Node.PROCESS_MODE_ALWAYS
	btn_reprendre.pressed.connect(_on_reprendre_pressed)
	pause_canvas.add_child(btn_reprendre)

	var btn_recommencer = Button.new()
	btn_recommencer.text = "Recommencer"
	btn_recommencer.anchor_left = 0.5
	btn_recommencer.anchor_top = 0.5
	btn_recommencer.anchor_right = 0.5
	btn_recommencer.anchor_bottom = 0.5
	btn_recommencer.offset_left = -160
	btn_recommencer.offset_top = 10
	btn_recommencer.offset_right = 160
	btn_recommencer.offset_bottom = 80
	btn_recommencer.add_theme_font_size_override("font_size", 34)
	btn_recommencer.process_mode = Node.PROCESS_MODE_ALWAYS
	btn_recommencer.pressed.connect(_on_recommencer_pressed)
	pause_canvas.add_child(btn_recommencer)

	var btn_quitter_pause = Button.new()
	btn_quitter_pause.text = "Quitter"
	btn_quitter_pause.anchor_left = 0.5
	btn_quitter_pause.anchor_top = 0.5
	btn_quitter_pause.anchor_right = 0.5
	btn_quitter_pause.anchor_bottom = 0.5
	btn_quitter_pause.offset_left = -160
	btn_quitter_pause.offset_top = 110
	btn_quitter_pause.offset_right = 160
	btn_quitter_pause.offset_bottom = 180
	btn_quitter_pause.add_theme_font_size_override("font_size", 34)
	btn_quitter_pause.process_mode = Node.PROCESS_MODE_ALWAYS
	btn_quitter_pause.pressed.connect(_on_quitter_pressed)
	pause_canvas.add_child(btn_quitter_pause)

func _on_pause_pressed() -> void:
	if not jeu_demarre:
		return
	if pause_menu_visible:
		_on_reprendre_pressed()
		return
	pause_menu_visible = true
	if pause_canvas:
		pause_canvas.visible = true
	get_tree().paused = true

func _on_reprendre_pressed() -> void:
	pause_menu_visible = false
	if pause_canvas:
		pause_canvas.visible = false
	get_tree().paused = false

func _on_recommencer_pressed() -> void:
	get_tree().paused = false
	get_tree().reload_current_scene()

func _set_dir(nom: String, val: bool) -> void:
	match nom:
		"gauche": bouton_gauche = val
		"droite": bouton_droite = val
		"haut": bouton_haut = val
		"bas": bouton_bas = val

func _creer_navigation():
	# Récupère ou crée la NavigationRegion3D.
	var nav_region: NavigationRegion3D = get_node_or_null("NavigationRegion3D")
	if nav_region == null:
		nav_region = NavigationRegion3D.new()
		nav_region.name = "NavigationRegion3D"
		add_child(nav_region)

	# Crée/configure le NavigationMesh.
	var nav_mesh: NavigationMesh = nav_region.navigation_mesh
	if nav_mesh == null:
		nav_mesh = NavigationMesh.new()
		nav_region.navigation_mesh = nav_mesh

	# IMPORTANT : bake à partir de la géométrie réelle (sol + caisses) pour que les
	# ennemis contournent les caisses. Les caisses/sol doivent être des enfants de
	# la NavigationRegion3D (voir _ready / _creer_caisses).
	# On parse les STATIC COLLIDERS (StaticBody3D + CollisionShape3D) des enfants.
	nav_mesh.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nav_mesh.geometry_source_geometry_mode = NavigationMesh.SOURCE_GEOMETRY_ROOT_NODE_CHILDREN
	nav_mesh.cell_size = 0.25
	nav_mesh.cell_height = 0.2
	nav_mesh.agent_height = 1.8
	nav_mesh.agent_radius = 0.7
	nav_mesh.agent_max_climb = 0.5
	nav_mesh.agent_max_slope = 45.0
	# Limiter la zone de bake pour éviter un bake trop lourd sur un sol 500x500.
	nav_mesh.filter_baking_aabb = AABB(Vector3(-30, -1, -30), Vector3(60, 4, 60))
	nav_mesh.filter_baking_aabb_offset = Vector3.ZERO

	print("Bake NavMesh: démarrage (enfants de NavigationRegion3D=", nav_region.get_child_count(), ")")
	nav_region.bake_navigation_mesh()
	print("Bake NavMesh: terminé, polygones=", nav_mesh.get_polygon_count())

func _creer_joystick(canvas: CanvasLayer):
	joystick_base = TextureRect.new()
	joystick_base.name = "JoystickBase"
	joystick_base.size = Vector2(joystick_radius * 2.0, joystick_radius * 2.0)
	joystick_base.position = joystick_center - joystick_base.size / 2.0
	joystick_base.texture = _make_circle_texture(256, Color(0.15, 0.15, 0.15, 0.35), Color(1, 1, 1, 0.6), 6.0)
	joystick_base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(joystick_base)

	var center_dot = TextureRect.new()
	center_dot.size = Vector2(16, 16)
	center_dot.position = joystick_center - center_dot.size / 2.0
	center_dot.texture = _make_circle_texture(64, Color(1, 1, 1, 0.25), Color(1, 1, 1, 0.0), 0.0)
	center_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(center_dot)

	joystick_knob = TextureRect.new()
	joystick_knob.name = "JoystickKnob"
	joystick_knob.size = Vector2(90, 90)
	joystick_knob.position = joystick_center - joystick_knob.size / 2.0
	joystick_knob.texture = _make_circle_texture(128, Color(0.9, 0.9, 0.9, 0.75), Color(1, 1, 1, 0.9), 4.0)
	joystick_knob.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(joystick_knob)

	var lbl = Label.new()
	lbl.text = "MOVE"
	lbl.position = joystick_center + Vector2(-28, joystick_radius + 8)
	lbl.add_theme_font_size_override("font_size", 20)
	lbl.add_theme_color_override("font_color", Color(1, 1, 1, 0.7))
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(lbl)

func _make_button_texture(size_px: int, bg: Color, kind: String) -> Texture2D:
	# Génère une icône de bouton simple (carré arrondi + symbole) sans ressource externe.
	var img = Image.create(size_px, size_px, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var center = Vector2(size_px / 2.0, size_px / 2.0)
	var half = size_px / 2.0 - 4.0
	var radius = 18.0
	for y in range(size_px):
		for x in range(size_px):
			var p = Vector2(x + 0.5, y + 0.5)
			# distance au rectangle arrondi centré
			var q = Vector2(abs(p.x - center.x) - (half - radius), abs(p.y - center.y) - (half - radius))
			var d = Vector2(max(q.x, 0.0), max(q.y, 0.0)).length() + min(max(q.x, q.y), 0.0) - radius
			if d <= 0.0:
				img.set_pixel(x, y, bg)
			elif d <= 2.0:
				img.set_pixel(x, y, Color(1, 1, 1, 0.9))
	# Symbole blanc simple
	var fg = Color(1, 1, 1, 0.95)
	if kind == "shoot":
		# viseur / croix
		for i in range(20, size_px - 20):
			if abs(i - int(center.y)) <= 2 or abs(i - int(center.x)) <= 2:
				if abs(i - int(center.x)) <= 2:
					img.set_pixel(int(center.x), i, fg)
					img.set_pixel(int(center.x) - 1, i, fg)
					img.set_pixel(int(center.x) + 1, i, fg)
				if abs(i - int(center.y)) <= 2:
					img.set_pixel(i, int(center.y), fg)
					img.set_pixel(i, int(center.y) - 1, fg)
					img.set_pixel(i, int(center.y) + 1, fg)
		# point central
		for dy in range(-3, 4):
			for dx in range(-3, 4):
				if dx * dx + dy * dy <= 9:
					img.set_pixel(int(center.x) + dx, int(center.y) + dy, fg)
	elif kind == "jump":
		# flèche vers le haut
		for row in range(0, 28):
			var w = row
			var y = int(center.y) - 18 + row
			for dx in range(-w, w + 1):
				var x = int(center.x) + dx
				if x >= 0 and x < size_px and y >= 0 and y < size_px:
					img.set_pixel(x, y, fg)
		for y in range(int(center.y) + 2, int(center.y) + 26):
			for dx in range(-6, 7):
				var x = int(center.x) + dx
				if x >= 0 and x < size_px and y >= 0 and y < size_px:
					img.set_pixel(x, y, fg)
	elif kind == "sprint":
		# double chevron >>
		for chev in [ -10, 10 ]:
			for row in range(0, 22):
				for t in range(0, 4):
					var x = int(center.x) + chev - 10 + row
					var y1 = int(center.y) - row + t
					var y2 = int(center.y) + row + t
					for yy in [y1, y2]:
						if x >= 0 and x < size_px and yy >= 0 and yy < size_px:
							img.set_pixel(x, yy, fg)
	return ImageTexture.create_from_image(img)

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
	joystick_vector = delta_vec / joystick_radius

func _is_in_joystick_area(pos: Vector2) -> bool:
	return pos.distance_to(joystick_center) <= joystick_radius * 1.6

func _creer_caisses(parent: Node = null):
	var cible_parent: Node = parent if parent != null else self
	var caisses = [
		{"pos": Vector3(-4, 1, 2), "size": Vector3(2, 2, 2)},
		{"pos": Vector3(4, 0.75, 3), "size": Vector3(1.5, 1.5, 1.5)},
		{"pos": Vector3(-2, 1, -2), "size": Vector3(2, 2, 2)},
		{"pos": Vector3(5, 0.75, -1), "size": Vector3(1.5, 1.5, 1.5)},
		{"pos": Vector3(0, 1, 4), "size": Vector3(2, 2, 2)}
	]
	var idx := 1
	for c in caisses:
		var caisse = StaticBody3D.new()
		caisse.name = "Caisse%d" % idx
		caisse.position = c["pos"]
		caisse.add_to_group("decors")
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
		cible_parent.add_child(caisse)
		idx += 1

func _creer_cibles():
	var positions = [
		Vector3(-5, 0.75, -5),
		Vector3(5, 0.75, -5),
		Vector3(0, 0.75, -8),
		Vector3(-6, 0.75, -2),
		Vector3(6, 0.75, -3),
		Vector3(-3, 0.75, -10),
		Vector3(3, 0.75, -10),
		Vector3(0, 0.75, -3)
	]
	var i = 0
	for p in positions:
		_spawn_une_cible(p, float(i) * 0.9)
		i += 1

func _trouver_animation_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node
	for child in node.get_children():
		var found = _trouver_animation_player(child)
		if found:
			return found
	return null

func _ajouter_balancement_procedural(node: Node3D) -> void:
	# Balancement simple (animation procédurale) via Tween en boucle
	var base_rot = node.rotation_degrees
	var tween = create_tween()
	tween.set_loops()
	tween.tween_property(node, "rotation_degrees:z", base_rot.z + 4.0, 0.35).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(node, "rotation_degrees:z", base_rot.z - 4.0, 0.35).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(node, "rotation_degrees:z", base_rot.z, 0.2).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

var _enemy_fallback_reported := false

func _spawn_une_cible(p: Vector3, decalage: float):
	# Préfère la scène terroriste, puis fallback Kenney, puis cube rouge procédural.
	var scene_path_primary = "res://scenes/enemy_terrorist.tscn"
	var scene_path_fallback = "res://scenes/enemy.tscn"

	var raison_primary := _essayer_spawn_scene(scene_path_primary, p, decalage)
	if raison_primary == "":
		return

	# Fallback Kenney (ancien) - on affiche la raison exacte du premier échec
	var msg_primary = "ENEMY TERRORIST FALLBACK: %s (fallback -> %s)" % [raison_primary, scene_path_fallback]
	push_error(msg_primary)
	printerr(msg_primary)
	print(msg_primary)
	_afficher_erreur_spawn(msg_primary)

	var raison_fallback := _essayer_spawn_scene(scene_path_fallback, p, decalage)
	if raison_fallback == "":
		return

	var msg = "ENEMY FALLBACK: %s" % raison_fallback
	push_error(msg)
	printerr(msg)
	print(msg)
	_afficher_erreur_spawn(msg)

	# Fallback final : ancien ennemi procédural (cube rouge)
	var cible = CharacterBody3D.new()
	cible.name = "Ennemi"
	cible.set_script(EnnemiIA)
	cible.position = p

	var mesh = MeshInstance3D.new()
	mesh.name = "Mesh"
	var box = BoxMesh.new()
	box.size = Vector3(1.2, 1.5, 1.2)
	mesh.mesh = box
	var mat = StandardMaterial3D.new()
	mat.albedo_color = Color(1, 0, 0)
	mesh.material_override = mat
	cible.add_child(mesh)

	var col = CollisionShape3D.new()
	col.name = "CollisionCorps"
	var shape = BoxShape3D.new()
	shape.size = Vector3(1.2, 1.5, 1.2)
	col.shape = shape
	cible.add_child(col)

	var tete = Area3D.new()
	tete.name = "Tete"
	tete.position = Vector3(0, 0.95, 0)
	tete.add_to_group("tete_ennemi")
	var col_tete = CollisionShape3D.new()
	col_tete.name = "CollisionTete"
	var shape_tete = BoxShape3D.new()
	shape_tete.size = Vector3(0.8, 0.5, 0.8)
	col_tete.shape = shape_tete
	tete.add_child(col_tete)
	cible.add_child(tete)

	var zone = Area3D.new()
	zone.name = "ZoneDetection"
	var col_zone = CollisionShape3D.new()
	var shape_zone = SphereShape3D.new()
	shape_zone.radius = 10.0
	col_zone.shape = shape_zone
	zone.add_child(col_zone)
	cible.add_child(zone)

	var ray = RayCast3D.new()
	ray.name = "LigneDeVue"
	ray.enabled = true
	ray.target_position = Vector3(0, 0, -10)
	ray.position = Vector3(0, 0.5, 0)
	ray.collision_mask = 1
	cible.add_child(ray)

	var nav = NavigationAgent3D.new()
	nav.name = "NavigationAgent3D"
	nav.path_desired_distance = 0.5
	nav.target_desired_distance = 0.5
	cible.add_child(nav)

	var timer_tir = Timer.new()
	timer_tir.name = "TimerTir"
	timer_tir.wait_time = 1.5
	timer_tir.one_shot = false
	timer_tir.autostart = true
	cible.add_child(timer_tir)

	add_child(cible)
	cible.setup_patrouille(p.x, p.y, p.z, decalage)

func _essayer_spawn_scene(scene_path: String, p: Vector3, decalage: float) -> String:
	# Retourne "" si OK, sinon la raison exacte de l'échec.
	if not ResourceLoader.exists(scene_path):
		return "ResourceLoader.exists('%s') == false" % scene_path
	var scene_enemy = load(scene_path)
	if not (scene_enemy is PackedScene):
		return "load('%s') n'est pas une PackedScene (type=%s)" % [scene_path, typeof(scene_enemy)]
	var cible = scene_enemy.instantiate()
	if cible == null:
		return "instantiate() a retourné null pour '%s'" % scene_path
	if not cible.has_method("setup_patrouille"):
		cible.free()
		return "la scène '%s' n'a pas setup_patrouille() (script manquant/incompatible)" % scene_path
	cible.name = "Ennemi"
	add_child(cible)
	cible.setup_patrouille(p.x, p.y, p.z, decalage)
	return ""

const MAX_ENNEMIS := 8

func _respawn_cibles():
	for cible in get_tree().get_nodes_in_group("ennemis"):
		if is_instance_valid(cible):
			cible.queue_free()
	# Aussi nettoyer les éventuelles cibles orphelines du groupe "cibles"
	for cible in get_tree().get_nodes_in_group("cibles"):
		if is_instance_valid(cible) and not cible.is_in_group("ennemis"):
			cible.queue_free()

	for i in range(MAX_ENNEMIS):
		var x = randf_range(-7.0, 7.0)
		var z = randf_range(-8.0, -2.0)
		var y = 0.75
		_spawn_une_cible(Vector3(x, y, z), float(i) * 0.9)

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

		var dir = Vector3(
			randf_range(-1.0, 1.0),
			randf_range(0.2, 1.0),
			randf_range(-1.0, 1.0)
		).normalized()
		var force = randf_range(force_min, force_max)
		debris.linear_velocity = dir * force
		debris.angular_velocity = Vector3(randf_range(-5, 5), randf_range(-5, 5), randf_range(-5, 5))

		get_tree().create_timer(1.0).timeout.connect(func():
			if is_instance_valid(debris):
				debris.queue_free()
		)

func ennemi_tue(pos: Vector3, headshot: bool = false) -> void:
	_creer_explosion(pos, headshot)
	score += 3 if headshot else 1
	label_score.text = "Score : " + str(score)
	call_deferred("_check_win")

func _on_tirer_pressed():
	if munitions <= 0 or en_rechargement:
		return

	munitions -= 1
	label_munitions.text = str(munitions) + " / " + str(max_munitions)

	_afficher_muzzle_flash()
	_jouer_anim_arme_tir()

	# Tir hitscan (raycast) depuis le centre de la caméra.
	# On part légèrement devant la caméra pour éviter de démarrer dans la
	# collision du joueur. Direction : -Z local caméra = vers l'avant (Godot 4).
	var direction = -camera.global_transform.basis.z.normalized()
	var origine = camera.global_position + direction * 0.5
	var fin = origine + direction * 500.0

	var space_state = get_world_3d().direct_space_state
	var exclude_list: Array = [joueur]
	var result = null
	# Boucle pour ignorer les Area3D non pertinentes (ex: ZoneDetection des ennemis)
	# qui bloquaient le tir sans compter comme un hit.
	for _i in range(16):
		var query = PhysicsRayQueryParameters3D.create(origine, fin)
		query.exclude = exclude_list
		query.collide_with_areas = true
		query.collide_with_bodies = true
		# Masque de collision : tous les calques (les ennemis/corps/têtes sont sur la couche 1 par défaut)
		query.collision_mask = 0xFFFFFFFF
		result = space_state.intersect_ray(query)
		if not result:
			break
		var hit_collider = result.collider
		# Ignorer les zones de détection / autres Area3D qui ne sont pas une tête
		if hit_collider is Area3D and not hit_collider.is_in_group("tete_ennemi"):
			exclude_list.append(hit_collider)
			result = null
			continue
		break

	var point_impact = fin
	if result:
		point_impact = result.position
		var collider = result.collider
		# Headshot : on a touché l'Area3D "Tete"
		if collider is Area3D and collider.is_in_group("tete_ennemi"):
			var ennemi = collider.get_parent()
			if ennemi and ennemi.has_method("prendre_degats"):
				ennemi.prendre_degats(1, true)
			elif ennemi and ennemi.is_in_group("cibles"):
				_creer_explosion(ennemi.global_position, true)
				ennemi.queue_free()
				score += 3
				label_score.text = "Score : " + str(score)
				call_deferred("_check_win")
		elif collider and collider.is_in_group("ennemis") and collider.has_method("prendre_degats"):
			collider.prendre_degats(1, false)
		elif collider and collider.is_in_group("cibles"):
			# Compatibilité avec anciennes cibles sans script IA
			var headshot = result.position.y > collider.global_position.y + 0.5
			_creer_explosion(collider.global_position, headshot)
			collider.queue_free()
			score += 3 if headshot else 1
			label_score.text = "Score : " + str(score)
			call_deferred("_check_win")

	_afficher_tracer(origine + direction * 0.3, point_impact)

func _afficher_tracer(debut: Vector3, fin: Vector3):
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
	_jouer_anim_arme_rechargement()
	get_tree().create_timer(1.5).timeout.connect(func():
		munitions = max_munitions
		en_rechargement = false
		if is_instance_valid(label_munitions):
			label_munitions.text = str(munitions) + " / " + str(max_munitions)
		_jouer_anim_arme_idle()
	)

func prendre_degats_joueur(montant: int) -> void:
	vie_joueur -= montant
	if vie_joueur < 0:
		vie_joueur = 0
	if label_vie:
		label_vie.text = "Vie : " + str(vie_joueur)
		# Couleur selon la vie
		if vie_joueur > 60:
			label_vie.add_theme_color_override("font_color", Color(0.4, 1.0, 0.4))
		elif vie_joueur > 30:
			label_vie.add_theme_color_override("font_color", Color(1.0, 0.8, 0.2))
		else:
			label_vie.add_theme_color_override("font_color", Color(1.0, 0.3, 0.3))
	if barre_vie:
		barre_vie.value = vie_joueur
	_flash_degats()
	if vie_joueur <= 0:
		_game_over()

func prendre_degats(montant: int) -> void:
	# Alias au cas où un ennemi appelle directement sur la scène
	prendre_degats_joueur(montant)

func _flash_degats() -> void:
	if not ecran_degats:
		return
	ecran_degats.color = Color(1, 0, 0, 0.35)
	var t = get_tree().create_timer(0.15)
	t.timeout.connect(func():
		if is_instance_valid(ecran_degats):
			ecran_degats.color = Color(1, 0, 0, 0.0)
	)

func _game_over() -> void:
	# Réinitialise le joueur (simple respawn)
	vie_joueur = vie_max_joueur
	if label_vie:
		label_vie.text = "Vie : " + str(vie_joueur)
		label_vie.add_theme_color_override("font_color", Color(0.4, 1.0, 0.4))
	if barre_vie:
		barre_vie.value = vie_joueur
	if joueur:
		joueur.position = Vector3(0, 2, 0)
		joueur.velocity = Vector3.ZERO
	# Feedback visuel
	if ecran_degats:
		ecran_degats.color = Color(0.8, 0, 0, 0.6)
		var t = get_tree().create_timer(0.4)
		t.timeout.connect(func():
			if is_instance_valid(ecran_degats):
				ecran_degats.color = Color(1, 0, 0, 0.0)
		)

func _check_win():
	var restantes = get_tree().get_nodes_in_group("ennemis")
	var alive = 0
	for c in restantes:
		if is_instance_valid(c) and not c.is_queued_for_deletion():
			alive += 1
	if alive == 0:
		_respawn_cibles()

func _input(event):
	if event is InputEventScreenTouch:
		if event.pressed:
			if joystick_touch_index == -1 and _is_in_joystick_area(event.position):
				joystick_touch_index = event.index
				_update_joystick_from_pos(event.position)
		else:
			if event.index == joystick_touch_index:
				_reset_joystick()

	if event is InputEventScreenDrag:
		if event.index == joystick_touch_index:
			_update_joystick_from_pos(event.position)
			return
		var screen_size = get_viewport().get_visible_rect().size
		if event.position.x > screen_size.x * 0.5:
			joueur.rotation.y -= event.relative.x * look_sensitivity
			camera.rotation.x -= event.relative.y * look_sensitivity
			camera.rotation.x = clamp(camera.rotation.x, deg_to_rad(-80), deg_to_rad(80))

func _physics_process(delta):
	if arme:
		arme.position = arme.position.lerp(position_initiale_arme, 10.0 * delta)
		# Balancement léger en marchant
		var moving = (bouton_haut or bouton_bas or bouton_gauche or bouton_droite or joystick_vector.length() > 0.1) and joueur and joueur.is_on_floor()
		if moving:
			arme_sway_time += delta * (8.0 if en_sprint else 5.0)
			arme.position.x = position_initiale_arme.x + sin(arme_sway_time * 1.2) * 0.008
			arme.position.y = position_initiale_arme.y + abs(sin(arme_sway_time * 2.4)) * 0.006
		else:
			arme_sway_time = lerp(arme_sway_time, 0.0, 5.0 * delta)
			arme.position.x = lerp(arme.position.x, position_initiale_arme.x, 5.0 * delta)
			arme.position.y = lerp(arme.position.y, position_initiale_arme.y, 5.0 * delta)

	# (Le mouvement des ennemis est géré par leur script ennemi_ia.gd)
	# On garde juste une sécurité : pas de logique de patrouille ici.

	if not joueur:
		return
	if not joueur.is_on_floor():
		joueur.velocity.y -= 9.8 * delta
	if bouton_sauter and joueur.is_on_floor():
		joueur.velocity.y = 8.0

	var direction = Vector3.ZERO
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
		direction += -joueur.global_transform.basis.z * (-input_vec.y)
		direction += joueur.global_transform.basis.x * input_vec.x

	direction.y = 0
	if direction != Vector3.ZERO:
		var intensity = clamp(input_vec.length(), 0.0, 1.0)
		direction = direction.normalized() * intensity

	var vitesse_actuelle = vitesse_sprint if en_sprint else vitesse_normale
	joueur.velocity.x = direction.x * vitesse_actuelle
	joueur.velocity.z = direction.z * vitesse_actuelle
	joueur.move_and_slide()


func _configurer_arme_no_clip(node: Node) -> void:
	# Empêche l'arme de traverser les murs : no_depth_test + render_priority, pas d'ombres
	if node is MeshInstance3D:
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mesh = node.mesh
		if mesh:
			var surface_count = mesh.get_surface_count()
			for surf in range(surface_count):
				var mat = node.get_active_material(surf)
				if mat is BaseMaterial3D:
					var m: BaseMaterial3D = mat.duplicate()
					m.no_depth_test = true
					m.render_priority = 1
					node.set_surface_override_material(surf, m)
				elif mat == null:
					var m2 = StandardMaterial3D.new()
					m2.no_depth_test = true
					m2.render_priority = 1
					node.set_surface_override_material(surf, m2)
	for child in node.get_children():
		_configurer_arme_no_clip(child)

func _creer_arme_fallback() -> void:
	# Fallback procédural si le GLB est absent
	var mat_arme = StandardMaterial3D.new()
	mat_arme.albedo_color = Color(0.12, 0.12, 0.12)
	mat_arme.roughness = 0.6
	mat_arme.metallic = 0.4
	mat_arme.no_depth_test = true
	mat_arme.render_priority = 1
	var canon = MeshInstance3D.new()
	canon.name = "Canon"
	var cyl = CylinderMesh.new()
	cyl.top_radius = 0.03
	cyl.bottom_radius = 0.04
	cyl.height = 0.42
	canon.mesh = cyl
	canon.material_override = mat_arme
	canon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	canon.rotation_degrees = Vector3(90, 0, 0)
	canon.position = Vector3(0.0, 0.0, -0.1)
	arme.add_child(canon)
	var poignee = MeshInstance3D.new()
	poignee.name = "Poignee"
	var box_poignee = BoxMesh.new()
	box_poignee.size = Vector3(0.07, 0.16, 0.1)
	poignee.mesh = box_poignee
	poignee.material_override = mat_arme
	poignee.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	poignee.position = Vector3(0.0, -0.12, 0.05)
	arme.add_child(poignee)

func _afficher_muzzle_flash() -> void:
	if not muzzle_flash:
		return
	muzzle_flash.visible = true
	muzzle_flash.scale = Vector3(1.3, 1.3, 1.3)
	var t = create_tween()
	t.tween_property(muzzle_flash, "scale", Vector3(1.0, 1.0, 1.0), 0.05)
	get_tree().create_timer(0.06).timeout.connect(func():
		if is_instance_valid(muzzle_flash):
			muzzle_flash.visible = false
	)

func _jouer_anim_arme_tir() -> void:
	if arme_anim_player and arme_anim_shoot != "" and arme_anim_player.has_animation(arme_anim_shoot):
		arme_anim_player.stop()
		arme_anim_player.play(arme_anim_shoot)
		return
	# Fallback : recul avec Tween (pas d'anim de tir dans le GLB)
	if arme:
		var t = create_tween()
		var base_z = position_initiale_arme.z
		t.tween_property(arme, "position:z", base_z + 0.08, 0.04).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		t.tween_property(arme, "position:z", base_z, 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

func _jouer_anim_arme_rechargement() -> void:
	if arme_anim_player and arme_anim_reload != "" and arme_anim_player.has_animation(arme_anim_reload):
		arme_anim_player.play(arme_anim_reload)
		return
	# Fallback : inclinaison de l'arme pendant le rechargement
	if arme:
		var t = create_tween()
		t.tween_property(arme, "rotation_degrees:x", -25.0, 0.2).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		t.tween_property(arme, "rotation_degrees:x", -25.0, 0.9)
		t.tween_property(arme, "rotation_degrees:x", 0.0, 0.25).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

func _jouer_anim_arme_idle() -> void:
	if arme_anim_player and arme_anim_idle != "" and arme_anim_player.has_animation(arme_anim_idle):
		if arme_anim_player.current_animation != arme_anim_idle:
			arme_anim_player.play(arme_anim_idle)

func _on_arme_anim_finished(anim_name: StringName) -> void:
	# Après tir/rechargement, revenir à idle
	var n = String(anim_name)
	if n == arme_anim_shoot or n == arme_anim_reload:
		_jouer_anim_arme_idle()

func _afficher_erreur_spawn(msg: String) -> void:
	# Affiche la raison du fallback à l'écran (une seule fois) pour ne pas être silencieux.
	if _enemy_fallback_reported:
		return
	_enemy_fallback_reported = true
	var canvas = get_node_or_null("UI")
	if canvas == null:
		return
	var panel = PanelContainer.new()
	panel.name = "EnemyFallbackError"
	panel.anchor_left = 0.0
	panel.anchor_top = 1.0
	panel.anchor_right = 1.0
	panel.anchor_bottom = 1.0
	panel.offset_left = 10
	panel.offset_top = -110
	panel.offset_right = -10
	panel.offset_bottom = -10
	var style = StyleBoxFlat.new()
	style.bg_color = Color(0.6, 0.0, 0.0, 0.85)
	panel.add_theme_stylebox_override("panel", style)
	var lbl = Label.new()
	lbl.text = msg
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.add_theme_font_size_override("font_size", 18)
	lbl.add_theme_color_override("font_color", Color(1, 1, 0.8))
	panel.add_child(lbl)
	canvas.add_child(panel)
