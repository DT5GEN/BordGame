extends Node3D
## Анимации карт: у каждой атаки свой вид. Только картинка: на правила и случайность партии не влияет.

const Models = preload("res://scripts/world/models.gd")

signal shake(power: float)

var speed := 1.0          # >1 — медленнее (повтор глазами дрона)

# номер карты → [приём, цвет, размер]
const STYLE := {
	1: ["punch", "ffd9a0", 1.0], 2: ["kick", "c98b52", 1.0], 3: ["slash", "dfe8ff", 1.0], 4: ["slash", "ffe27a", 1.5], 5: ["shield", "c99752", 1.0],
	6: ["double_slash", "dfe8ff", 1.0], 7: ["crit", "ff4a3a", 1.7], 8: ["charge", "ffb347", 1.0], 9: ["sweep", "9fe0ff", 0.9], 10: ["spin", "dfe8ff", 1.0],
	11: ["punch", "ff9ad0", 0.8], 12: ["kick", "ff7a2a", 1.5], 13: ["hilt", "e8c36a", 1.0], 14: ["thrust", "b9f6ff", 1.4], 15: ["thrust", "c6ff8a", 1.0],
	16: ["overhead", "eef2ff", 1.6], 17: ["sweep", "ffb0b0", 1.1], 18: ["chain", "9aa0b0", 1.0], 19: ["hammer", "8f8a99", 1.8], 20: ["series", "ffd9a0", 1.0],
	21: ["stone", "a8a29a", 1.0], 22: ["knife", "e8eef8", 1.0], 23: ["arrow", "d9a55c", 1.0], 24: ["arrow", "ffcf40", 1.7], 25: ["spear", "c9d4e0", 1.0],
	26: ["fireball", "ff7a1a", 1.0], 27: ["ice", "9be8ff", 1.0], 28: ["lightning", "fff27a", 1.0], 29: ["beam", "d28cff", 1.0], 30: ["stones", "a8a29a", 0.9],
	31: ["shadow", "4a2a6a", 1.2], 32: ["bomb_arrow", "ff8a3a", 1.0], 33: ["orb", "4affd8", 1.8], 34: ["ricochet", "ffe27a", 1.0], 35: ["sniper", "ff3a3a", 1.0],
	36: ["shockwave", "cfe6ff", 1.0], 37: ["explosion", "ff7a1a", 1.3], 38: ["slam", "b98a5a", 1.0], 39: ["fire_wave", "ff5a1a", 1.0], 40: ["arrow_rain", "e0b060", 1.0],
	41: ["spin", "ff6a6a", 1.8], 42: ["storm", "fff27a", 1.0], 43: ["ice_burst", "9be8ff", 1.2], 44: ["quake", "a0703a", 1.0], 45: ["magic_storm", "c07aff", 1.0],
	46: ["pillar", "ff6a1a", 1.0], 47: ["spikes", "a8ecff", 1.0], 48: ["sky_bolt", "bfe0ff", 1.6], 52: ["curse", "8a3ad0", 1.0], 55: ["exchange", "4ad0ff", 1.0],
	56: ["freeze", "bff0ff", 1.0], 59: ["curse", "3a9a5a", 1.0], 69: ["drain", "ff3a6a", 1.0], 88: ["pull", "8affc0", 1.0], 89: ["push", "cfe6ff", 1.0],
	95: ["crit", "ff1a1a", 1.4], 96: ["sniper", "40e0ff", 2.0], 97: ["charge", "ff4a1a", 1.6], 98: ["steal", "ffe27a", 1.0],
}

