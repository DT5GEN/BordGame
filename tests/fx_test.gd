extends SceneTree
## Проигрывает анимацию каждой из 100 карт и снимает кадр некоторых: xvfb-run godot -s tests/fx_test.gd
const Fx = preload("res://scripts/chess/fx.gd")

var shot_list := [3, 7, 19, 26, 28, 29, 32, 37, 40, 42, 44, 45, 46, 56, 61, 73]

func _initialize() -> void:
	_go.call_deferred()

func _go() -> void:
	var Models = load("res://scripts/world/models.gd")
	var cards: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/chess_cards.json"))["cards"]
	var world := Node3D.new()
	root.add_child(world)
	var cam := Camera3D.new()
	world.add_child(cam)
	cam.position = Vector3(0.5, 3.4, 5.2)
	cam.look_at(Vector3(0.5, 0.5, 0))
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 30, 0)
	world.add_child(sun)
	var floor_mesh := MeshInstance3D.new()
	floor_mesh.mesh = Models.box(Vector3(14, 0.1, 14))
	floor_mesh.position.y = -0.05
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color("55525f")
	floor_mesh.material_override = fm
	world.add_child(floor_mesh)
	var fx = Fx.new()
	world.add_child(fx)
	var who: Node3D = Models.box_pawn() if Models.has_method("box_pawn") else Node3D.new()
	var foe := Node3D.new()
	for n in [who, foe]:
		var body := MeshInstance3D.new()
		body.mesh = Models.cyl(0.18, 0.3, 0.9, 16)
		body.position.y = 0.45
		n.add_child(body)
		world.add_child(n)
	var frames: Array = []
	for card in cards:
		var num := int(card["n"])
		who.position = Vector3(-1.2, 0, 0)
		foe.position = Vector3(1.8, 0, -0.4)
		if num in shot_list:
			create_timer(0.55 if num in [37, 40, 42, 44, 45] else 0.38).timeout.connect(func():
				var img := root.get_texture().get_image()
				img.resize(400, 225)
				frames.append([num, img]))
		await fx.play(num, card["group"], who, [foe.position, Vector3(2.0, 0, 1.2)], card["target"] == "all")
		if num in shot_list:
			await create_timer(1.0).timeout
	frames.sort_custom(func(a, b): return a[0] < b[0])
	var sheet := Image.create(1600, 225 * 4, false, frames[0][1].get_format())
	for i in frames.size():
		sheet.blit_rect(frames[i][1], Rect2i(0, 0, 400, 225), Vector2i((i % 4) * 400, (i / 4) * 225))
	sheet.save_png("/tmp/fx.png")
	print("FX ok: %d карт, кадров %d" % [cards.size(), frames.size()])
	quit()
