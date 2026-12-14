extends Node3D
class_name Arena3D

const STORM_SHADER_CODE: String = """
shader_type spatial;
render_mode blend_mix, cull_disabled, unshaded, depth_draw_never;

uniform vec4 barrier_color : source_color = vec4(0.94, 0.25, 0.22, 0.36);

void fragment() {
	float scan = sin(UV.y * 42.0 - TIME * 4.5) * 0.5 + 0.5;
	float edge = smoothstep(0.0, 0.25, UV.y) * smoothstep(1.0, 0.7, UV.y);
	ALBEDO = barrier_color.rgb * (0.85 + 0.35 * scan);
	ALPHA = barrier_color.a * (0.45 + 0.55 * scan) * (0.5 + 0.5 * edge);
}
"""

var camera_pivot: Node3D
var camera: Camera3D
var env_node: WorldEnvironment
var key_light: DirectionalLight3D
var fill_light: OmniLight3D
var arena_root: Node3D
var fx_root: Node3D

var cam_yaw: float = 0.0
var cam_pitch: float = -0.45
var cam_dist: float = 10.5
var cam_target: Vector3 = Vector3(0.0, 1.3, 0.0)
var trauma: float = 0.0
var reduced_shake: bool = false
var show_thoughts: bool = true
var _time: float = 0.0

var current_game: String = "boxing"
var rigs: Dictionary = {} # fighter_id -> Dictionary
var war_tiles: Dictionary = {} # "x,y" -> Dictionary
var war_anchors: Dictionary = {}
var buckshot_gun: Node3D = null
var buckshot_target_yaw: float = 0.0
var buckshot_recoil: float = 0.0
var buckshot_rack: Node3D = null
var mafia_beacon: MeshInstance3D = null
var royale_storm: MeshInstance3D = null
var royale_target_zone: float = 8.5
var _beams: Array = []


func _ready() -> void:
	_setup_lighting_and_camera()
	arena_root = Node3D.new()
	arena_root.name = "ArenaRoot"
	add_child(arena_root)
	fx_root = Node3D.new()
	fx_root.name = "FxRoot"
	add_child(fx_root)


func _setup_lighting_and_camera() -> void:
	env_node = WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.065, 0.075, 0.10)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.62, 0.74)
	env.ambient_light_energy = 0.72
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.1
	env.glow_enabled = true
	env.glow_intensity = 0.45
	env.glow_bloom = 0.15
	env.fog_enabled = true
	env.fog_light_color = Color(0.07, 0.08, 0.11)
	env.fog_density = 0.015
	env_node.environment = env
	add_child(env_node)

	key_light = DirectionalLight3D.new()
	key_light.light_color = Color(1.0, 0.96, 0.88)
	key_light.light_energy = 1.85
	key_light.shadow_enabled = true
	key_light.rotation_degrees = Vector3(-48.0, 32.0, 0.0)
	add_child(key_light)

	fill_light = OmniLight3D.new()
	fill_light.light_color = Color(0.28, 0.72, 1.0)
	fill_light.light_energy = 1.2
	fill_light.omni_range = 24.0
	fill_light.position = Vector3(-6.0, 6.0, -6.0)
	add_child(fill_light)

	camera_pivot = Node3D.new()
	add_child(camera_pivot)
	camera = Camera3D.new()
	camera.fov = 48.0
	camera.near = 0.2
	camera.far = 140.0
	camera.current = true
	camera_pivot.add_child(camera)
	_update_camera_transform()


func orbit_drag(rel: Vector2) -> void:
	cam_yaw -= rel.x * 0.0075
	cam_pitch = clampf(cam_pitch - rel.y * 0.006, -1.25, -0.15)


func zoom_delta(delta: float) -> void:
	cam_dist = clampf(cam_dist + delta, 5.0, 22.0)


func add_trauma(amount: float) -> void:
	if not reduced_shake:
		trauma = minf(1.0, trauma + amount)


func _update_camera_transform() -> void:
	var shake_v := Vector3.ZERO
	if trauma > 0.001:
		var s: float = trauma * trauma * 0.35
		shake_v = Vector3(sin(_time * 41.0) * s, cos(_time * 35.0) * s, 0.0)
	camera_pivot.position = cam_target + shake_v
	camera_pivot.rotation = Vector3(cam_pitch, cam_yaw, 0.0)
	camera.position = Vector3(0.0, 0.0, cam_dist)


func _process(delta: float) -> void:
	var dt: float = minf(delta, 0.05)
	_time += dt
	if trauma > 0.0:
		trauma = maxf(0.0, trauma - dt * 1.8)
	_update_camera_transform()
	_animate_arena(dt)
	_update_beams(dt)


func _clear_arena() -> void:
	rigs.clear()
	war_tiles.clear()
	war_anchors.clear()
	buckshot_gun = null
	buckshot_rack = null
	mafia_beacon = null
	royale_storm = null
	for c in arena_root.get_children():
		c.queue_free()


