extends CharacterBody3D
# Gorilla Tag style movement: hands stick to surfaces and move your body.

const PALM = 0.13            # size of the square palm
const ARM_LENGTH = 1.3      # max reach from head
const ARM_SCALE = 1.25      # longer gorilla arms
const JUMP_BOOST = 1.2      # higher = bigger jumps
const MAX_SPEED = 7.5
const GRAVITY = 9.8
const SNAP_TURN = 45.0
const EYE_HEIGHT = 0.95     # how high your eyes are in game (lower = easier to reach floor)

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

		var hand = MeshInstance3D.new()
		var hm = BoxMesh.new()
		hm.size = Vector3.ONE * PALM
		hm.material = fur
		hand.mesh = hm
		hand.top_level = true
		add_child(hand)
		hands.append(hand)

		hand_pos.append(global_position + Vector3(0, 0.8, 0))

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
	_draw_palms()
	if global_position.y < -10:
		global_position = Vector3(0, 0.5, 0)
		velocity = Vector3.ZERO

# Lowers your view to gorilla height once tracking starts. Press B to redo it.
func _calibrate(delta):
	if camera.position.y > 0.5 and camera.position != Vector3(0, 1.2, 0):
		tracked_time += delta
	var redo = controllers[1].is_button_pressed("by_button")
	if (not calibrated and tracked_time > 1.0) or redo:
		calibrated = true
		origin.position.y = EYE_HEIGHT - camera.position.y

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
	q.transform = Transform3D(controllers[i].global_basis.orthonormalized(), at)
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

func _draw_palms():
	for i in 2:
		hands[i].global_transform = Transform3D(controllers[i].global_basis.orthonormalized(), hand_pos[i])
