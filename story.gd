extends Node3D
# Quest: claim steel balls from the NPC, stab yourself with the arrow, get Tusk.

@export var tusk_offset := Vector3(0.45, -0.1, 0.6)  # right, up, behind
@export var tusk_scale := 1.3
@export var tusk_yaw := 180.0        # change if Tusk faces the wrong way
@export var nail_speed := 18.0
@export var nail_force := 2.0
@export var nail_regrow := 5.0       # seconds for one nail per hand

var main
var player
var npc_pos := Vector3(2, 0.7, -2)
var npc_label: Label3D
var arrow: Node3D
var arrow_hand := -1
var tusk: Node3D
var aims = []
var was_grip = [false, false]
var nails = [[], []]
var spin_time = [0.0, 0.0]
var regrow = [0.0, 0.0]
var shots = []
var time := 0.0
var nail_mat := StandardMaterial3D.new()

func _ready():
	nail_mat.albedo_color = Color(0, 1, 1)
	nail_mat.emission_enabled = true
	nail_mat.emission = Color(0, 0.7, 0.8)
	main._box(npc_pos, Vector3(0.5, 1.4, 0.3), Color(0.5, 0.2, 0.6))
	npc_label = _label("STEEL BALLS\ntouch me + grip", npc_pos + Vector3(0, 0.95, 0))
	arrow = preload("res://stand_arrow.glb").instantiate()
	arrow.scale = Vector3.ONE * 0.5
	add_child(arrow)
	_lay_arrow(Vector3(-2, 0.02, -2))
	for t in ["left_hand", "right_hand"]:
		var c = XRController3D.new()
		c.tracker = t
		c.pose = &"aim"
		player.origin.add_child(c)
		aims.append(c)

func _label(text, pos):
	var l = Label3D.new()
	l.text = text
	l.position = pos
	l.pixel_size = 0.002
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	add_child(l)
	return l

func _lay_arrow(pos):
	arrow.global_position = pos
	arrow.rotation_degrees = Vector3(-90, 0, 0)
	arrow.scale = Vector3.ONE * 0.5

# Called by the player before normal grabbing. True = hand is busy here.
func grip(i):
	var down = player.controllers[i].get_float("grip") > 0.5
	var pressed = down and not was_grip[i]
	was_grip[i] = down
	var hand = player.hand_pos[i]
	if arrow_hand == i:
		if down:
			return true
		arrow_hand = -1
		_lay_arrow(Vector3(hand.x, max(hand.y - 0.05, 0.02), hand.z))
		return false
	if not pressed or player.held[i] or player.anchor[i] != null:
		return false
	if not player.balls[0]:
		var near = hand.clamp(npc_pos - Vector3(0.25, 0.7, 0.15), npc_pos + Vector3(0.25, 0.7, 0.15))
		if hand.distance_to(near) < 0.2:
			_give_balls(i)
			return true
	if arrow and arrow_hand < 0 and hand.distance_to(arrow.global_position) < 0.3:
		arrow_hand = i
		return true
	return false

func _give_balls(i):
	for k in 2:
		var ball = main._ball()
		player.balls[k] = ball
		ball.holster()
		player.holsters[k].visible = true
	npc_label.text = "The Spin is yours"
	player.controllers[i].trigger_haptic_pulse("haptic", 0, 1.0, 0.3, 0)

func _physics_process(delta):
	time += delta
	if arrow_hand >= 0:
		_hold_arrow()
	if tusk:
		var facing = Basis.looking_at(player.body_dir)
		var neck = player.camera.global_position
		var want = neck + facing * tusk_offset + Vector3(0, sin(time * 2.0) * 0.05, 0)
		tusk.global_position = tusk.global_position.lerp(want, min(delta * 5.0, 1.0))
		tusk.global_basis = (facing * Basis(Vector3.UP, deg_to_rad(tusk_yaw))).scaled(Vector3.ONE * tusk_scale)
		for i in 2:
			_nail_hand(i, delta)
	_move_shots(delta)

