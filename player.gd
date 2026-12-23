extends CharacterBody3D
# Gorilla Tag style movement: hands stick to surfaces and move your body.

const PALM = 0.13            # size of the square palm
const ARM_LENGTH = 1.3      # max reach from head
const ARM_SCALE = 1.25      # longer gorilla arms
const JUMP_BOOST = 1.2      # higher = bigger jumps
const MAX_SPEED = 7.5
const GRAVITY = 9.8
const SNAP_TURN = 45.0
const EYE_HEIGHT = 0.85     # how high your eyes are in game (lower = easier to reach floor)

var origin = XROrigin3D.new()
var camera = XRCamera3D.new()
var body_shape = CollisionShape3D.new()
var controllers = []
var hands = []       # visible placeholder hands
var hand_pos = []
var history = []
var was_touching = false
var can_turn = true
var tracked_time = 0.0
var calibrated = false
var anchor = [null, null]   # spot a hand is holding on to
var held = [null, null]     # object a hand is carrying
var last_thrown = [null, null]
var balls = [null, null]
var holsters = []
var story
var body_dir = Vector3.FORWARD   # which way your hips face
var last_hand = [Vector3.ZERO, Vector3.ZERO]
var throw_vel = [Vector3.ZERO, Vector3.ZERO]

func _ready():
	collision_layer = 2
	collision_mask = 1
	var capsule = CapsuleShape3D.new()
	capsule.radius = 0.2
	capsule.height = 1.3
	body_shape.shape = capsule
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
		c.pose = &"grip"
		origin.add_child(c)
		controllers.append(c)
		c.button_pressed.connect(_on_button.bind(controllers.size() - 1))

		var hand = MeshInstance3D.new()
		var hm = BoxMesh.new()
		hm.size = Vector3.ONE * PALM
		hm.material = fur
		hand.mesh = hm
		hand.top_level = true
		add_child(hand)
		hands.append(hand)

		hand_pos.append(global_position + Vector3(0, 0.8, 0))
	for i in 2:
		holsters.append(_make_holster())
		holsters[i].visible = false

func _physics_process(delta):
	# Body collider reaches from your head down to the floor, so you stand at real height
	_calibrate(delta)
	var height = clamp(camera.position.y + origin.position.y, 0.5, 2.0)
	body_shape.shape.height = height
	body_shape.global_position = camera.global_position + Vector3(0, -height / 2.0, 0)

	var push = Vector3.ZERO
	var touching = 0
	for i in 2:
		var target = _hand_target(i)
		_grip(i)
		if anchor[i] != null:   # holding on: climb and swing
			hand_pos[i] = anchor[i]
			push += anchor[i] - target
			touching += 1
			continue
		if hand_pos[i].distance_to(target) > 0.8:
			hand_pos[i] = target   # came unstuck
		var q = _palm_query(i, hand_pos[i])
		var start = _unstick(q, hand_pos[i])
		var motion = target - start
		q.transform.origin = start
		q.motion = motion
		var fraction = get_world_3d().direct_space_state.cast_motion(q)[0]
		if fraction < 1.0 or start != hand_pos[i]:
			hand_pos[i] = start + motion * fraction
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
	_carry(delta)
	_update_holsters(delta)
	_draw_palms()
	if global_position.y < -10:
		global_position = Vector3(0, 0.5, 0)
		velocity = Vector3.ZERO
		anchor = [null, null]

# Lowers your view to gorilla height once tracking starts. Press B to redo it.
func _calibrate(delta):
	if camera.position.y > 0.5 and camera.position != Vector3(0, 1.2, 0):
		tracked_time += delta
	var redo = controllers[1].is_button_pressed("by_button")
	if (not calibrated and tracked_time > 1.0) or redo:
		calibrated = true
		origin.position.y = EYE_HEIGHT - camera.position.y

func _grip(i):
	if story and story.grip(i):
		return
	if controllers[i].get_float("grip") < 0.5:
		anchor[i] = null
		if held[i]:
			if held[i].has_method("holster") and _near_holster(i):
				held[i].holster()
			elif held[i].has_method("released"):
				held[i].released(throw_vel[i])
				last_thrown[i] = held[i]
			else:
				held[i].freeze = false
				held[i].linear_velocity = throw_vel[i]
			held[i] = null
		return
	if held[i] or anchor[i] != null:
		return
	for b in balls:
		if b and (b.holstered or not b.freeze) and min(hand_pos[i].distance_to(b.global_position),
				_grab_point(i).distance_to(b.global_position)) < 0.2:
			held[i] = b
			b.grabbed(hands[i])
			controllers[i].trigger_haptic_pulse("haptic", 0, 0.6, 0.08, 0)
			return
	var q = _palm_query(i, hand_pos[i])
	q.shape.size = Vector3.ONE * PALM * 1.8   # a bit of reach
	q.collision_mask = 1 | 4
	var found = get_world_3d().direct_space_state.intersect_shape(q, 8)
	for f in found:
		var obj = f.collider
		if obj is RigidBody3D and not obj.freeze:
			held[i] = obj
			if obj.has_method("grabbed"):
				obj.grabbed(hands[i])
			else:
				obj.freeze = true
			controllers[i].trigger_haptic_pulse("haptic", 0, 0.6, 0.08, 0)
			return
	for f in found:
		if f.collider is StaticBody3D:
			anchor[i] = hand_pos[i]
			controllers[i].trigger_haptic_pulse("haptic", 0, 0.6, 0.08, 0)
			return

