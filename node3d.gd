extends Node3D

var joueur: CharacterBody3D
var camera: Camera3D

func _ready():
		# 1. Création du SOL
			var sol = StaticBody3D.new()
				var mesh_sol = MeshInstance3D.new()
					mesh_sol.mesh = BoxMesh.new()
						mesh_sol.mesh.size = Vector3(20, 1, 20)
							mesh_sol.position.y = -0.5
								var col_sol = CollisionShape3D.new()
									col_sol.shape = BoxShape3D.new()
										col_sol.shape.size = Vector3(20, 1, 20)
											sol.add_child(mesh_sol)
												sol.add_child(col_sol)
													add_child(sol)
													
														# 2. Création du JOUEUR
															joueur = CharacterBody3D.new()
																joueur.position = Vector3(0, 2, 0)
																	var mesh_joueur = MeshInstance3D.new()
																		mesh_joueur.mesh .shape _jourhape.size = hiljoueur)
																			joueur.hid(col_
																			child(
																					# 3.Canew()
																						amera.n = Vector3(0, 6, 10mertion_de Vector, 0)
																							ra)
																							
																								#ae l LUMRE
																								ioight3D.lumiererees = (-45, -ald(lumisics_pdelta)nr.is_o():
																											elocit.8 * d
																												 Vecto.ZERO
																												ut.is_aressed(ht"):ectinut.is_pui_:ectionut.is_presoirecti1
																													if Input.in_presd("ui_irecti ueur.vx = direction0
																														ur.velocity.z = dirtion.z * 5.0
																															joueur.movecae.psito.x =oe.posiin.x
																																mera.otionz  jur.positonz+ 0)"))
																			))
