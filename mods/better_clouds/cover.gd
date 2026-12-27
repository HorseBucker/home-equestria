extends Node
## Rain, hail and snow stay off whatever is overhead, wherever the camera is.
##
## The game's drops stop on a top-down height map of the world around the camera (weather.gd
## "PrecipitationRoofs"). The map follows the camera sideways only: it stays at 30 m either side of
## sea level, so in Canterlot (800 m up), on the mountain line and in its tunnels, drops fell through
## every roof, the carriages and the rock. Here the map's box goes with the camera's height too: from
## BELOW under the eye to ABOVE over it, and further up to over the ground's surface when that is
## higher (a tunnel: the mountain is the roof), in STEP steps so it is redrawn rarely.
##
## The game's snow is a field of flakes drawn round the eye (snow_field.gd); nothing stopped them on
## roofs, so the game hid them all indoors. Here the flakes inside the rooms of the homes nearby
## (their floor plans, from the floor to the top of the roof) and inside the train's carriages are
## not drawn, so snow can fall outside the windows like the rain; in a tunnel (the ground's surface
## well above the eye) the flakes are hidden.

const BELOW := 26.0
const ABOVE := 50.0
const STEP := 4.0
const BOXES := 16
const BOX_REACH := 45.0            # homes and carriages looked at round the eye
const BOX_EVERY := 0.25            # seconds between looks (carriages move)
const TUNNEL_DEPTH := 3.0          # ground's surface this far over the eye: in a tunnel

var span := Vector2(-30.0, 30.0)   # the drops' map: bottom and top, world metres
var _span_eye := Vector3.INF
var _roofs_home: Array = []        # [heightfield, y, size.y]

var _box_left := 0.0
var _boxes_inv: Array[Projection] = []
var _boxes_half := PackedVector3Array()
var _box_count := 0
var _tunnel := false
var _hid_layers: Array = []        # layers this hid in a tunnel
var _flakes: Array = []            # [ShaderMaterial, its own shader]
var _flake_shader: Shader = null
var _flake_failed := false

const FLAKE_HEAD_CODE := """
uniform mat4 bc_box_inv[%d];
uniform vec3 bc_box_half[%d];
uniform int bc_boxes = 0;
"""
const FLAKE_TEST := """	// Better Clouds: none inside a home's rooms or a carriage.
	float bc_hidden = 0.0;
	for (int bc_i = 0; bc_i < bc_boxes; bc_i++) {
		vec3 bc_l = (bc_box_inv[bc_i] * vec4(centre, 1.0)).xyz;
		if (all(lessThan(abs(bc_l), bc_box_half[bc_i]))) { bc_hidden = 1.0; break; }
	}
"""


## Each frame while rain, hail or snow falls. snow_inside: the player is indoors with the setting on
## (the game hides the flakes there; they are shown, and those inside the rooms are left out).
func tick(weather: Object, roofs: Object, snow_inside: bool) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null or not cam.is_inside_tree(): return
	var eye := cam.global_position
	if eye.distance_squared_to(_span_eye) > 1.0:
		_span_eye = eye
		span = _span_at(eye)
	if roofs is GPUParticlesCollisionHeightField3D and is_instance_valid(roofs) and (roofs as Node).is_inside_tree(): _roofs_follow(roofs as GPUParticlesCollisionHeightField3D)
	var field: Variant = weather.get("_snow_field")
	if not (field is Node3D) or not is_instance_valid(field): return
	var layers: Array = (field as Node).find_children("*", "MultiMeshInstance3D", false, false)
	var snowing := false
	for m: MultiMeshInstance3D in layers:
		if m.multimesh != null and m.multimesh.visible_instance_count > 0: snowing = true
	if not snowing: return
	if snow_inside:
		for m: MultiMeshInstance3D in layers: m.visible = m.multimesh.visible_instance_count > 0
	_snow_boxes(eye, layers, get_process_delta_time())
	# Under a mountain: no flakes at all (the game's own state comes back on leaving).
	var tunnel := _ground_over(eye) > eye.y + TUNNEL_DEPTH
	if tunnel:
		for m: MultiMeshInstance3D in layers:
			if m.visible:
				m.visible = false
				if not _hid_layers.has(m): _hid_layers.append(m)
	elif not _hid_layers.is_empty():
		for m: Variant in _hid_layers:
			if is_instance_valid(m): (m as MultiMeshInstance3D).visible = (m as MultiMeshInstance3D).multimesh.visible_instance_count > 0
		_hid_layers.clear()


func _ground_over(eye: Vector3) -> float:
	var terrain: Object = WorldTerrain.instance
	if terrain == null or not terrain.has_method("height_at"): return -INF
	var h := float(terrain.call("height_at", eye))
	return h if is_finite(h) else -INF


## Bottom and top of what the drops' map must hold round eye: over the ground's surface nearby too.
func _span_at(eye: Vector3) -> Vector2:
	var top := eye.y + ABOVE
	var terrain: Object = WorldTerrain.instance
	if terrain != null and terrain.has_method("height_at"):
		for o: Vector2 in [Vector2.ZERO, Vector2(20, 0), Vector2(-20, 0), Vector2(0, 20), Vector2(0, -20)]:
			var h := float(terrain.call("height_at", eye + Vector3(o.x, 0.0, o.y)))
			if is_finite(h) and h > eye.y + 1.0: top = maxf(top, h + 8.0)
	return Vector2(floorf((eye.y - BELOW) / STEP) * STEP, ceilf(top / STEP) * STEP)


