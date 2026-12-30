extends RefCounted
## Оформление поля «Последнего выжившего»: шахматы, новогоднее и неоновое. Только картинка.

const Models = preload("res://scripts/world/models.gd")

const XMAS := ["1f7a4a", "c0334d", "2b57b0", "7a3fa8", "eef4ff", "2aa3b8"]

static func background(id: String) -> Color:
	return {"newyear": Color("0d1c3d"), "neon": Color("04030b")}.get(id, Color("141a2e"))

static func cell(id: String, x: int, y: int) -> Color:
	var dark := (x + y) % 2 != 0
	match id:
		"newyear":
			# разноцветные плитки «гирляндой»: светлые через одну со снегом
			var c := Color(XMAS[posmod(x * 2 + y * 3, XMAS.size())])
			return c.darkened(0.12) if dark else c.lightened(0.18)
		"neon":
			var hue := fposmod(0.52 + (x + y) * 0.022, 1.0)
			return Color.from_hsv(hue, 0.85, 0.42) if dark else Color.from_hsv(hue, 0.7, 0.1)
	return Color("34323b") if dark else Color("d8d4c8")

static func safe(id: String) -> Color:
	return Color("ffffff") if id == "newyear" else Color("39ff88")

## Подсветка шага должна быть видна на любом поле.
static func reach(id: String, normal: Color) -> Color:
	return Color(1.0, 0.95, 0.2, 0.75) if id == "newyear" else (Color(1, 1, 1, 0.65) if id == "neon" else normal)

static func _glow(col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = col
	return m

static func _piece(parent: Node3D, mesh: Mesh, col: Color, at: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _glow(col)
	mi.position = at
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi

## Основание доски и украшения вокруг неё.
static func decorate(parent: Node3D, id: String, w: int, h: int) -> void:
	var base_col: Color = {"newyear": Color("e8f0fa"), "neon": Color("14102a")}.get(id, Color("2a1c14"))
	Models.add(parent, Models.box(Vector3(w + 0.5, 0.5, h + 0.5)), base_col, Vector3(0, -0.34, 0))
	var hw := w * 0.5 + 0.35
	var hh := h * 0.5 + 0.35
	if id == "neon":
		# светящийся контур по краю
		for side in [-1, 1]:
			_piece(parent, Models.box(Vector3(w + 0.7, 0.08, 0.08)), Color("ff2bd6"), Vector3(0, -0.02, side * (hh - 0.1)))
			_piece(parent, Models.box(Vector3(0.08, 0.08, h + 0.7)), Color("20e8ff"), Vector3(side * (hw - 0.1), -0.02, 0))
		for i in 4:
			var corner := Vector3(hw if i % 2 == 0 else -hw, 1.1, hh if i < 2 else -hh)
			_piece(parent, Models.cyl(0.07, 0.07, 2.4, 12), Color("ff2bd6") if i % 3 == 0 else Color("20e8ff"), corner)
	elif id == "newyear":
		var lamps := [Color("ff3b3b"), Color("ffd83b"), Color("3bff6a"), Color("3bb6ff"), Color("ff6ad5")]
		var bulb := Models.sphere(0.11, 8)
		var n := 0
		for k in range(0, w + 1):
			for side in [-1, 1]:
				_piece(parent, bulb, lamps[n % lamps.size()], Vector3(-w * 0.5 + k, 0.05, side * hh))
				n += 1
		for k in range(0, h + 1):
			for side in [-1, 1]:
				_piece(parent, bulb, lamps[n % lamps.size()], Vector3(side * hw, 0.05, -h * 0.5 + k))
				n += 1
		# ёлки по углам и сторонам
		for at in [Vector3(-hw - 1.3, 0, -hh - 1.0), Vector3(hw + 1.3, 0, -hh - 1.0), Vector3(-hw - 1.3, 0, hh - 1.0), Vector3(hw + 1.3, 0, hh - 1.0), Vector3(-4, 0, -hh - 1.4), Vector3(4, 0, -hh - 1.4)]:
			_tree(parent, at)
		# падающий снег
		var snow := CPUParticles3D.new()
		var flake := Models.sphere(0.035, 6)
		snow.mesh = flake
		snow.material_override = _glow(Color.WHITE)
		snow.amount = 500
		snow.lifetime = 7.0
		snow.preprocess = 7.0
		snow.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		snow.emission_box_extents = Vector3(hw + 2.0, 0.2, hh + 2.0)
		snow.direction = Vector3(0.2, -1, 0.1)
		snow.spread = 12.0
		snow.gravity = Vector3.ZERO
		snow.initial_velocity_min = 0.7
		snow.initial_velocity_max = 1.2
		snow.position.y = 7.0
		snow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(snow)

static func _tree(parent: Node3D, at: Vector3) -> void:
	Models.add(parent, Models.cyl(0.14, 0.18, 0.6, 10), Color("6b4424"), at + Vector3(0, 0.1, 0))
	for i in 3:
		Models.add(parent, Models.cyl(0.02, 0.85 - i * 0.22, 0.85, 16), Color("1f6b3f"), at + Vector3(0, 0.75 + i * 0.48, 0))
	_piece(parent, Models.sphere(0.14, 10), Color("ffd83b"), at + Vector3(0, 2.25, 0))
	var lamps := [Color("ff3b3b"), Color("ffd83b"), Color("3bb6ff")]
	for i in 14:
		var a := i * 2.3
		var t := i / 14.0
		var rad := 0.72 * (1.0 - t) + 0.12
		_piece(parent, Models.sphere(0.07, 8), lamps[i % lamps.size()], at + Vector3(cos(a) * rad, 0.45 + t * 1.55, sin(a) * rad))
