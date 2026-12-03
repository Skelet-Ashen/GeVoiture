extends CharacterBody3D

@export_group("Vitesse & Inertie")
@export var max_speed := 18.0
@export var reverse_max_speed := 8.0
@export var accel := 26.0
@export var coast_drag := 4.5        # Inertie quand on lâche l'accélérateur
@export var brake_force := 38.0

@export_group("Direction & Glisse")
@export var turn_speed := 2.4
@export var turn_smooth := 14.0
@export var lateral_grip := 10      # Plus bas = plus de glisse / drift
@export var drift_grip := 1.6        # Grip réduit avec le frein à main (ui_accept / Espace)
@export var pivot_offset_z := 4.5   # Distance en arrière du nez (0,0,0) vers le centre de la voiture

@export_group("Boost")
@export var boost_multiplier := 1.45 # Touche Shift (ui_focus_next ou action custom "boost")
@export var boost_accel := 42.0

var _current_turn_rate := 0.0
var _forward_speed := 0.0
var _lateral_speed := 0.0

func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity += get_gravity() * delta

	var steer := Input.get_axis("ui_left", "ui_right")
	var throttle := Input.get_axis("ui_up", "ui_down") # -1 = avancer, +1 = reculer
	var is_drifting := Input.is_action_pressed("ui_accept") # Espace par défaut
	var is_boosting := Input.is_action_pressed("ui_focus_next") and throttle < 0.0

	var forward_dir := -transform.basis.z
	var right_dir := transform.basis.x

	# 1. Vitesse avant / arrière avec inertie
	var active_max_speed := max_speed * (boost_multiplier if is_boosting else 1.0)
	if throttle < 0.0:
		var rate := boost_accel if is_boosting else accel
		_forward_speed = move_toward(_forward_speed, active_max_speed, rate * delta)
	elif throttle > 0.0:
		# Si on avance vite, appuyer sur arrière freine d'abord
		if _forward_speed > 0.5:
			_forward_speed = move_toward(_forward_speed, 0.0, brake_force * delta)
		else:
			_forward_speed = move_toward(_forward_speed, -reverse_max_speed, accel * delta)
	else:
		# Inertie en roue libre
		_forward_speed = move_toward(_forward_speed, 0.0, coast_drag * delta)

	# 2. Rotation uniquement quand la voiture bouge (et inversée en marche arrière)
	var speed_ratio := clampf(abs(_forward_speed) / 4.0, 0.0, 1.0)
	var target_turn := 0.0
	if abs(throttle) > 0.0 or abs(_forward_speed) > 0.3:
		var reverse_sign := -1.0 if _forward_speed < -0.1 else 1.0
		var drift_turn_bonus := 1.25 if is_drifting else 1.0
		target_turn = -steer * turn_speed * drift_turn_bonus * reverse_sign * speed_ratio

	_current_turn_rate = move_toward(_current_turn_rate, target_turn, turn_smooth * delta)
	var angle_step := _current_turn_rate * delta

	# 3. Rotation autour du centre de la voiture (décalé de +Z depuis le nez en 0,0,0)
	if abs(angle_step) > 0.0:
		var pivot_world := to_global(Vector3(0.0, 0.0, pivot_offset_z))
		var offset_from_pivot := global_position - pivot_world
		offset_from_pivot = offset_from_pivot.rotated(Vector3.UP, angle_step)
		rotate_y(angle_step)
		global_position = pivot_world + offset_from_pivot

	# 4. Glisse latérale : amortissement plus net pour éviter de "patiner" indéfiniment sur le côté
	var current_horiz_vel: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
	var grip: float = drift_grip if is_drifting else lateral_grip

	# On part de la vitesse latérale actuelle et on la réduit fortement vers 0
	var lat_now: float = float(current_horiz_vel.dot(right_dir))
	var lat_damping: float = grip * 4.5 if not is_drifting else grip * 2.0
	_lateral_speed = move_toward(lat_now, 0.0, lat_damping * delta)

	# Recompose la vélocité finale
	var final_horiz: Vector3 = (forward_dir * _forward_speed) + (right_dir * _lateral_speed)
	velocity.x = final_horiz.x
	velocity.z = final_horiz.z

	move_and_slide()

	# Resynchronise uniquement la vitesse avant après collision (évite de réinjecter de la glisse latérale)
	var post_horiz: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
	_forward_speed = float(post_horiz.dot(forward_dir))