func _mat(col: Color, glow := 1.4, alpha := 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(col, alpha)
	if glow >= 1.0:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED    # светящееся: всегда своего цвета
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m

func _mesh(mesh: Mesh, col: Color, at: Vector3, scl := Vector3.ONE, glow := 1.4, alpha := 1.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _mat(col, glow, alpha)
	mi.position = at
	mi.scale = scl
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi

func _box(x: float, y: float, z: float) -> Mesh:
	return Models.box(Vector3(x, y, z))

func _fade(n: Node3D, t: float) -> void:
	var tw := n.create_tween()
	tw.tween_interval(t)
	tw.tween_property(n, "scale", Vector3.ONE * 0.01, 0.15)
	tw.tween_callback(n.queue_free)

func _wait(s: float) -> void:
	await get_tree().create_timer(s * speed).timeout

func _tw(n: Object, prop: String, to: Variant, t: float) -> Tween:
	var tw := create_tween()
	tw.tween_property(n, prop, to, t * speed)
	return tw

## Расходящееся кольцо.
func ring(at: Vector3, col: Color, size: float, t := 0.5, y := 0.12) -> void:
	var tm := TorusMesh.new()
	tm.inner_radius = 0.42
	tm.outer_radius = 0.5
	var m := _mesh(tm, col, at + Vector3(0, y, 0), Vector3(0.2, 0.4, 0.2), 1.5, 0.95)
	var tw := m.create_tween()
	tw.tween_property(m, "scale", Vector3(size * 1.6, 0.4, size * 1.6), t * speed)
	tw.parallel().tween_property(m.material_override, "albedo_color:a", 0.0, t * speed)
	tw.tween_callback(m.queue_free)

## Осколки во все стороны в точке удара.
func burst(at: Vector3, col: Color, n: int, power := 1.0, s := 0.09) -> void:
	for i in n:
		var a := TAU * i / n + randf() * 0.6
		var m := _mesh(_box(s, s, s), col.lerp(Color.WHITE, randf() * 0.4), at)
		var dst := at + Vector3(cos(a), 0, sin(a)) * randf_range(0.35, 0.9) * power
		var up := randf_range(0.3, 1.0) * power
		var tw := m.create_tween()
		tw.tween_method(func(k: float):
			m.position = at.lerp(dst, k) + Vector3(0, sin(k * PI) * up - at.y * k * k, 0)
			m.rotation = Vector3(k * 7.0, k * 5.0, 0), 0.0, 1.0, randf_range(0.35, 0.6) * speed)
		tw.tween_callback(m.queue_free)

func flash(at: Vector3, col: Color, size: float) -> void:
	var m := _mesh(Models.sphere(0.5, 16), col, at, Vector3.ONE * size * 0.2, 2.5, 0.8)
	var tw := m.create_tween()
	tw.tween_property(m, "scale", Vector3.ONE * size, 0.22 * speed)
	tw.parallel().tween_property(m.material_override, "albedo_color:a", 0.0, 0.22 * speed)
	tw.tween_callback(m.queue_free)
	var l := OmniLight3D.new()
	l.light_color = col
	l.light_energy = 3.0
	l.omni_range = 4.0 * size
	l.position = at + Vector3(0, 0.3, 0)
	add_child(l)
	var tw2 := l.create_tween()
	tw2.tween_property(l, "light_energy", 0.0, 0.35 * speed)
	tw2.tween_callback(l.queue_free)

func impact(at: Vector3, col: Color, size := 1.0) -> void:
	var p := at + Vector3(0, 0.55, 0)
	flash(p, col, 0.8 * size)
	ring(at, col, 0.6 * size)
	burst(p, col, int(8 + 5 * size), size)
	shake.emit(0.05 * size)

func _fly(node: Node3D, from: Vector3, to: Vector3, t: float, arc := 0.6, spin := Vector3.ZERO, trail := Color(0, 0, 0, 0)) -> void:
	node.position = from
	if spin == Vector3.ZERO and from.distance_to(to) > 0.1:
		node.look_at_from_position(from, to + Vector3(0.001, 0, 0), Vector3.UP)
	var last := [0.0]
	var tw := create_tween()
	tw.tween_method(func(k: float):
		node.position = from.lerp(to, k) + Vector3(0, sin(k * PI) * arc, 0)
		if spin != Vector3.ZERO:
			node.rotation = spin * k
		if trail.a > 0.0 and k - float(last[0]) > 0.07:
			last[0] = k
			var d := _mesh(Models.sphere(0.07, 8), trail, node.position, Vector3.ONE, 1.6, 0.7)
			_fade(d, 0.12), 0.0, 1.0, t * speed)
	await tw.finished

func _lunge(who: Node3D, to: Vector3, part := 0.6, lift := 0.35) -> Vector3:
	var home := who.position
	await _tw(who, "position", home.lerp(to, part) + Vector3(0, lift, 0), 0.16).finished
	return home

func _back(who: Node3D, home: Vector3) -> void:
	_tw(who, "position", home, 0.2)

func _blade(at: Vector3, col: Color, size: float) -> Node3D:
	var root := Node3D.new()
	add_child(root)
	root.position = at
	for part in [[_box(0.07, 0.75, 0.02), col, Vector3(0, 0.55, 0)], [_box(0.28, 0.06, 0.06), Color("e8c36a"), Vector3(0, 0.15, 0)], [_box(0.06, 0.22, 0.06), Color("6b4424"), Vector3(0, 0.04, 0)]]:
		var m := MeshInstance3D.new()
		m.mesh = part[0]
		m.material_override = _mat(part[1], 0.7)
		m.position = part[2]
		root.add_child(m)
	root.scale = Vector3.ONE * size
	return root

func _swing(at: Vector3, face: float, col: Color, size: float, from_z: float, to_z: float) -> void:
	var b := _blade(at + Vector3(0, 0.55, 0), col, size)
	b.rotation = Vector3(0, face, from_z)
	await _tw(b, "rotation:z", to_z, 0.18).finished
	_fade(b, 0.08)

func _bolt(from: Vector3, to: Vector3, col: Color, width := 0.06) -> void:
	var pts: Array = [from]
	for i in range(1, 6):
		pts.append(from.lerp(to, i / 6.0) + Vector3(randf_range(-0.25, 0.25), randf_range(-0.2, 0.2), randf_range(-0.25, 0.25)))
	pts.append(to)
	for i in pts.size() - 1:
		_line(pts[i], pts[i + 1], col, width, 0.18)

func _line(a: Vector3, b: Vector3, col: Color, width: float, life: float) -> void:
	if a.distance_to(b) < 0.02:
		return
	var m := _mesh(_box(width, width, 1.0), col, (a + b) * 0.5, Vector3.ONE, 2.5)
	m.look_at_from_position((a + b) * 0.5, b + Vector3(0.001, 0, 0), Vector3.UP)
	m.scale = Vector3(1, 1, a.distance_to(b))
	var tw := m.create_tween()
	tw.tween_property(m, "scale", Vector3(0.05, 0.05, a.distance_to(b)), life * speed)
	tw.tween_callback(m.queue_free)

func _cone(at: Vector3, col: Color, h: float, r: float, glow := 1.0) -> MeshInstance3D:
	var c := CylinderMesh.new()
	c.top_radius = 0.0
	c.bottom_radius = r
	c.height = h
	c.radial_segments = 8
	return _mesh(c, col, at, Vector3.ONE, glow)

## Главный вход: проиграть карту. who — пешка атакующего, goals — точки целей.
## Возвращается в момент, когда удар достиг цели.
func play(n: int, group: String, who: Node3D, goals: Array, mass_all := false) -> void:
	var st: Array = STYLE.get(n, [])
	if st.is_empty():
		await _support(group, who)
		return
	var kind: String = st[0]
	var col := Color(st[1])
	var size: float = st[2]
	var a := who.position
	var from := a + Vector3(0, 0.75, 0)
	var t: Vector3 = goals[0] if not goals.is_empty() else a
	var hit := t + Vector3(0, 0.55, 0)
	var face := atan2(t.x - a.x, t.z - a.z) if a.distance_to(t) > 0.05 else who.rotation.y
	who.rotation.y = face
	match kind:
		"punch", "kick", "hilt", "shield":
			var home := await _lunge(who, t, 0.55, 0.2)
			var mesh: Mesh = Models.sphere(0.13, 12) if kind == "punch" else (_box(0.2, 0.16, 0.34) if kind == "kick" else (Models.cyl(0.3, 0.3, 0.07, 20) if kind == "shield" else _box(0.09, 0.3, 0.09)))
			var p := _mesh(mesh, col, who.position + Vector3(0, 0.25 if kind == "kick" else 0.6, 0), Vector3.ONE * size, 0.8)
			p.rotation = Vector3(PI * 0.5 if kind == "shield" else 0.0, face, 0)
			await _tw(p, "position", hit - Vector3(0, 0.3 if kind == "kick" else 0.0, 0), 0.12).finished
			impact(t, col, size)
			_fade(p, 0.1)
			_back(who, home)
		"series":
			var home2 := await _lunge(who, t, 0.55, 0.15)
			for i in 3:
				var f := _mesh(Models.sphere(0.12, 10), col, who.position + Vector3(0, 0.6, 0))
				await _tw(f, "position", hit + Vector3((i - 1) * 0.22, i * 0.12, 0), 0.09).finished
				impact(t, col, 0.6)
				_fade(f, 0.03)
				await _wait(0.07)
			_back(who, home2)
		"slash", "double_slash", "crit":
			var home3 := await _lunge(who, t, 0.55)
			await _swing(who.position, face, col, size, -1.9, 1.7)
			impact(t, col, size)
			if kind == "double_slash":
				await _swing(who.position, face, col, size, 1.9, -1.7)
				impact(t, col, size)
			if kind == "crit":
				flash(hit, Color.WHITE, 2.2)
				ring(t, col, 1.8, 0.7)
				shake.emit(0.14)
				await _wait(0.2)
			_back(who, home3)
		"overhead", "hammer":
			var home4 := who.position
			await _tw(who, "position", home4.lerp(t, 0.5) + Vector3(0, 1.3, 0), 0.26).finished
			var w: Node3D
			if kind == "hammer":
				w = _mesh(_box(0.55, 0.4, 0.4), col, hit + Vector3(0, 1.6, 0), Vector3.ONE, 0.4)
			else:
				w = _blade(hit + Vector3(0, 1.8, 0), col, size)
				w.rotation.z = PI
			_tw(who, "position", home4.lerp(t, 0.6), 0.14)
			await _tw(w, "position", hit + Vector3(0, 0.3 if kind == "hammer" else 1.1, 0), 0.14).finished
			impact(t, col, size)
			ring(t, Color("ffffff"), 1.6, 0.5)
			shake.emit(0.16)
			await _wait(0.15)
			_fade(w, 0.05)
			_back(who, home4)
		"thrust":
			var home5 := await _lunge(who, t, 0.45, 0.15)
			var sp := _mesh(_box(0.06, 0.06, 0.9 * size), col, who.position + Vector3(0, 0.6, 0), Vector3.ONE, 2.0)
			sp.rotation.y = face
			await _tw(sp, "position", hit, 0.1).finished
			_line(who.position + Vector3(0, 0.6, 0), hit + (hit - from) * 0.4, col, 0.05, 0.25)
			impact(t, col, size)
			_fade(sp, 0.08)
			_back(who, home5)
		"charge":
			var home6 := who.position
			await _tw(who, "position", home6.lerp(t, -0.15), 0.18).finished
			var tw := _tw(who, "position", home6.lerp(t, 0.75), 0.2)
			for i in 5:
				ring(who.position, col, 0.5, 0.35, 0.3)
				await _wait(0.04)
			if tw.is_running():
				await tw.finished
			impact(t, col, 1.4 * size)
			shake.emit(0.12 * size)
			_back(who, home6)
		"sweep":
			var home7 := await _lunge(who, t, 0.5, 0.0)
			var arc := _mesh(_box(0.9, 0.05, 0.12), col, t + Vector3(0, 0.15, 0), Vector3.ONE, 2.0)
			arc.rotation.y = face - 1.8
			await _tw(arc, "rotation:y", face + 1.8, 0.2).finished
			impact(t, col, size * 0.8)
			_fade(arc, 0.05)
			_back(who, home7)
		"spin":
			var blades: Array = []
			for i in 3:
				var b := _blade(from - Vector3(0, 0.2, 0), col, 0.8 * size)
				b.rotation = Vector3(0, TAU * i / 3.0, PI * 0.5)
				blades.append(b)
				_tw(b, "rotation:y", TAU * i / 3.0 + TAU * 2.0, 0.55)
			_tw(who, "rotation:y", face + TAU * 2.0, 0.55)
			await _wait(0.45)
			ring(a, col, 1.4 * size, 0.5, 0.45)
			for g in goals:
				impact(g, col, size)
			await _wait(0.12)
			for b2 in blades:
				_fade(b2, 0.02)
			who.rotation.y = face
		"chain":
			var links: Array = []
			for i in 10:
				var tm := TorusMesh.new()
				tm.inner_radius = 0.05
				tm.outer_radius = 0.1
				var l := _mesh(tm, col, from, Vector3.ONE, 0.6)
				l.rotation = Vector3(0, face, PI * 0.5 if i % 2 == 0 else 0.0)
				links.append(l)
				_tw(l, "position", from.lerp(hit, (i + 1) / 10.0), 0.1 + 0.02 * i)
			await _wait(0.34)
			for i in 3:
				ring(t, col, 0.6, 0.8, 0.25 + i * 0.25)
			shake.emit(0.05)
			await _wait(0.2)
			for l2 in links:
				_fade(l2, 0.1)
		"stone", "knife", "stones":
			var count := 3 if kind == "stones" else 1
			for i in count:
				var obj := _mesh(Models.sphere(0.13, 6) if kind != "knife" else _box(0.05, 0.36, 0.1), col, from, Vector3.ONE * size, 0.3)
				await _fly(obj, from, hit, 0.32 if count == 1 else 0.2, 0.9 if kind != "knife" else 0.2, Vector3(TAU * 3.0, face, 0))
				impact(t, col, 0.8)
				obj.queue_free()
		"arrow", "spear", "bomb_arrow":
			var ar := Node3D.new()
			add_child(ar)
			var shaft := MeshInstance3D.new()
			shaft.mesh = _box(0.05, 0.05, 0.7 if kind != "spear" else 1.1)
			shaft.material_override = _mat(col, 1.6)
			ar.add_child(shaft)
			var tip := MeshInstance3D.new()
			tip.mesh = _box(0.13, 0.13, 0.13) if kind != "bomb_arrow" else Models.sphere(0.14, 10)
			tip.material_override = _mat(Color("e8eef8") if kind != "bomb_arrow" else Color("2a2a2a"), 0.8)
			tip.position.z = -0.4 if kind != "spear" else -0.6
			ar.add_child(tip)
			ar.scale = Vector3.ONE * size
			await _fly(ar, from, hit, 0.3, 0.5 if kind != "spear" else 0.2, Vector3.ZERO, Color(col, 1.0) if size > 1.2 else Color(0, 0, 0, 0))
			ar.queue_free()
			impact(t, col, size)
			if kind == "bomb_arrow":
				await _wait(0.12)
				flash(hit, col, 2.4)
				ring(t, col, 2.0, 0.6)
				burst(hit, col, 22, 1.8, 0.13)
				shake.emit(0.14)
		"fireball", "ice", "shadow", "orb":
			var core := _mesh(Models.sphere(0.2, 14), col, from, Vector3.ONE * 0.2, 2.2)
			if kind == "ice":
				core.mesh = _box(0.22, 0.22, 0.45)
			await _tw(core, "scale", Vector3.ONE * size, 0.25).finished
			await _fly(core, from, hit, 0.42 if kind != "orb" else 0.55, 0.7 if kind == "fireball" else 0.3, Vector3(0, face, TAU) if kind == "ice" else Vector3.ZERO, col)
			core.queue_free()
			impact(t, col, 1.2 * size)
			if kind == "ice":
				_spikes(t, col, 5, 0.4)
			if kind == "shadow":
				for i in 3:
					ring(t, col, 1.2 - i * 0.3, 0.6, 0.2 + 0.35 * i)
		"lightning", "sky_bolt":
			var src: Vector3 = from if kind == "lightning" else hit + Vector3(0, 6.0, 0)
			for i in 3:
				_bolt(src, hit, col, 0.06 * size)
				flash(hit, col, 0.7 * size)
				await _wait(0.09)
			impact(t, col, size)
		"beam":
			var orb := _mesh(Models.sphere(0.16, 12), col, from, Vector3.ONE * 0.2, 2.5)
			await _tw(orb, "scale", Vector3.ONE * 1.3, 0.3).finished
			for i in 5:
				_line(from, hit, col, 0.14 - i * 0.015, 0.2)
				await _wait(0.06)
			impact(t, col, 1.2)
			orb.queue_free()
		"sniper":
			_line(from, hit, col, 0.015, 0.7)
			var dot := _mesh(Models.sphere(0.07, 8), col, hit, Vector3.ONE, 3.0)
			await _wait(0.55)
			flash(from, Color.WHITE, 0.9)
			_line(from, hit, Color.WHITE, 0.09 * size, 0.25)
			await _wait(0.06)
			dot.queue_free()
			impact(t, col, 1.3 * size)
			shake.emit(0.12 * size)
		"ricochet":
			var coin := _mesh(Models.sphere(0.12, 10), col, from, Vector3.ONE, 2.2)
			var prev := from
			for g in goals:
				await _fly(coin, prev, g + Vector3(0, 0.55, 0), 0.26, 0.45, Vector3.ZERO, col)
				impact(g, col, 0.9)
				prev = g + Vector3(0, 0.55, 0)
			coin.queue_free()
		"shockwave":
			for i in 3:
				ring(a, col, 1.6 + i * 0.5, 0.55, 0.2 + 0.2 * i)
				await _wait(0.09)
			for g in goals:
				impact(g, col, 0.8)
		"explosion":
			var bomb := _mesh(Models.sphere(0.2, 12), Color("2a2a2a"), from, Vector3.ONE, 0.2)
			await _fly(bomb, from, t + Vector3(0, 0.2, 0), 0.45, 1.3, Vector3(TAU, 0, TAU))
			await _wait(0.2)
			bomb.queue_free()
			flash(hit, col, 3.0)
			ring(t, col, 1.6, 0.5)
			burst(hit, col, 30, 1.6, 0.16)
			burst(hit, Color("ffe27a"), 14, 1.0)
			shake.emit(0.2)
		"slam", "quake":
			var home8 := who.position
			await _tw(who, "position", home8 + Vector3(0, 1.2, 0), 0.25).finished
			await _tw(who, "position", home8, 0.12).finished
			shake.emit(0.2 if kind == "quake" else 0.12)
			for i in (3 if kind == "quake" else 1):
				ring(a, col, 3.0 + i * 3.0 if kind == "quake" else 2.0, 0.8, 0.1)
			var spots: Array = goals.duplicate()
			for i in (14 if kind == "quake" else 8):
				var ang := TAU * randf()
				spots.append(a + Vector3(cos(ang), 0, sin(ang)) * randf_range(0.8, 7.0 if kind == "quake" else 1.6))
			for s in spots:
				var rock := _cone(s + Vector3(0, -0.3, 0), col, 0.6, 0.2, 0.2)
				_tw(rock, "position:y", 0.25, 0.12)
				_fade(rock, 0.45)
			for g in goals:
				impact(g, col, 0.9)
			if kind == "quake":
				shake.emit(0.2)
				await _wait(0.3)
		"fire_wave":
			var dir := (t - a).normalized()
			for g in goals:
				for k in 3:
					var fl := _cone(g + Vector3(randf_range(-0.25, 0.25), 0.3, randf_range(-0.25, 0.25)), col.lerp(Color("ffe27a"), randf()), randf_range(0.5, 0.9), 0.18, 2.0)
					_fade(fl, 0.45)
				flash(g + Vector3(0, 0.4, 0), col, 0.9)
				burst(g + Vector3(0, 0.3, 0), col, 5, 0.7)
				await _wait(0.09)
			ring(a + dir, col, 1.0)
			shake.emit(0.08)
		"arrow_rain":
			for i in 26:
				var g2: Vector3 = goals[0] + Vector3(randf_range(-1.4, 1.4), 0, randf_range(-1.4, 1.4))
				var ar2 := _mesh(_box(0.035, 0.6, 0.035), col, g2 + Vector3(randf_range(-0.3, 0.3), randf_range(3.5, 5.0), 0), Vector3.ONE, 1.0)
				_tw(ar2, "position", g2 + Vector3(0, 0.25, 0), 0.4 + randf() * 0.2)
				_fade(ar2, 0.9)
				if i % 3 == 0:
					await _wait(0.04)
			await _wait(0.4)
			ring(goals[0], col, 1.9)
			shake.emit(0.1)
		"storm":
			var c: Vector3 = goals[0]
			var clouds: Array = []
			for i in 6:
				clouds.append(_mesh(Models.sphere(0.5, 10), Color("4a4a66"), c + Vector3(randf_range(-1, 1), 3.4 + randf() * 0.3, randf_range(-1, 1)), Vector3(1.3, 0.6, 1.3), 0.3, 0.9))
			await _wait(0.3)
			for i in 6:
				var g3: Vector3 = c + Vector3(randf_range(-1.1, 1.1), 0, randf_range(-1.1, 1.1)) if i > 1 else c
				_bolt(c + Vector3(0, 3.3, 0), g3 + Vector3(0, 0.1, 0), col, 0.07)
				flash(g3 + Vector3(0, 0.4, 0), col, 0.9)
				shake.emit(0.08)
				await _wait(0.1)
			for cl in clouds:
				_fade(cl, 0.1)
		"ice_burst", "freeze":
			var c2: Vector3 = goals[0]
			var snow := _mesh(Models.sphere(0.18, 10), col, from, Vector3.ONE, 2.0)
			await _fly(snow, from, c2 + Vector3(0, 0.6, 0), 0.4, 0.8, Vector3.ZERO, col)
			snow.queue_free()
			if kind == "freeze":
				var cube := _mesh(_box(0.8, 1.2, 0.8), col, c2 + Vector3(0, 0.6, 0), Vector3.ONE * 0.2, 0.8, 0.45)
				await _tw(cube, "scale", Vector3.ONE, 0.25).finished
				await _wait(0.45)
				burst(c2 + Vector3(0, 0.6, 0), col, 16, 1.2)
				cube.queue_free()
			else:
				_spikes(c2, col, 10, 0.8)
				impact(c2, col, 1.4)
		"magic_storm":
			for g in goals:
				var m := _mesh(Models.sphere(0.18, 10), col, g + Vector3(randf_range(-1.5, 1.5), 5.0, randf_range(-1.5, 1.5)), Vector3.ONE, 2.5)
				_fly(m, m.position, g + Vector3(0, 0.55, 0), 0.6, 0.0, Vector3.ZERO, col)
				_fade(m, 0.62 * speed)
			for i in 5:
				ring(a, col, 2.0 + i * 1.6, 0.7, 0.3)
				await _wait(0.1)
			await _wait(0.2)
			for g4 in goals:
				impact(g4, col, 1.0)
		"pillar":
			ring(t, col, 0.9, 0.5)
			await _wait(0.2)
			var p2 := _mesh(Models.cyl(0.32, 0.42, 3.0, 16), col, t + Vector3(0, 1.5, 0), Vector3(0.1, 1, 0.1), 2.0, 0.75)
			await _tw(p2, "scale", Vector3(1.2, 1, 1.2), 0.18).finished
			impact(t, col, 1.3)
			burst(hit, Color("ffe27a"), 12, 1.0)
			await _wait(0.25)
			_fade(p2, 0.05)
		"spikes":
			for i in 5:
				var s2 := _cone(a.lerp(t, (i + 1) / 5.0) + Vector3(0, 0.25, 0), col, 0.5 + i * 0.12, 0.16, 1.0)
				_fade(s2, 0.5)
				await _wait(0.07)
			_spikes(t, col, 7, 0.45)
			impact(t, col, 1.0)
		"curse":
			for i in 14:
				var ang2 := i * 0.9
				var orb2 := _mesh(Models.sphere(0.07, 8), col, t + Vector3(cos(ang2) * 0.55, 1.5 - i * 0.09, sin(ang2) * 0.55), Vector3.ONE, 2.0)
				_fade(orb2, 0.5)
				await _wait(0.035)
			ring(t, col, 0.9, 0.6, 0.3)
		"exchange":
			var o1 := _mesh(Models.sphere(0.16, 10), col, from, Vector3.ONE, 2.2)
			var o2 := _mesh(Models.sphere(0.16, 10), Color("ff5ad0"), hit, Vector3.ONE, 2.2)
			_fly(o2, hit, from, 0.5, -0.3, Vector3.ZERO, Color("ff5ad0"))
			await _fly(o1, from, hit, 0.5, 0.9, Vector3.ZERO, col)
			o1.queue_free()
			o2.queue_free()
			impact(t, col, 0.8)
			impact(a, Color("ff5ad0"), 0.8)
		"drain", "steal":
			impact(t, col, 0.8)
			var count2 := 6 if kind == "drain" else 1
			for i in count2:
				var o3 := _mesh(Models.sphere(0.09, 8) if kind == "drain" else _box(0.28, 0.4, 0.03), col, hit, Vector3.ONE, 2.0)
				_fly(o3, hit, from, 0.55, 0.5 + i * 0.12, Vector3(0, TAU * 2.0, 0) if kind == "steal" else Vector3.ZERO, col if kind == "drain" else Color(0, 0, 0, 0))
				_fade(o3, 0.55 * speed)
				await _wait(0.07)
			await _wait(0.45)
			ring(a, col, 0.8, 0.5, 0.4)
		"pull", "push":
			for i in 5:
				var k2 := (i + 1) / 6.0
				ring(a.lerp(t, 1.0 - k2 if kind == "pull" else k2), col, 0.45, 0.4, 0.5)
				await _wait(0.06)
	await _wait(0.1)

func _spikes(at: Vector3, col: Color, n: int, r: float) -> void:
	for i in n:
		var a := TAU * i / n
		var s := _cone(at + Vector3(cos(a) * r, 0.22, sin(a) * r), col, 0.55, 0.12, 0.9)
		s.rotation = Vector3(sin(a) * 0.45, 0, -cos(a) * 0.45)
		_fade(s, 0.55)

## Карты без удара: лечение, защита, усиление, движение.
func _support(group: String, who: Node3D) -> void:
	var at := who.position
	if group == "Лечение":
		for i in 10:
			var p := at + Vector3(randf_range(-0.4, 0.4), 0.2, randf_range(-0.4, 0.4))
			var a := _mesh(_box(0.2, 0.06, 0.06), Color("6dff8a"), p, Vector3.ONE, 2.0)
			var b := _mesh(_box(0.06, 0.2, 0.06), Color("6dff8a"), p, Vector3.ONE, 2.0)
			for m in [a, b]:
				_tw(m, "position:y", 1.7, 0.7)
				_fade(m, 0.55)
			await _wait(0.04)
		ring(at, Color("6dff8a"), 0.9)
	elif group == "Защита" or group == "Редкая":
		var col := Color("7ac8ff") if group == "Защита" else Color("ffe27a")
		var bubble := _mesh(Models.sphere(0.7, 24), col, at + Vector3(0, 0.55, 0), Vector3.ONE * 0.2, 0.9, 0.3)
		await _tw(bubble, "scale", Vector3.ONE, 0.3).finished
		ring(at, col, 1.0)
		await _wait(0.3)
		_fade(bubble, 0.05)
	else:
		var col2 := Color("ffd24a") if group == "Заклинание" else Color("b8ff5a")
		for i in 4:
			ring(at, col2, 0.55, 0.45, 0.15 + i * 0.3)
			await _wait(0.09)
	await _wait(0.2)
