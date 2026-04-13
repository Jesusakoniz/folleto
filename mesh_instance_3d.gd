extends MeshInstance3D

@export var texture_front: Texture2D
@export var texture_back: Texture2D
@export var rotation_speed: float = 0.4

var mat_front: StandardMaterial3D
var mat_back: StandardMaterial3D
var dragging := false
var last_mouse_x := 0.0

func _ready():
	# Material del frente — cara normal visible
	mat_front = StandardMaterial3D.new()
	mat_front.albedo_texture = texture_front
	mat_front.cull_mode = BaseMaterial3D.CULL_BACK   # oculta si ves por atrás
	mat_front.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR

	# Material del reverso — cara opuesta visible
	mat_back = StandardMaterial3D.new()
	mat_back.albedo_texture = texture_back
	mat_back.cull_mode = BaseMaterial3D.CULL_FRONT   # oculta si ves por el frente
	mat_back.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR

	# Asigna los dos materiales al mismo QuadMesh
	# El QuadMesh tiene surface 0 → necesitas duplicar el mesh con 2 surfaces
	# O más fácil: usa dos QuadMesh hijos (ver nota abajo)
	set_surface_override_material(0, mat_front)

func _input(event):
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			dragging = event.pressed
			last_mouse_x = event.position.x

	if event is InputEventMouseMotion and dragging:
		var delta_x = event.position.x - last_mouse_x
		rotation.y += delta_x * rotation_speed * 0.01
		last_mouse_x = event.position.x