func _roofs_follow(roofs: GPUParticlesCollisionHeightField3D) -> void:
	if _roofs_home.is_empty() or _roofs_home[0] != roofs:
		_roofs_home = [roofs, roofs.global_position.y, roofs.size.y]
	var height := span.y - span.x
	var y := (span.x + span.y) * 0.5
	var changed := false
	if not is_equal_approx(roofs.size.y, height):
		roofs.size = Vector3(roofs.size.x, height, roofs.size.z); changed = true
	if absf(roofs.global_position.y - y) > 0.01:
		var p := roofs.global_position; p.y = y; roofs.global_position = p; changed = true
	if changed: RenderingServer.particles_collision_height_field_update(roofs.get_base())


func _snow_boxes(eye: Vector3, layers: Array, delta: float) -> void:
	if _flake_failed: return
	_box_left -= delta
	if _box_left <= 0.0:
		_box_left = BOX_EVERY
		_gather(eye)
	for m: MultiMeshInstance3D in layers:
		var mat := (m.multimesh.mesh as QuadMesh).material as ShaderMaterial if m.multimesh.mesh is QuadMesh else null
		if mat == null: continue
		if mat.shader != _flake_shader:
			if not _patch_flakes(mat): return
		mat.set_shader_parameter("bc_box_inv", _boxes_inv)
		mat.set_shader_parameter("bc_box_half", _boxes_half)
		mat.set_shader_parameter("bc_boxes", _box_count)


## The rooms of the homes round the eye and the carriages near it, nearest first.
func _gather(eye: Vector3) -> void:
	var found: Array = []   # [distance, world transform of the box's centre, half size]
	for home: Node in get_tree().get_nodes_in_group("house_interiors"):
		var h := home as Node3D
		if h == null or not h.is_inside_tree() or h.global_position.distance_to(eye) > BOX_REACH: continue
		var floors: Variant = h.get("floors")
		if not (floors is Array): continue
		var y0 := float(h.get("floor_y")) if h.get("floor_y") != null else 0.0
		var y1 := float(h.get("_ceiling_y")) if h.get("_ceiling_y") != null else y0 + 3.0
		y1 = maxf(y1, y0 + 2.5)
		for r: Variant in floors:
			if not (r is Rect2): continue
			var rect := r as Rect2
			var c := Vector3(rect.get_center().x, (y0 + y1) * 0.5, rect.get_center().y)
			var half := Vector3(rect.size.x * 0.5 + 0.25, (y1 - y0) * 0.5 + 0.3, rect.size.y * 0.5 + 0.25)
			var xf := h.global_transform * Transform3D(Basis.IDENTITY, c)
			found.append([xf.origin.distance_to(eye), xf, half])
	var express := get_node_or_null(^"/root/Main/FriendshipExpress")
	if express != null:
		for mesh: Node in express.find_children("Passing", "MeshInstance3D", true, false):
			var m := mesh as MeshInstance3D
			if not m.is_visible_in_tree() or m.global_position.distance_to(eye) > BOX_REACH: continue
			var box := m.get_aabb()
			var xf := m.global_transform * Transform3D(Basis.IDENTITY, box.get_center())
			found.append([xf.origin.distance_to(eye), xf, box.size * 0.5 + Vector3(0.1, 0.1, 0.1)])
	found.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	_boxes_inv.clear()
	_boxes_half.clear()
	_box_count = mini(found.size(), BOXES)
	for i in BOXES:
		if i < _box_count:
			var xf := found[i][1] as Transform3D
			# (Scaled homes: the half size is in the box's own units, as the inverse gives.)
			_boxes_inv.append(Projection(xf.affine_inverse()))
			_boxes_half.append((found[i][2] as Vector3))
		else:
			_boxes_inv.append(Projection(Transform3D.IDENTITY))
			_boxes_half.append(Vector3.ZERO)


func _patch_flakes(mat: ShaderMaterial) -> bool:
	if _flake_shader == null:
		var code := mat.shader.code if mat.shader != null else ""
		var a := "\t// Many small, few large."
		var b := "v_alpha = (0.6 + 0.4 * unit(i)) * inside"
		var c := "VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;"
		var d := "varying float v_alpha;"
		if code.count(a) != 1 or code.count(b) != 1 or code.count(c) != 1 or code.count(d) != 1:
			print("[better_clouds] the game's snow has changed: its flakes fall under roofs again (hidden indoors)")
			_flake_failed = true
			return false
		code = code.replace(d, d + "\n" + FLAKE_HEAD_CODE % [BOXES, BOXES])
		code = code.replace(a, FLAKE_TEST + a)
		code = code.replace(b, "v_alpha = (1.0 - bc_hidden) * (0.6 + 0.4 * unit(i)) * inside")
		code = code.replace(c, c + "\n\tif (bc_hidden > 0.5) VERTEX = vec3(0.0, 0.0, 10.0);")
		_flake_shader = Shader.new()
		_flake_shader.code = code
	_flakes.append([mat, mat.shader])
	mat.shader = _flake_shader
	return true


## The game's own again (leaving, or the mod switched off).
func release() -> void:
	for f: Array in _flakes:
		var mat := f[0] as ShaderMaterial
		if is_instance_valid(mat) and mat.shader == _flake_shader: mat.shader = f[1]
	_flakes.clear()
	if not _roofs_home.is_empty() and is_instance_valid(_roofs_home[0]) and (_roofs_home[0] as Node).is_inside_tree():
		var roofs := _roofs_home[0] as GPUParticlesCollisionHeightField3D
		roofs.size = Vector3(roofs.size.x, float(_roofs_home[2]), roofs.size.z)
		var p := roofs.global_position; p.y = float(_roofs_home[1]); roofs.global_position = p
	_roofs_home.clear()
	_span_eye = Vector3.INF
