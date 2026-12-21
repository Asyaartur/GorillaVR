extends CharacterBody3D
# Gorilla Tag style movement: hands stick to surfaces and move your body.

const HAND_RADIUS = 0.07
const ARM_LENGTH = 1.0      # max reach from head
const JUMP_BOOST = 1.2      # higher = bigger jumps
const MAX_SPEED = 7.5
const GRAVITY = 9.8
const SNAP_TURN = 45.0

var origin = XROrigin3D.new()
var camera = XRCamera3D.new()
var body_shape = CollisionShape3D.new()
var controllers = []
var hands = []       # visible placeholder hands
var arms = []
var hand_pos = []
var history = []
var was_touching = false
var can_turn = true

func _ready():
	collision_layer = 2
	collision_mask = 1
	var sphere = SphereShape3D.new()
	sphere.radius = 0.2
	body_shape.shape = sphere
	body_shape.position = Vector3(0, 0.8, 0)
	add_child(body_shape)
	add_child(origin)
	origin.add_child(camera)
	camera.position = Vector3(0, 1.2, 0)

	var fur = StandardMaterial3D.new()
	fur.albedo_color = Color(0.25, 0.17, 0.12)
	for tracker in ["left_hand", "right_hand"]:
		var c = XRController3D.new()
		c.tracker = tracker
		c.pose = &"grip_pose"
		origin.add_child(c)
		controllers.append(c)

		var hand = MeshInstance3D.new()
		var hm = SphereMesh.new()
		hm.radius = HAND_RADIUS
		hm.height = HAND_RADIUS * 2
		hm.material = fur
		hand.mesh = hm
		hand.top_level = true
		add_child(hand)
		hands.append(hand)

		var arm = MeshInstance3D.new()
		var am = CylinderMesh.new()
		am.top_radius = 0.045
		am.bottom_radius = 0.06
		am.height = 1.0
		am.material = fur
		arm.mesh = am
		arm.top_level = true
		add_child(arm)
		arms.append(arm)

		hand_pos.append(global_position + Vector3(0, 0.8, 0))

func _physics_process(delta):
	# Keep the body collider under your head
	body_shape.global_position = camera.global_position + Vector3(0, -0.25, 0)

	var push = Vector3.ZERO
	var touching = 0
	for i in 2:
		var target = _hand_target(i)
		if hand_pos[i].distance_to(target) > 0.8:
			hand_pos[i] = target   # came unstuck
		var motion = target - hand_pos[i]
		var fraction = _sweep(hand_pos[i], motion)
		if fraction < 1.0:
			hand_pos[i] += motion * fraction
			push += hand_pos[i] - target
			touching += 1
			if not was_touching:
				controllers[i].trigger_haptic_pulse("haptic", 0, 0.3, 0.05, 0)
		else:
			hand_pos[i] = target

	var before = global_position
	if touching > 0:
		_move(push / touching)
		velocity = (global_position - before) / delta
		history.append(velocity)
		if history.size() > 8:
			history.pop_front()
	else:
		if was_touching and history.size() > 0:
			var avg = Vector3.ZERO
			for v in history:
				avg += v
			avg /= history.size()
			if avg.length() > 1.0:
				velocity = (avg * JUMP_BOOST).limit_length(MAX_SPEED)
			history.clear()
		velocity.y -= GRAVITY * delta
		var hit = _move(velocity * delta)
		if hit:
			var n = hit.get_normal()
			velocity = velocity.slide(n)
			if n.y > 0.7:
				velocity = velocity.move_toward(Vector3.ZERO, 8.0 * delta)
	was_touching = touching > 0

	_turn()
	_draw_arms()
	if global_position.y < -10:
		global_position = Vector3(0, 0.5, 0)
		velocity = Vector3.ZERO

func _hand_target(i):
	var head = camera.global_position
	return head + (controllers[i].global_position - head).limit_length(ARM_LENGTH)

func _move(motion):
	var hit = move_and_collide(motion)
	if hit:
		move_and_collide(hit.get_remainder().slide(hit.get_normal()))
	return hit

func _sweep(from, motion):
	var q = PhysicsShapeQueryParameters3D.new()
	var s = SphereShape3D.new()
	s.radius = HAND_RADIUS
	q.shape = s
	q.transform = Transform3D(Basis(), from)
	q.motion = motion
	q.collision_mask = 1
	return get_world_3d().direct_space_state.cast_motion(q)[0]

func _turn():
	var x = controllers[1].get_vector2("primary").x
	if abs(x) < 0.3:
		can_turn = true
	elif can_turn and abs(x) > 0.7:
		can_turn = false
		var pivot = camera.global_position
		var rot = Basis(Vector3.UP, deg_to_rad(-SNAP_TURN * sign(x)))
		global_position = pivot + rot * (global_position - pivot)
		origin.global_basis = rot * origin.global_basis
		for i in 2:
			hand_pos[i] = pivot + rot * (hand_pos[i] - pivot)
		velocity = rot * velocity

func _draw_arms():
	var head = camera.global_position
	var side = camera.global_basis.x
	side.y = 0
	side = side.normalized()
	for i in 2:
		hands[i].global_position = hand_pos[i]
		var shoulder = head + side * (-0.18 if i == 0 else 0.18) + Vector3(0, -0.25, 0)
		var dir = hand_pos[i] - shoulder
		if dir.length() < 0.05:
			continue
		var b = Basis(Quaternion(Vector3.UP, dir.normalized()))
		b.y *= dir.length()
		arms[i].global_transform = Transform3D(b, shoulder + dir * 0.5)