func _hold_arrow():
	var dir = -aims[arrow_hand].global_basis.z.normalized()
	var center = player.hand_pos[arrow_hand] + dir * 0.1
	arrow.global_position = center
	arrow.global_basis = Basis(Quaternion(Vector3.UP, dir)).scaled(Vector3.ONE * 0.5)
	# Stab: the tip is at your chest and points into you
	var chest = player.camera.global_position + Vector3(0, -0.25, 0)
	var tip = center + dir * 0.25
	if tip.distance_to(chest) < 0.2 and dir.dot((chest - center).normalized()) > 0.5:
		_get_tusk()

func _get_tusk():
	player.controllers[arrow_hand].trigger_haptic_pulse("haptic", 0, 1.0, 0.8, 0)
	arrow_hand = -1
	arrow.queue_free()
	arrow = null
	tusk = preload("res://tusk_act_1.glb").instantiate()
	add_child(tusk)
	tusk.global_position = player.camera.global_position
	for i in 2:
		for k in 4:   # four finger nails along the front edge
			_add_nail(i, Vector3(-0.048 + k * 0.032, 0.069, -0.075), 0.0)
		var inner = 1.0 if i == 0 else -1.0   # thumb nail on the inner side
		_add_nail(i, Vector3(0.069 * inner, 0.02, -0.06), 90.0)
	var l = _label("TUSK ACT 1", player.camera.global_position + player.body_dir * 1.2)
	get_tree().create_timer(3.0).timeout.connect(l.queue_free)

func _add_nail(i, pos, roll):
	var nail = _nail_mesh()
	nail.position = pos
	nail.rotation_degrees.z = roll
	player.hands[i].add_child(nail)
	nails[i].append(nail)

# A flat plate; it points along -Z, the same way it shoots
func _nail_mesh():
	var mesh = BoxMesh.new()
	mesh.size = Vector3(0.025, 0.007, 0.055)
	mesh.material = nail_mat
	var mi = MeshInstance3D.new()
	mi.mesh = mesh
	return mi

func _nail_hand(i, delta):
	var ready_nails = nails[i].filter(func(n): return n.visible)
	if ready_nails.size() < 5:
		regrow[i] += delta
		if regrow[i] >= nail_regrow:
			regrow[i] = 0.0
			nails[i].filter(func(n): return not n.visible)[0].visible = true
	var busy = player.held[i] or arrow_hand == i
	var down = player.controllers[i].get_float("trigger") > 0.5
	if ready_nails.is_empty() or busy:
		spin_time[i] = 0.0
		return
	var nail = ready_nails.back()
	if down:
		spin_time[i] += delta
		nail.rotate_object_local(Vector3.UP, 35.0 * delta)
		nail.scale = Vector3.ONE * min(1.0 + spin_time[i], 1.6)
	elif spin_time[i] > 0.0:
		_shoot(i, nail.global_position, -player.hands[i].global_basis.z.normalized())
		nail.rotation_degrees = Vector3(0, 0, 90 if nail == nails[i][4] else 0)
		nail.visible = false
		nail.scale = Vector3.ONE
		spin_time[i] = 0.0

func _shoot(i, from, dir):
	var holder = Node3D.new()
	var mesh = _nail_mesh()
	mesh.scale = Vector3.ONE * 1.5
	holder.add_child(mesh)
	add_child(holder)
	holder.global_transform = Transform3D(Basis(Quaternion(Vector3.FORWARD, dir)), from)
	shots.append({"node": holder, "vel": dir * nail_speed, "life": 3.0, "stuck": false})
	player.controllers[i].trigger_haptic_pulse("haptic", 0, 0.8, 0.1, 0)

func _move_shots(delta):
	for s in shots.duplicate():
		s.life -= delta
		var node = s.node
		if s.life <= 0.0:
			node.queue_free()
			shots.erase(s)
			continue
		if s.stuck:
			continue
		node.get_child(0).rotate_object_local(Vector3.UP, 45.0 * delta)
		var next = node.global_position + s.vel * delta
		var q = PhysicsRayQueryParameters3D.create(node.global_position, next, 1 | 4)
		var hit = get_world_3d().direct_space_state.intersect_ray(q)
		if hit:
			node.global_position = hit.position
			s.stuck = true
			if hit.collider is RigidBody3D and not hit.collider.freeze:
				hit.collider.apply_impulse(s.vel.normalized() * nail_force, hit.position - hit.collider.global_position)
				s.life = 0.0
		else:
			node.global_position = next
