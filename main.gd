extends Node3D

func _ready():
	var xr = XRServer.find_interface("OpenXR")
	if xr and xr.is_initialized():
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		get_viewport().use_xr = true

	var env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.5, 0.75, 0.95)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.6, 0.6, 0.6)
	var we = WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 30, 0)
	add_child(sun)

	_box(Vector3(0, -0.5, 0), Vector3(60, 1, 60), Color(0.25, 0.55, 0.25))
	for side in [-1, 1]:
		_box(Vector3(30 * side, 3, 0), Vector3(1, 6, 60), Color(0.4, 0.4, 0.45))
		_box(Vector3(0, 3, 30 * side), Vector3(60, 6, 1), Color(0.4, 0.4, 0.45))
	# Trees to climb
	for p in [Vector3(4, 0, -4), Vector3(-5, 0, -6), Vector3(7, 0, 3), Vector3(-6, 0, 5), Vector3(0, 0, -10)]:
		_tree(p)
	# Parkour blocks
	for i in 5:
		_box(Vector3(-3 + i * 1.6, 0.3 + i * 0.35, -5.5), Vector3(1, 0.6 + i * 0.7, 1), Color(0.6, 0.45, 0.3))

	# Things to grab and throw
	for i in 6:
		_ball(Vector3(-1.5 + i * 0.6, 0.2, -2))

	# Targets to knock over
	for x in [-3, 0, 3]:
		_target(Vector3(x, 0.6, -8))

	var player = preload("res://player.gd").new()
	player.position = Vector3(0, 0.05, 0)
	add_child(player)

func _ball(pos):
	var body = preload("res://ball.gd").new()
	body.position = pos
	body.collision_layer = 4
	body.collision_mask = 1 | 4
	body.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	var shape = SphereShape3D.new()
	shape.radius = 0.1
	var col = CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)
	var mesh = SphereMesh.new()
	mesh.radius = 0.1
	mesh.height = 0.2
	var mat = StandardMaterial3D.new()
	mat.albedo_color = Color(0.9, 0.8, 0.1)
	mesh.material = mat
	var mi = MeshInstance3D.new()
	mi.mesh = mesh
	body.add_child(mi)
	add_child(body)

func _target(pos):
	var body = RigidBody3D.new()
	body.position = pos
	body.collision_layer = 4
	body.collision_mask = 1 | 4
	body.add_to_group("targets")
	var mesh = BoxMesh.new()
	mesh.size = Vector3(0.4, 1.2, 0.4)
	var mat = StandardMaterial3D.new()
	mat.albedo_color = Color(0.85, 0.15, 0.1)
	mesh.material = mat
	var mi = MeshInstance3D.new()
	mi.mesh = mesh
	body.add_child(mi)
	var shape = BoxShape3D.new()
	shape.size = mesh.size
	var col = CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)
	add_child(body)

func _box(pos, size, color):
	var shape = BoxShape3D.new()
	shape.size = size
	var mesh = BoxMesh.new()
	mesh.size = size
	_solid(pos, shape, mesh, color)

func _tree(pos):
	var shape = CylinderShape3D.new()
	shape.radius = 0.4
	shape.height = 5.0
	var mesh = CylinderMesh.new()
	mesh.top_radius = 0.4
	mesh.bottom_radius = 0.4
	mesh.height = 5.0
	_solid(pos + Vector3(0, 2.5, 0), shape, mesh, Color(0.4, 0.26, 0.13))
	var top = BoxShape3D.new()
	top.size = Vector3(2.5, 0.4, 2.5)
	var leaves = BoxMesh.new()
	leaves.size = top.size
	_solid(pos + Vector3(0, 5.2, 0), top, leaves, Color(0.15, 0.4, 0.15))

func _solid(pos, shape, mesh, color):
	var body = StaticBody3D.new()
	body.position = pos
	var col = CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)
	var mat = StandardMaterial3D.new()
	mat.albedo_color = color
	mesh.material = mat
	var mi = MeshInstance3D.new()
	mi.mesh = mesh
	body.add_child(mi)
	add_child(body)