func _make_mat(col: Color, rough: float = 0.65, metal: float = 0.12, emit_col: Color = Color.BLACK, emit_e: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	if emit_e > 0.0:
		m.emission_enabled = true
		m.emission = emit_col
		m.emission_energy_multiplier = emit_e
	return m


func _add_mesh(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(mi)
	return mi


func _set_mood(mode: String) -> void:
	var env: Environment = env_node.environment
	if mode == "night":
		env.background_color = Color(0.03, 0.04, 0.08)
		env.fog_light_color = Color(0.03, 0.04, 0.08)
		key_light.light_energy = 0.65
		key_light.light_color = Color(0.45, 0.68, 1.0)
	elif mode == "bunker":
		env.background_color = Color(0.05, 0.055, 0.07)
		env.fog_light_color = Color(0.05, 0.055, 0.07)
		key_light.light_energy = 1.45
		key_light.light_color = Color(1.0, 0.89, 0.65)
	else:
		env.background_color = Color(0.065, 0.075, 0.10)
		env.fog_light_color = Color(0.065, 0.075, 0.10)
		key_light.light_energy = 1.85
		key_light.light_color = Color(1.0, 0.96, 0.88)


# ============================================================
# SCULPTED ARTICULATED 3D CHARACTER RIG (Anatomical Proportions)
# ============================================================
func _build_fighter_rig(fighter: Dictionary, style: String) -> Dictionary:
	var root := Node3D.new()
	var col := Color.from_string(str(fighter.get("color", "#f59e0b")), Color.ORANGE)
	var accent_mat := _make_mat(col, 0.45, 0.25)
	var armor_dark := _make_mat(Color(0.14, 0.16, 0.20), 0.72, 0.28)
	var skin_mat := _make_mat(Color(0.87, 0.72, 0.60), 0.78, 0.02)
	var glow_mat := _make_mat(col, 0.2, 0.5, col, 1.4)

	# Glowing base ring under feet
	var ring_m := TorusMesh.new()
	ring_m.inner_radius = 0.44
	ring_m.outer_radius = 0.54
	_add_mesh(root, ring_m, glow_mat, Vector3(0.0, 0.04, 0.0))

	# Boots + Legs (Thigh + Shin capsules)
	var boot_m := BoxMesh.new()
	boot_m.size = Vector3(0.22, 0.14, 0.34)
	_add_mesh(root, boot_m, armor_dark, Vector3(-0.18, 0.07, 0.04))
	_add_mesh(root, boot_m, armor_dark, Vector3(0.18, 0.07, 0.04))

	var leg_m := CapsuleMesh.new()
	leg_m.radius = 0.11
	leg_m.height = 0.76
	_add_mesh(root, leg_m, armor_dark if style != "boxing" else skin_mat, Vector3(-0.18, 0.46, 0.0))
	_add_mesh(root, leg_m, armor_dark if style != "boxing" else skin_mat, Vector3(0.18, 0.46, 0.0))

	# Shorts / Pelvis
	var pelvis_m := CylinderMesh.new()
	pelvis_m.top_radius = 0.26
	pelvis_m.bottom_radius = 0.29
	pelvis_m.height = 0.32
	_add_mesh(root, pelvis_m, accent_mat, Vector3(0.0, 0.86, 0.0))

	# Upper body pivot (for lean / recoil)
	var body_pivot := Node3D.new()
	body_pivot.position = Vector3(0.0, 1.0, 0.0)
	root.add_child(body_pivot)

	# Muscular Torso / Chestplate
	var torso_m := CylinderMesh.new()
	torso_m.top_radius = 0.34
	torso_m.bottom_radius = 0.24
	torso_m.height = 0.66
	_add_mesh(body_pivot, torso_m, skin_mat if style == "boxing" else accent_mat, Vector3(0.0, 0.33, 0.0))

	# Chest stripe / tactical vest
	if style != "boxing":
		var vest_m := BoxMesh.new()
		vest_m.size = Vector3(0.56, 0.44, 0.42)
		_add_mesh(body_pivot, vest_m, armor_dark, Vector3(0.0, 0.36, 0.0))

	# Shoulder Pauldrons
	var sh_m := SphereMesh.new()
	sh_m.radius = 0.15
	_add_mesh(body_pivot, sh_m, accent_mat if style != "boxing" else skin_mat, Vector3(-0.40, 0.58, 0.0))
	_add_mesh(body_pivot, sh_m, accent_mat if style != "boxing" else skin_mat, Vector3(0.40, 0.58, 0.0))

	# Neck + Sculpted Head
	var neck_m := CylinderMesh.new()
	neck_m.top_radius = 0.09
	neck_m.bottom_radius = 0.11
	neck_m.height = 0.16
	_add_mesh(body_pivot, neck_m, skin_mat, Vector3(0.0, 0.70, 0.0))

	var head_m := SphereMesh.new()
	head_m.radius = 0.22
	head_m.height = 0.48
	_add_mesh(body_pivot, head_m, skin_mat, Vector3(0.0, 0.94, 0.0))

	# Visor / Helmet / Boxing Headgear
	var visor_m := BoxMesh.new()
	visor_m.size = Vector3(0.36, 0.10, 0.14)
	_add_mesh(body_pivot, visor_m, glow_mat, Vector3(0.0, 0.96, -0.18))

	if style == "royale" or style == "mafia":
		var helm_m := SphereMesh.new()
		helm_m.radius = 0.25
		helm_m.height = 0.28
		helm_m.is_hemisphere = true
		_add_mesh(body_pivot, helm_m, accent_mat, Vector3(0.0, 0.97, 0.0))

	# Articulated Left & Right Arms
	var arm_l := Node3D.new()
	arm_l.position = Vector3(-0.42, 0.56, 0.0)
	body_pivot.add_child(arm_l)
	var arm_r := Node3D.new()
	arm_r.position = Vector3(0.42, 0.56, 0.0)
	body_pivot.add_child(arm_r)

	var limb_m := CapsuleMesh.new()
	limb_m.radius = 0.085
	limb_m.height = 0.56
	_add_mesh(arm_l, limb_m, skin_mat if style == "boxing" else armor_dark, Vector3(0.0, -0.22, -0.12), Vector3(28.0, 0.0, 0.0))
	_add_mesh(arm_r, limb_m, skin_mat if style == "boxing" else armor_dark, Vector3(0.0, -0.22, -0.12), Vector3(28.0, 0.0, 0.0))

	if style == "boxing":
		var glove_m := SphereMesh.new()
		glove_m.radius = 0.17
		glove_m.height = 0.36
		_add_mesh(arm_l, glove_m, accent_mat, Vector3(0.0, -0.44, -0.32))
		_add_mesh(arm_r, glove_m, accent_mat, Vector3(0.0, -0.44, -0.32))
		arm_l.rotation_degrees.x = 52.0
		arm_r.rotation_degrees.x = 52.0
	elif style == "royale":
		var rifle_m := BoxMesh.new()
		rifle_m.size = Vector3(0.09, 0.12, 0.85)
		_add_mesh(arm_r, rifle_m, armor_dark, Vector3(0.0, -0.35, -0.45))
		arm_r.rotation_degrees.x = 68.0

	# Crisp 3D Floating Nameplate & Speech/Thought Bubble
	var name_lbl := Label3D.new()
	name_lbl.text = str(fighter.get("name", "AI"))
	name_lbl.font_size = 38
	name_lbl.outline_size = 10
	name_lbl.modulate = col.lightened(0.25)
	name_lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	name_lbl.position = Vector3(0.0, 2.48, 0.0)
	root.add_child(name_lbl)

	var talk_lbl := Label3D.new()
	talk_lbl.text = ""
	talk_lbl.font_size = 28
	talk_lbl.outline_size = 8
	talk_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	talk_lbl.width = 520.0
	talk_lbl.modulate = Color(0.98, 0.98, 1.0)
	talk_lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	talk_lbl.position = Vector3(0.0, 2.98, 0.0)
	root.add_child(talk_lbl)

	return {
		"root": root,
		"body": body_pivot,
		"arm_l": arm_l,
		"arm_r": arm_r,
		"name_lbl": name_lbl,
		"talk_lbl": talk_lbl,
		"talk_ttl": 0.0,
		"home": Vector3.ZERO,
		"target_pos": Vector3.ZERO,
		"dir": 1.0,
		"anim": "idle",
		"anim_t": 0.0,
		"dead": false,
	}


func set_fighter_bubble(fid: String, talk: String, thought: String, badge: String = "") -> void:
	if not rigs.has(fid):
		return
	var r: Dictionary = rigs[fid]
	var lbl: Label3D = r["talk_lbl"]
	var lines: Array = []
	if not badge.is_empty():
		lines.append("[%s]" % badge)
	if not talk.is_empty():
		lines.append("«%s»" % talk)
	if show_thoughts and not thought.is_empty():
		lines.append("(%s)" % thought)
	lbl.text = "\n".join(lines)
	r["talk_ttl"] = 5.5


# ============================================================
# BUILD 5 ARENAS
# ============================================================
func build_arena(match_state: Dictionary) -> void:
	_clear_arena()
	current_game = str(match_state["game_id"])
	match current_game:
		"boxing":
			_build_boxing(match_state)
		"war":
			_build_war(match_state)
		"buckshot":
			_build_buckshot(match_state)
		"mafia":
			_build_mafia(match_state)
		"royale":
			_build_royale(match_state)


func _add_floor(size: float, col: Color) -> void:
	var pm := PlaneMesh.new()
	pm.size = Vector2(size, size)
	var mi := MeshInstance3D.new()
	mi.mesh = pm
	mi.material_override = _make_mat(col, 0.92, 0.04)
	arena_root.add_child(mi)


func _build_boxing(state: Dictionary) -> void:
	_set_mood("default")
	cam_yaw = 0.0
	cam_pitch = -0.38
	cam_dist = 9.2
	cam_target = Vector3(0.0, 1.85, 0.0)
	_add_floor(32.0, Color(0.07, 0.08, 0.11))

	# Elevated Ring
	var base_m := BoxMesh.new()
	base_m.size = Vector3(7.4, 0.72, 7.4)
	_add_mesh(arena_root, base_m, _make_mat(Color(0.14, 0.16, 0.21), 0.82, 0.18), Vector3(0.0, 0.36, 0.0))

	var mat_m := BoxMesh.new()
	mat_m.size = Vector3(6.8, 0.08, 6.8)
	_add_mesh(arena_root, mat_m, _make_mat(Color(0.84, 0.81, 0.75), 0.9, 0.02), Vector3(0.0, 0.76, 0.0))

	# Corner posts + 3 rope tiers
	var pcols: Array = [Color(0.92, 0.22, 0.22), Color(0.22, 0.68, 0.96), Color(0.9, 0.9, 0.92), Color(0.9, 0.9, 0.92)]
	var coords: Array = [Vector2(-3.2, -3.2), Vector2(3.2, 3.2), Vector2(-3.2, 3.2), Vector2(3.2, -3.2)]
	var post_m := CylinderMesh.new()
	post_m.top_radius = 0.12
	post_m.bottom_radius = 0.14
	post_m.height = 2.2
	for i in range(4):
		var c: Vector2 = coords[i]
		_add_mesh(arena_root, post_m, _make_mat(pcols[i], 0.45, 0.35), Vector3(c.x, 1.8, c.y))

	var rope_mat := _make_mat(Color(0.85, 0.15, 0.18), 0.6, 0.1)
	var r_x := BoxMesh.new()
	r_x.size = Vector3(6.4, 0.05, 0.05)
	var r_z := BoxMesh.new()
	r_z.size = Vector3(0.05, 0.05, 6.4)
	for ry in [1.35, 1.85, 2.35]:
		_add_mesh(arena_root, r_x, rope_mat, Vector3(0.0, ry, -3.2))
		_add_mesh(arena_root, r_x, rope_mat, Vector3(0.0, ry, 3.2))
		_add_mesh(arena_root, r_z, rope_mat, Vector3(-3.2, ry, 0.0))
		_add_mesh(arena_root, r_z, rope_mat, Vector3(3.2, ry, 0.0))

	# Overhead stadium spotlight rig
	var spot := SpotLight3D.new()
	spot.position = Vector3(0.0, 7.5, 0.0)
	spot.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	spot.light_energy = 5.5
	spot.spot_range = 14.0
	spot.spot_angle = 44.0
	arena_root.add_child(spot)

	var fighters: Array = state["fighters"]
	var xs: Array = [-1.45, 1.45]
	for i in range(mini(2, fighters.size())):
		var f: Dictionary = fighters[i]
		var rig: Dictionary = _build_fighter_rig(f, "boxing")
		var rnode: Node3D = rig["root"]
		rnode.position = Vector3(float(xs[i]), 0.80, 0.0)
		rnode.rotation_degrees.y = -90.0 if i == 0 else 90.0
		arena_root.add_child(rnode)
		rig["home"] = rnode.position
		rig["dir"] = 1.0 if i == 0 else -1.0
		rigs[str(f["id"])] = rig


func _build_war(state: Dictionary) -> void:
	_set_mood("default")
	cam_yaw = 0.35
	cam_pitch = -0.78
	cam_dist = 13.0
	cam_target = Vector3(0.0, 0.6, 0.0)
	_add_floor(36.0, Color(0.06, 0.075, 0.10))

	var sz: int = int(state["size"])
	var ts: float = 1.45
	var off: float = float(sz - 1) * ts * 0.5
	var tbl := BoxMesh.new()
	tbl.size = Vector3(float(sz) * ts + 0.8, 0.6, float(sz) * ts + 0.8)
	_add_mesh(arena_root, tbl, _make_mat(Color(0.14, 0.16, 0.20), 0.8, 0.25), Vector3(0.0, 0.3, 0.0))

	for tv in state["grid"]:
		var cell: Dictionary = tv as Dictionary
		var wx: float = float(cell["x"]) * ts - off
		var wz: float = float(cell["y"]) * ts - off
		var ttype: String = str(cell["type"])
		var h: float = 0.5 if ttype == "mountain" else 0.22
		var base_col: Color = Color(0.38, 0.29, 0.08) if ttype == "mine" else (Color(0.24, 0.27, 0.32) if ttype == "mountain" else Color(0.17, 0.20, 0.25))
		var tm := BoxMesh.new()
		tm.size = Vector3(ts - 0.1, h, ts - 0.1)
		var mesh_i := _add_mesh(arena_root, tm, _make_mat(base_col, 0.8, 0.1), Vector3(wx, 0.6 + h * 0.5, wz))

		if ttype == "mine":
			var cm := PrismMesh.new()
			cm.size = Vector3(0.45, 0.55, 0.45)
			_add_mesh(arena_root, cm, _make_mat(Color(0.96, 0.65, 0.1), 0.2, 0.6, Color(0.96, 0.65, 0.1), 0.7), Vector3(wx, 1.05, wz))
		elif ttype == "mountain":
			var pm := CylinderMesh.new()
			pm.top_radius = 0.05
			pm.bottom_radius = 0.48
			pm.height = 0.95
			_add_mesh(arena_root, pm, _make_mat(Color(0.32, 0.35, 0.40), 0.9, 0.05), Vector3(wx, 1.45, wz))

		var tower_m := CylinderMesh.new()
		tower_m.top_radius = 0.22
		tower_m.bottom_radius = 0.30
		tower_m.height = 0.65
		var tower := _add_mesh(arena_root, tower_m, _make_mat(Color.WHITE, 0.45, 0.25), Vector3(wx, 1.05, wz))
		tower.visible = false
		war_tiles["%d,%d" % [int(cell["x"]), int(cell["y"])]] = {"mesh": mesh_i, "tower": tower, "wx": wx, "wz": wz}

		if ttype == "base" and not str(cell["owner"]).is_empty():
			war_anchors[str(cell["owner"])] = Vector3(wx, 2.2, wz)
			for fv in state["fighters"]:
				var f: Dictionary = fv as Dictionary
				if str(f["id"]) == str(cell["owner"]):
					var anchor_node := Node3D.new()
					anchor_node.position = Vector3(wx, 0.9, wz)
					arena_root.add_child(anchor_node)
					var lbl := Label3D.new()
					lbl.text = str(f["name"])
					lbl.font_size = 38
					lbl.outline_size = 10
					lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
					lbl.position = Vector3(0.0, 1.6, 0.0)
					anchor_node.add_child(lbl)
					var tlbl := Label3D.new()
					tlbl.font_size = 28
					tlbl.outline_size = 8
					tlbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
					tlbl.width = 480.0
					tlbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
					tlbl.position = Vector3(0.0, 2.25, 0.0)
					anchor_node.add_child(tlbl)
					rigs[str(f["id"])] = {"root": anchor_node, "talk_lbl": tlbl, "talk_ttl": 0.0, "dead": false}
	_sync_war_visuals(state)


func _sync_war_visuals(state: Dictionary) -> void:
	var fcols: Dictionary = {}
	var ftroops: Dictionary = {}
	for fv in state["fighters"]:
		var f: Dictionary = fv as Dictionary
		fcols[str(f["id"])] = Color.from_string(str(f.get("color", "#f59e0b")), Color.ORANGE)
		ftroops[str(f["id"])] = int(f.get("troops", 5))
	for tv in state["grid"]:
		var cell: Dictionary = tv as Dictionary
		var key: String = "%d,%d" % [int(cell["x"]), int(cell["y"])]
		if not war_tiles.has(key):
			continue
		var td: Dictionary = war_tiles[key]
		var owner_id: String = str(cell["owner"])
		var m: MeshInstance3D = td["mesh"]
		var tw: MeshInstance3D = td["tower"]
		if not owner_id.is_empty() and fcols.has(owner_id):
			var c: Color = fcols[owner_id]
			(m.material_override as StandardMaterial3D).albedo_color = c.darkened(0.25)
			(tw.material_override as StandardMaterial3D).albedo_color = c
			tw.visible = true
			var is_base: bool = str(cell["type"]) == "base"
			var sy: float = clampf(0.8 + float(int(ftroops.get(owner_id, 4))) * 0.09, 0.8, 2.8) if is_base else 0.75
			tw.scale = Vector3(1.3 if is_base else 0.8, sy, 1.3 if is_base else 0.8)
			tw.position.y = 0.82 + 0.32 * sy
		else:
			tw.visible = false


func _build_buckshot(state: Dictionary) -> void:
	_set_mood("bunker")
	cam_yaw = 0.0
	cam_pitch = -0.62
	cam_dist = 9.4
	cam_target = Vector3(0.0, 1.3, 0.0)
	_add_floor(28.0, Color(0.055, 0.06, 0.08))

	var top_m := BoxMesh.new()
	top_m.size = Vector3(5.2, 0.28, 3.8)
	_add_mesh(arena_root, top_m, _make_mat(Color(0.26, 0.18, 0.12), 0.82, 0.08), Vector3(0.0, 1.05, 0.0))
	var ped_m := BoxMesh.new()
	ped_m.size = Vector3(4.2, 1.0, 2.8)
	_add_mesh(arena_root, ped_m, _make_mat(Color(0.12, 0.14, 0.18), 0.8, 0.25), Vector3(0.0, 0.5, 0.0))

	# 3D Pump-Action Shotgun on center swivel
	buckshot_gun = Node3D.new()
	buckshot_gun.position = Vector3(0.0, 1.34, 0.0)
	arena_root.add_child(buckshot_gun)
	var wood_m := _make_mat(Color(0.42, 0.26, 0.14), 0.72, 0.08)
	var steel_m := _make_mat(Color(0.22, 0.26, 0.32), 0.35, 0.82)
	var st_m := BoxMesh.new()
	st_m.size = Vector3(0.18, 0.18, 0.75)
	_add_mesh(buckshot_gun, st_m, wood_m, Vector3(0.0, 0.0, 0.52))
	var rec_m := BoxMesh.new()
	rec_m.size = Vector3(0.18, 0.20, 0.52)
	_add_mesh(buckshot_gun, rec_m, steel_m, Vector3.ZERO)
	var brl_m := CylinderMesh.new()
	brl_m.top_radius = 0.055
	brl_m.bottom_radius = 0.06
	brl_m.height = 1.35
	_add_mesh(buckshot_gun, brl_m, steel_m, Vector3(0.0, 0.04, -0.78), Vector3(90.0, 0.0, 0.0))
	var pmp_m := BoxMesh.new()
	pmp_m.size = Vector3(0.14, 0.14, 0.42)
	_add_mesh(buckshot_gun, pmp_m, wood_m, Vector3(0.0, -0.05, -0.65))

	buckshot_rack = Node3D.new()
	buckshot_rack.position = Vector3(-1.95, 1.28, 0.0)
	arena_root.add_child(buckshot_rack)
	_rebuild_shell_rack(state["magazine"])

	var seats: Array = [
		[Vector3(0.0, 0.25, 2.55), 0.0],
		[Vector3(0.0, 0.25, -2.55), 180.0],
		[Vector3(-3.3, 0.25, 0.0), -90.0],
		[Vector3(3.3, 0.25, 0.0), 90.0],
	]
	var fighters: Array = state["fighters"]
	for i in range(fighters.size()):
		var f: Dictionary = fighters[i]
		var rig: Dictionary = _build_fighter_rig(f, "buckshot")
		var rnode: Node3D = rig["root"]
		rnode.position = seats[i % seats.size()][0]
		rnode.rotation_degrees.y = float(seats[i % seats.size()][1])
		arena_root.add_child(rnode)
		rig["home"] = rnode.position
		rigs[str(f["id"])] = rig


func _rebuild_shell_rack(mag: Array) -> void:
	if not is_instance_valid(buckshot_rack):
		return
	for c in buckshot_rack.get_children():
		c.queue_free()
	var sh_m := CylinderMesh.new()
	sh_m.top_radius = 0.06
	sh_m.bottom_radius = 0.06
	sh_m.height = 0.24
	var brass := _make_mat(Color(0.86, 0.56, 0.14), 0.35, 0.72)
	for i in range(mag.size()):
		_add_mesh(buckshot_rack, sh_m, brass, Vector3(0.0, 0.12, (float(i) - float(mag.size()) * 0.5) * 0.24))


func _build_mafia(state: Dictionary) -> void:
	_set_mood("bunker")
	cam_yaw = 0.0
	cam_pitch = -0.62
	cam_dist = 10.6
	cam_target = Vector3(0.0, 1.3, 0.0)
	_add_floor(30.0, Color(0.06, 0.07, 0.09))

	var plat := CylinderMesh.new()
	plat.top_radius = 5.8
	plat.bottom_radius = 6.2
	plat.height = 0.26
	_add_mesh(arena_root, plat, _make_mat(Color(0.14, 0.16, 0.20), 0.9, 0.1), Vector3(0.0, 0.13, 0.0))

	var tbl := CylinderMesh.new()
	tbl.top_radius = 2.3
	tbl.bottom_radius = 2.0
	tbl.height = 0.96
	tbl.radial_segments = 6
	_add_mesh(arena_root, tbl, _make_mat(Color(0.18, 0.21, 0.26), 0.65, 0.35), Vector3(0.0, 0.68, 0.0))

	var bm := CylinderMesh.new()
	bm.top_radius = 0.45
	bm.bottom_radius = 0.55
	bm.height = 0.34
	mafia_beacon = _add_mesh(arena_root, bm, _make_mat(Color(0.96, 0.62, 0.08), 0.2, 0.4, Color(0.96, 0.62, 0.08), 1.4), Vector3(0.0, 1.32, 0.0))

	var fighters: Array = state["fighters"]
	var n: int = fighters.size()
	for i in range(n):
		var f: Dictionary = fighters[i]
		var ang: float = (float(i) / float(maxi(1, n))) * TAU
		var pos := Vector3(cos(ang) * 3.55, 0.26, sin(ang) * 3.55)
		var rig: Dictionary = _build_fighter_rig(f, "mafia")
		var rnode: Node3D = rig["root"]
		rnode.position = pos
		arena_root.add_child(rnode)
		rnode.look_at(Vector3(0.0, 0.26, 0.0), Vector3.UP)
		rig["home"] = pos
		rigs[str(f["id"])] = rig


func _build_royale(state: Dictionary) -> void:
	_set_mood("default")
	cam_yaw = 0.2
	cam_pitch = -0.74
	cam_dist = 14.5
	cam_target = Vector3(0.0, 0.8, 0.0)
	_add_floor(44.0, Color(0.05, 0.08, 0.12))

	var isl := CylinderMesh.new()
	isl.top_radius = 9.4
	isl.bottom_radius = 10.0
	isl.height = 0.52
	_add_mesh(arena_root, isl, _make_mat(Color(0.17, 0.22, 0.24), 0.92, 0.05), Vector3(0.0, 0.26, 0.0))

	var crate_mat := _make_mat(Color(0.42, 0.34, 0.24), 0.85, 0.08)
	var gold_mat := _make_mat(Color(0.86, 0.52, 0.08), 0.45, 0.35)
	var coords: Array = [
		Vector2(0, 0), Vector2(3.2, 1.8), Vector2(-3.1, -2.1), Vector2(2.4, -3.5),
		Vector2(-2.8, 3.1), Vector2(5.1, -1.2), Vector2(-4.8, 0.9), Vector2(0.5, 4.6)
	]
	for i in range(coords.size()):
		var c: Vector2 = coords[i]
		var sz: float = 1.35 if i == 0 else 0.88
		var cm := BoxMesh.new()
		cm.size = Vector3(sz, sz, sz)
		_add_mesh(arena_root, cm, gold_mat if i == 0 else crate_mat, Vector3(c.x, 0.52 + sz * 0.5, c.y), Vector3(0.0, float(i) * 32.0, 0.0))

	# Custom Spatial Shader Storm Cylinder
	var cyl := CylinderMesh.new()
	cyl.top_radius = 1.0
	cyl.bottom_radius = 1.0
	cyl.height = 5.4
	cyl.cap_top = false
	cyl.cap_bottom = false
	var sh := Shader.new()
	sh.code = STORM_SHADER_CODE
	var smat := ShaderMaterial.new()
	smat.shader = sh
	royale_storm = MeshInstance3D.new()
	royale_storm.mesh = cyl
	royale_storm.material_override = smat
	royale_storm.position = Vector3(0.0, 3.0, 0.0)
	royale_target_zone = float(state["zone_radius"])
	royale_storm.scale = Vector3(royale_target_zone, 1.0, royale_target_zone)
	arena_root.add_child(royale_storm)

	for fv in state["fighters"]:
		var f: Dictionary = fv as Dictionary
		var rig: Dictionary = _build_fighter_rig(f, "royale")
		var rnode: Node3D = rig["root"]
		var pos := Vector3(float(f["x"]), 0.52, float(f["z"]))
		rnode.position = pos
		arena_root.add_child(rnode)
		if pos.distance_to(Vector3(0.0, 0.52, 0.0)) > 0.1:
			rnode.look_at(Vector3(0.0, 0.52, 0.0), Vector3.UP)
		rig["home"] = pos
		rig["target_pos"] = pos
		rigs[str(f["id"])] = rig


# ============================================================
# EVENTS, PARTICLES, BEAMS & ANIMATION LOOP
# ============================================================
func spawn_burst(pos: Vector3, col: Color, count: int = 18) -> void:
	var p := CPUParticles3D.new()
	p.position = pos
	p.one_shot = true
	p.explosiveness = 0.92
	p.amount = count
	p.lifetime = 0.48
	p.direction = Vector3(0.0, 1.0, 0.0)
	p.spread = 160.0
	p.initial_velocity_min = 2.5
	p.initial_velocity_max = 6.2
	p.gravity = Vector3(0.0, -9.8, 0.0)
	var bm := BoxMesh.new()
	bm.size = Vector3(0.12, 0.12, 0.12)
	bm.material = _make_mat(col, 0.3, 0.1, col, 1.8)
	p.mesh = bm
	fx_root.add_child(p)
	p.emitting = true
	get_tree().create_timer(0.8).timeout.connect(func() -> void:
		if is_instance_valid(p):
			p.queue_free()
	)


func spawn_beam(from_p: Vector3, to_p: Vector3, col: Color, dur: float = 0.35) -> void:
	var dist: float = from_p.distance_to(to_p)
	if dist < 0.05:
		return
	var bm := CylinderMesh.new()
	bm.top_radius = 0.04
	bm.bottom_radius = 0.04
	bm.height = dist
	var mi := MeshInstance3D.new()
	mi.mesh = bm
	mi.material_override = _make_mat(col, 0.2, 0.0, col, 2.4)
	fx_root.add_child(mi)
	mi.position = (from_p + to_p) * 0.5
	var dir: Vector3 = (to_p - from_p).normalized()
	if absf(dir.dot(Vector3.UP)) < 0.99:
		mi.look_at(to_p, Vector3.UP)
		mi.rotate_object_local(Vector3.RIGHT, PI * 0.5)
	_beams.append({"node": mi, "ttl": dur})


func _update_beams(dt: float) -> void:
	for i in range(_beams.size() - 1, -1, -1):
		var b: Dictionary = _beams[i]
		b["ttl"] = float(b["ttl"]) - dt
		if float(b["ttl"]) <= 0.0:
			var n: Node3D = b["node"]
			if is_instance_valid(n):
				n.queue_free()
			_beams.remove_at(i)


func handle_events(state: Dictionary, events: Array) -> void:
	if current_game == "war":
		_sync_war_visuals(state)
	elif current_game == "buckshot":
		_rebuild_shell_rack(state["magazine"])
	elif current_game == "mafia":
		_set_mood("night" if str(state["phase"]) == "night" else "bunker")
		if is_instance_valid(mafia_beacon):
			var mat := mafia_beacon.material_override as StandardMaterial3D
			mat.emission = Color(0.95, 0.2, 0.2) if str(state["phase"]) == "night" else Color(0.96, 0.62, 0.08)
	elif current_game == "royale":
		royale_target_zone = float(state["zone_radius"])
		for fv in state["fighters"]:
			var f: Dictionary = fv as Dictionary
			var fid: String = str(f["id"])
			if rigs.has(fid):
				rigs[fid]["target_pos"] = Vector3(float(f["x"]), 0.52, float(f["z"]))
				if not bool(f["alive"]):
					rigs[fid]["dead"] = true

	for ev_v in events:
		var ev: Dictionary = ev_v as Dictionary
		var et: String = str(ev.get("type", ""))
		if et == "boxing_exchange":
			for side_k in ["f1", "f2"]:
				var side: Dictionary = ev[side_k]
				var fid: String = str(side["id"])
				if not rigs.has(fid):
					continue
				var r: Dictionary = rigs[fid]
				r["anim"] = str(side["action"])
				r["anim_t"] = 0.7
				set_fighter_bubble(fid, str(side["talk"]), str(side["thought"]), str(side["action"]).to_upper())
				for fv in state["fighters"]:
					if str((fv as Dictionary)["id"]) == fid and not bool((fv as Dictionary)["alive"]):
						r["dead"] = true
				var dmg: int = int(side["dmg"])
				if dmg > 0:
					add_trauma(0.55 if dmg >= 20 else 0.28)
					spawn_burst(Vector3(0.0, 2.0, 0.0), Color(1.0, 0.65, 0.1) if dmg >= 20 else Color(1.0, 0.92, 0.4), 20 if dmg >= 20 else 10)
		elif et.begins_with("war_"):
			var aid: String = str(ev.get("actor_id", ""))
			set_fighter_bubble(aid, str(ev.get("talk", "")), str(ev.get("thought", "")))
			if et == "war_attack":
				var a_p: Vector3 = war_anchors.get(aid, Vector3(0.0, 2.0, 0.0))
				var t_p: Vector3 = war_anchors.get(str(ev.get("target_id", "")), Vector3(0.0, 2.0, 0.0))
				spawn_beam(a_p, t_p, Color(1.0, 0.25, 0.2), 0.55)
				spawn_burst(t_p, Color(1.0, 0.45, 0.1), 22)
				add_trauma(0.45)
		elif et == "buckshot_shot":
			var aid: String = str(ev["actor_id"])
			var tid: String = str(ev["target_id"])
			if rigs.has(tid):
				var tpos: Vector3 = rigs[tid]["home"]
				buckshot_target_yaw = atan2(-tpos.x, -tpos.z)
			set_fighter_bubble(aid, str(ev["talk"]), str(ev["thought"]), "💥 БОЕВОЙ" if str(ev["shell"]) == "live" else "💨 ХОЛОСТОЙ")
			if str(ev["shell"]) == "live":
				buckshot_recoil = 1.0
				add_trauma(0.72)
				if rigs.has(tid):
					var hp_pos: Vector3 = (rigs[tid]["home"] as Vector3) + Vector3(0.0, 1.5, 0.0)
					spawn_beam(Vector3(0.0, 1.4, 0.0), hp_pos, Color(1.0, 0.45, 0.1), 0.35)
					spawn_burst(hp_pos, Color(0.95, 0.2, 0.2), 24)
					for fv in state["fighters"]:
						if str((fv as Dictionary)["id"]) == tid and not bool((fv as Dictionary)["alive"]):
							rigs[tid]["dead"] = true
			else:
				spawn_burst(Vector3(0.0, 1.45, 0.0), Color(0.65, 0.7, 0.78), 8)
		elif et == "buckshot_item":
			set_fighter_bubble(str(ev["actor_id"]), str(ev["talk"]), str(ev["thought"]), "🎒 " + str(ev["item"]))
		elif et == "mafia_speech":
			set_fighter_bubble(str(ev["actor_id"]), str(ev["talk"]), str(ev["thought"]), "Голос" if not str(ev["voted"]).is_empty() else "Воздерж.")
		elif et == "mafia_eject" or et == "mafia_kill":
			var tid: String = str(ev["target_id"])
			if rigs.has(tid):
				rigs[tid]["dead"] = true
				spawn_burst((rigs[tid]["home"] as Vector3) + Vector3(0.0, 1.4, 0.0), Color(0.95, 0.2, 0.2), 20)
				add_trauma(0.45)
		elif et == "royale_shoot":
			var aid: String = str(ev["actor_id"])
			var tid: String = str(ev["target_id"])
			set_fighter_bubble(aid, str(ev["talk"]), str(ev["thought"]), "-%d HP" % int(ev["dmg"]))
			if rigs.has(aid) and rigs.has(tid):
				var from_n: Node3D = rigs[aid]["root"]
				var to_n: Node3D = rigs[tid]["root"]
				spawn_beam(from_n.position + Vector3(0.0, 1.4, 0.0), to_n.position + Vector3(0.0, 1.4, 0.0), Color(1.0, 0.92, 0.45), 0.35)
				spawn_burst(to_n.position + Vector3(0.0, 1.4, 0.0), Color(1.0, 0.45, 0.1), 16)
				add_trauma(0.32)
		elif et.begins_with("royale_"):
			set_fighter_bubble(str(ev["actor_id"]), str(ev["talk"]), str(ev["thought"]))


func _animate_arena(dt: float) -> void:
	for fid in rigs.keys():
		var r: Dictionary = rigs[fid]
		if float(r["talk_ttl"]) > 0.0:
			r["talk_ttl"] = float(r["talk_ttl"]) - dt
			if float(r["talk_ttl"]) <= 0.0 and is_instance_valid(r["talk_lbl"]):
				(r["talk_lbl"] as Label3D).text = ""

		if current_game == "war":
			continue
		var root: Node3D = r["root"]
		if bool(r["dead"]):
			if current_game == "mafia":
				root.position.y = lerpf(root.position.y, -1.6, dt * 3.0)
			else:
				root.rotation_degrees.x = lerpf(root.rotation_degrees.x, -82.0, dt * 5.0)
			continue

		if current_game == "boxing":
			var home: Vector3 = r["home"]
			var dir: float = float(r["dir"])
			var tx: float = home.x
			var tz: float = home.z
			var al: float = 52.0
			var ar: float = 52.0
			if float(r["anim_t"]) > 0.0:
				r["anim_t"] = maxf(0.0, float(r["anim_t"]) - dt)
				var p: float = sin((float(r["anim_t"]) / 0.7) * PI)
				var a: String = str(r["anim"])
				if a == "jab":
					tx = home.x + dir * 0.95 * p
					al = 52.0 + 55.0 * p
				elif a == "heavy" or a == "uppercut":
					tx = home.x + dir * 1.3 * p
					ar = 52.0 + 72.0 * p
				elif a == "block":
					al = 98.0
					ar = 98.0
					tx = home.x - dir * 0.25 * p
				elif a == "dodge":
					tz = dir * 0.95 * p
			root.position.x = lerpf(root.position.x, tx, minf(1.0, dt * 12.0))
			root.position.z = lerpf(root.position.z, tz, minf(1.0, dt * 12.0))
			root.position.y = home.y + absf(sin(_time * 4.5 + dir)) * 0.06
			(r["arm_l"] as Node3D).rotation_degrees.x = lerpf((r["arm_l"] as Node3D).rotation_degrees.x, al, minf(1.0, dt * 15.0))
			(r["arm_r"] as Node3D).rotation_degrees.x = lerpf((r["arm_r"] as Node3D).rotation_degrees.x, ar, minf(1.0, dt * 15.0))
		elif current_game == "royale":
			var tp: Vector3 = r["target_pos"]
			root.position = root.position.lerp(tp, minf(1.0, dt * 6.0))

	if is_instance_valid(buckshot_gun):
		buckshot_gun.rotation.y = lerp_angle(buckshot_gun.rotation.y, buckshot_target_yaw, minf(1.0, dt * 8.0))
		if buckshot_recoil > 0.0:
			buckshot_recoil = maxf(0.0, buckshot_recoil - dt * 4.0)
			buckshot_gun.position.y = 1.34 + buckshot_recoil * 0.2
		else:
			buckshot_gun.position.y = 1.34

	if is_instance_valid(mafia_beacon):
		mafia_beacon.rotation.y += dt * 1.5

	if is_instance_valid(royale_storm):
		var sc: float = lerpf(royale_storm.scale.x, royale_target_zone, minf(1.0, dt * 3.0))
		royale_storm.scale = Vector3(sc, 1.0, sc)
