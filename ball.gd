extends RigidBody3D
# Spin ball. Tweak the values below.

@export_group("Spin")
@export var max_spin := 100.0
@export var trigger_charge_rate := 60.0   # per second holding trigger
@export var twist_charge_rate := 90.0     # per second twisting wrist
@export var twist_threshold := 4.0        # wrist speed (rad/s) that counts
@export_group("Flight")
@export var curve_strength := 1.2
@export var throw_boost := 1.3
@export_group("Aim assist")
@export var aim_charge_needed := 70.0     # percent of max spin
@export var aim_cone_degrees := 20.0
@export var aim_range := 25.0
@export var aim_turn_speed := 1.2         # higher = stronger steering
@export_group("Impact")
@export var hit_force := 6.0
@export var hit_torque := 2.0
@export_group("Return")
@export var auto_return := true           # come back after first hit
@export var return_speed := 9.0
@export var return_accel := 30.0
@export var return_curve := 4.0

enum {IDLE, HELD, FLYING, RETURNING}
var state = IDLE
var spin_charge := 0.0
var spin_axis := Vector3.UP
var target: Node3D
var palm: Node3D
var prev_velocity := Vector3.ZERO
var timer := 0.0
var buzz := 0.0
var holstered := false
var idle_time := 0.0
var spinner: Node3D
@export var visual_spin_speed := 30.0     # turns the model at full charge

func _ready():
	contact_monitor = true
	max_contacts_reported = 4
	continuous_cd = true
	body_entered.connect(_on_hit)

func _process(delta):
	if spinner and spin_charge > 0.0:
		var axis = (global_basis.inverse() * spin_axis).normalized()
		spinner.rotate(axis, visual_spin_speed * spin_charge / max_spin * delta)

func holster():
	state = IDLE
	holstered = true
	idle_time = 0.0
	spin_charge = 0.0
	gravity_scale = 1.0
	collision_mask = 1 | 4
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	freeze = true

func grabbed(new_palm):
	holstered = false
	idle_time = 0.0
	palm = new_palm
	state = HELD
	spin_charge = 0.0
	spin_axis = Vector3.UP
	target = null
	gravity_scale = 1.0
	collision_mask = 1 | 4
	freeze = true

func charge(controller: XRController3D, origin_basis: Basis, delta):
	var wrist := Vector3.ZERO
	var pose = controller.get_pose()
	if pose:
		wrist = origin_basis * pose.angular_velocity
	var rate := 0.0
	if controller.get_float("trigger") > 0.5:
		rate += trigger_charge_rate
	if wrist.length() > twist_threshold:
		rate += twist_charge_rate
		var roll = wrist.dot(-controller.global_basis.z.normalized())
		# A roll twist curves left or right; other twists use the real wrist axis
		if abs(roll) > wrist.length() * 0.6:
			spin_axis = Vector3.UP * -sign(roll)
		else:
			spin_axis = wrist.normalized()
	if rate <= 0.0:
		return
	spin_charge = min(spin_charge + rate * delta, max_spin)
	buzz -= delta
	if buzz <= 0.0:
		var t = spin_charge / max_spin
		controller.trigger_haptic_pulse("haptic", 0, lerp(0.15, 1.0, t), 0.04, 0)
		buzz = lerp(0.25, 0.06, t)

func released(velocity: Vector3):
	freeze = false
	linear_velocity = velocity * throw_boost
	angular_velocity = spin_axis * (spin_charge / max_spin) * 30.0
	prev_velocity = linear_velocity
	state = FLYING
	timer = 0.0
	if spin_charge >= max_spin * aim_charge_needed / 100.0:
		target = _find_target(linear_velocity)

func _find_target(velocity: Vector3):
	var best = null
	var best_angle = deg_to_rad(aim_cone_degrees)
	for t in get_tree().get_nodes_in_group("targets"):
		var to = t.global_position - global_position
		if to.length() < aim_range and velocity.angle_to(to) < best_angle:
			best_angle = velocity.angle_to(to)
			best = t
	return best

func start_return(to_palm):
	if state == HELD:
		return
	palm = to_palm
	state = RETURNING
	timer = 0.0
	target = null
	sleeping = false
	gravity_scale = 0.0
	collision_mask = 0   # fly through things on the way back

func _stop(new_velocity):
	state = IDLE
	gravity_scale = 1.0
	collision_mask = 1 | 4
	linear_velocity = new_velocity

func _physics_process(delta):
	timer += delta
	var spin = spin_charge / max_spin
	if state == FLYING:
		apply_central_force(spin_axis.cross(linear_velocity) * curve_strength * spin * mass)
		if target:
			var want = (target.global_position - global_position).normalized() * linear_velocity.length()
			linear_velocity = linear_velocity.move_toward(want, aim_turn_speed * linear_velocity.length() * delta)
		prev_velocity = linear_velocity
	elif state == RETURNING:
		var to = palm.global_position - global_position
		if to.length() < 0.2 or timer > 5.0:
			_stop(Vector3.ZERO)
			return
		var dir = to.normalized()
		var side = spin_axis.cross(dir) * return_curve * spin * clamp(to.length() / 6.0, 0.0, 1.0)
		linear_velocity = linear_velocity.move_toward(dir * return_speed + side, return_accel * delta)

func _on_hit(body):
	if state != FLYING or timer < 0.1:
		return
	var power = 0.5 + spin_charge / max_spin
	if body is RigidBody3D and not body.freeze:
		body.apply_central_impulse(prev_velocity.normalized() * hit_force * power)
		body.apply_torque_impulse(spin_axis * hit_torque * power)
	target = null
	state = IDLE
	if auto_return and palm:
		start_return.call_deferred(palm)