func _carry(delta):
	for i in 2:
		throw_vel[i] = throw_vel[i].lerp((hand_pos[i] - last_hand[i]) / delta, 0.3)
		last_hand[i] = hand_pos[i]
		if held[i]:
			held[i].global_position = _grab_point(i)
			if held[i].has_method("charge"):
				held[i].charge(controllers[i], origin.global_basis, delta)

# A (right) or X (left) calls your last thrown ball back
func _on_button(button, i):
	if button == "ax_button" and not held[i] and last_thrown[i]:
		if not last_thrown[i].freeze:
			last_thrown[i].start_return(hands[i])

func _make_holster():
	var root = Node3D.new()
	root.top_level = true
	var leather = StandardMaterial3D.new()
	leather.albedo_color = Color(0.45, 0.25, 0.1)
	leather.cull_mode = BaseMaterial3D.CULL_DISABLED
	var pouch = CylinderMesh.new()
	pouch.top_radius = 0.095
	pouch.bottom_radius = 0.06
	pouch.height = 0.11
	pouch.cap_top = false
	var strap = BoxMesh.new()
	strap.size = Vector3(0.035, 0.14, 0.012)
	for part in [[pouch, Vector3(0, -0.035, 0)], [strap, Vector3(0, 0.06, 0.095)]]:
		var mi = MeshInstance3D.new()
		part[0].material = leather
		mi.mesh = part[0]
		mi.position = part[1]
		root.add_child(mi)
	add_child(root)
	return root

# Hips only turn when your head AND hands turn together (a real body turn)
func _update_body_dir(delta):
	var head = -camera.global_basis.z
	head.y = 0
	if head.length() < 0.4:   # looking straight up or down
		return
	var head_angle = body_dir.signed_angle_to(head.normalized(), Vector3.UP)
	var turn = 0.0
	var across = controllers[1].global_position - controllers[0].global_position
	across.y = 0
	if across.length() > 0.2:
		var hands_angle = body_dir.signed_angle_to(Vector3.UP.cross(across).normalized(), Vector3.UP)
		if sign(hands_angle) == sign(head_angle):
			var both = min(abs(head_angle), abs(hands_angle))
			turn = sign(head_angle) * max(both - deg_to_rad(15), 0.0)
	if abs(head_angle) > deg_to_rad(100):   # too far for just a neck
		turn = sign(head_angle) * (abs(head_angle) - deg_to_rad(100))
	body_dir = body_dir.rotated(Vector3.UP, turn * min(delta * 6.0, 1.0)).normalized()

func _near_holster(i):
	for h in holsters:
		if _grab_point(i).distance_to(h.global_position) < 0.2 or hand_pos[i].distance_to(h.global_position) < 0.18:
			return true
	return false

# Keeps the holsters on your hips and brings lost balls home
func _update_holsters(delta):
	_update_body_dir(delta)
	var facing = Basis.looking_at(body_dir)
	# The neck stays put when you only look around
	var neck = camera.global_position + camera.global_basis * Vector3(0, -0.08, 0.09)
	for i in 2:
		var side = -0.24 if i == 0 else 0.24
		var at = neck + facing * Vector3(side, -0.34, -0.08)
		holsters[i].global_transform = Transform3D(facing, at)
		var b = balls[i]
		if not b:
			continue
		if b.holstered:
			b.global_position = at
		elif b.state == b.IDLE:
			b.idle_time += delta
			if b.idle_time > 4.0 or b.global_position.y < -5:
				b.holster()

func _palm_basis(i):
	var node = story.aims[i] if story else controllers[i]
	return node.global_basis.orthonormalized()

# Where a ball sits: just past the nail tips
func _grab_point(i):
	return hand_pos[i] + _palm_basis(i) * Vector3(0, -0.02, -0.18)

func _hand_target(i):
	var head = camera.global_position
	return head + ((controllers[i].global_position - head) * ARM_SCALE).limit_length(ARM_LENGTH)

func _move(motion):
	var hit = move_and_collide(motion)
	if hit:
		move_and_collide(hit.get_remainder().slide(hit.get_normal()))
	return hit

func _palm_query(i, at):
	var q = PhysicsShapeQueryParameters3D.new()
	var box = BoxShape3D.new()
	box.size = Vector3.ONE * PALM
	q.shape = box
	q.transform = Transform3D(_palm_basis(i), at)
	q.collision_mask = 1
	return q

# Pushes a palm back out if turning your wrist put a corner inside something
func _unstick(q, pos):
	for k in 3:
		q.transform.origin = pos
		var points = get_world_3d().direct_space_state.collide_shape(q, 1)
		if points.is_empty():
			break
		var out = points[1] - points[0]
		pos += out + out.normalized() * 0.001
	return pos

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
		body_dir = rot * body_dir
		for i in 2:
			if anchor[i] != null:
				anchor[i] = pivot + rot * (anchor[i] - pivot)
			last_hand[i] = pivot + rot * (last_hand[i] - pivot)

func _draw_palms():
	for i in 2:
		hands[i].global_transform = Transform3D(_palm_basis(i), hand_pos[i])
