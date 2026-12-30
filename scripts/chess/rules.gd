extends RefCounted
## Правила «Шах и маг»: ход, шаги, карты, защита, клетки. Без графики.
## Все действия идут командами apply({...}), случайность — только из rng с общим зерном,
## поэтому одинаковые команды на разных устройствах дают одинаковую партию (пригодится для сети).

const W := 22
const H := 16
const MAX_HP := 20
const START_HAND := 3
const GOLD_CELLS := 10
const SAFE := [Vector2i(10, 7), Vector2i(11, 7), Vector2i(10, 8), Vector2i(11, 8)]
const DIRS := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
const STARTS := [Vector2i(1, 1), Vector2i(20, 14), Vector2i(20, 1), Vector2i(1, 14), Vector2i(10, 1),
	Vector2i(11, 14), Vector2i(1, 8), Vector2i(20, 7), Vector2i(6, 4), Vector2i(15, 11)]
## Защита, которая действует только до начала своего следующего хода.
const DEF_KEYS := ["invis", "pool", "cancel", "iron", "stance", "dome", "intercept", "thorns", "reflect", "chance", "laststand"]

var cards: Array = []          # описания карт, индекс = номер − 1
var rng := RandomNumberGenerator.new()
var die_faces: Array = [1, 2, 3, 4, 5, 6]
var players: Array = []
var cur := 0
var turn_no := 1
var over := false
var winner := -1
var tier := {}                 # клетка → 0 медная, 1 серебряная, 2 золотая
var used := {}                 # клетка → кто забрал карты
var deck: Array = []           # карты, лежащие в клетках (ровно 10 редких на всё поле)
var events: Array = []         # что произошло: для анимаций и журнала
var t := {}                    # состояние текущего хода

static func load_cards() -> Array:
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/chess_cards.json"))
	return d["cards"]

## list: [{name, hero}], faces — грани кубика партии.
func setup(list: Array, seed_: int, faces: Array = []) -> void:
	cards = load_cards()
	rng.seed = seed_
	if not faces.is_empty():
		die_faces = faces
	players = []
	for i in list.size():
		var hand: Array = []
		for k in START_HAND:
			hand.append(_common_card())
		players.append({"name": list[i]["name"], "hero": int(list[i]["hero"]), "hp": MAX_HP, "alive": true,
			"pos": STARTS[i % STARTS.size()], "hand": hand, "st": {}, "once": {}})
	_make_field()
	cur = 0
	turn_no = 1
	over = false
	_begin_turn()

func _make_field() -> void:
	var cells: Array = []
	for y in H:
		for x in W:
			var p := Vector2i(x, y)
			if not SAFE.has(p):
				cells.append(p)
	_shuffle(cells)
	tier = {}
	used = {}
	var silver := int(round((cells.size() - GOLD_CELLS) / 4.0))
	var total := 0
	for i in cells.size():
		var k := 2 if i < GOLD_CELLS else (1 if i < GOLD_CELLS + silver else 0)
		tier[cells[i]] = k
		total += k + 1
	deck = []
	for n in range(91, 101):
		deck.append(n - 1)
	while deck.size() < total:
		deck.append(_common_card())
	_shuffle(deck)

func _shuffle(a: Array) -> void:
	for i in range(a.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = a[i]
		a[i] = a[j]
		a[j] = tmp

func _common_card() -> int:
	return rng.randi_range(0, 89)

# ---------------------------------------------------------------- геометрия
static func wrap_cell(p: Vector2i) -> Vector2i:
	return Vector2i(posmod(p.x, W), posmod(p.y, H))

## Расстояние для ходьбы: края поля соединены, как на планете.
static func walk_dist(a: Vector2i, b: Vector2i) -> int:
	var dx := absi(a.x - b.x)
	var dy := absi(a.y - b.y)
	return mini(dx, W - dx) + mini(dy, H - dy)

## Расстояние для атак: через край бить нельзя.
static func shot_dist(a: Vector2i, b: Vector2i) -> int:
	return absi(a.x - b.x) + absi(a.y - b.y)

static func inb(p: Vector2i) -> bool:
	return p.x >= 0 and p.y >= 0 and p.x < W and p.y < H

static func in_safe(p: Vector2i) -> bool:
	return SAFE.has(p)

# ---------------------------------------------------------------- ход
func me() -> Dictionary:
	return players[cur]

func _ev(kind: String, data: Dictionary = {}) -> void:
	data["e"] = kind
	events.append(data)

func _say(text: String) -> void:
	_ev("log", {"text": text})

func _begin_turn() -> void:
	var p := me()
	var st: Dictionary = p["st"]
	for k in DEF_KEYS:
		st.erase(k)
	t = {"rolled": false, "moved": false, "roll": 0, "steps": 0, "left": 0, "start": Vector2i.ZERO, "extra_walk": false, "choices": [], "other": false,
		"bonus": 0, "double": false, "extra": [], "slow": int(st.get("slow", 0)), "skip": int(st.get("skip_move", 0)),
		"grab": st.get("grab", {})}
	t["bonus"] = int(st.get("haste", 0))
	for k in ["slow", "skip_move", "grab", "haste"]:
		st.erase(k)
	_ev("turn", {"p": cur})

func _end_turn() -> void:
	if over:
		return
	me()["st"].erase("hurt_by")
	if me()["alive"] and me()["st"].get("extra_turn", false):
		me()["st"].erase("extra_turn")
		_say("%s ходит ещё раз!" % me()["name"])
	else:
		for k in players.size():
			cur = (cur + 1) % players.size()
			if players[cur]["alive"]:
				break
		turn_no += 1
	_begin_turn()

## Выпавшее число — это сколько шагов надо сделать. Каждый шаг — отдельное действие: на соседнюю
## клетку вверх, вниз, влево или вправо, куда угодно, хоть назад. Края поля соединены.
func move_targets() -> Array:
	var from: Vector2i = me()["pos"]
	var out: Array = _straight(from, 1)
	var g: Dictionary = t["grab"]
	if not g.is_empty():
		# захват: дальше заданного от того, кто держит, не отойти
		var holder: Dictionary = players[int(g["who"])]
		if holder["alive"]:
			var limit := maxi(int(g["dist"]), walk_dist(holder["pos"], from))
			out = out.filter(func(c): return walk_dist(holder["pos"], c) <= limit)
	return out

func _straight(from: Vector2i, n: int) -> Array:
	var out: Array = []
	for d in DIRS:
		var c := wrap_cell(from + d * n)
		if not out.has(c):
			out.append(c)
	return out

## Клетки для дополнительного перемещения (после карт «Рывок», «Двойной прыжок», «Отскок»).
## Рывок — по прямой, остальное — любая клетка не дальше стольких шагов.
func extra_targets() -> Array:
	if (t["extra"] as Array).is_empty():
		return []
	var x: Dictionary = t["extra"][0]
	var from: Vector2i = me()["pos"]
	var n := int(x["n"])
	if x["kind"] == "dash":
		return _straight(from, n)
	var out: Array = []
	for yy in H:
		for xx in W:
			var c := Vector2i(xx, yy)
			var d := walk_dist(from, c)
			if d >= 1 and d <= n:
				out.append(c)
	return out

func apply(a: Dictionary) -> bool:
	if over:
		return false
	var p := me()
	match a.get("c", ""):
		"roll":
			if t["rolled"] or t["moved"]:
				return false
			if t["double"]:
				t["choices"] = [_die(), _die()]
				t["rolled"] = true
				_ev("choose", {"values": t["choices"]})
				return true
			t["rolled"] = true
			_set_roll(_die())
			return true
		"choose":
			var ch: Array = t["choices"]
			var i := int(a.get("i", 0))
			if i < 0 or i >= ch.size():
				return false
			t["choices"] = []
			_set_roll(ch[i])
			return true
		"move":         # один шаг
			if t["moved"] or int(t["left"]) <= 0 or not (t["choices"] as Array).is_empty():
				return false
			var to: Vector2i = a["to"]
			if not move_targets().has(to):
				return false
			var from: Vector2i = p["pos"]
			p["pos"] = to
			t["left"] = int(t["left"]) - 1
			_ev("move", {"p": cur, "from": from, "to": to})
			if move_targets().is_empty():      # захват не пускает дальше
				t["left"] = 0
			return true
		"back":         # вернуться туда, откуда начал, и пройти заново
			if t["moved"] or not t["rolled"] or int(t["left"]) >= int(t["steps"]):
				return false
			var here: Vector2i = p["pos"]
			p["pos"] = t["start"]
			t["left"] = t["steps"]
			_ev("jump", {"p": cur, "from": here, "to": p["pos"], "kind": "back"})
			return true
		"finish":       # закончить ходить: только тогда даются карты за клетку
			if t["moved"] or not t["rolled"] or not (t["choices"] as Array).is_empty() or int(t["left"]) > 0:
				return false
			t["moved"] = true
			if not t["extra_walk"]:
				_reward(cur)
			return true
		"step":
			var to2: Vector2i = a["to"]
			if not extra_targets().has(to2):
				return false
			var from2: Vector2i = p["pos"]
			var x: Dictionary = (t["extra"] as Array).pop_front()
			p["pos"] = to2
			_ev("jump", {"p": cur, "from": from2, "to": to2, "kind": x["kind"]})
			return true
		"skip_step":
			if (t["extra"] as Array).is_empty():
				return false
			(t["extra"] as Array).pop_front()
			return true
		"play":
			return _play(int(a.get("h", -1)), a)
		"skip":         # ход отсутствующего (связь пропала)
			_say("%s пропускает ход." % p["name"])
			_end_turn()
			return true
		"end":
			if not t["moved"]:
				return false
			_end_turn()
			return true
	return false

## Команда для передачи по сети: JSON не знает клеток и целых чисел.
static func encode(a: Dictionary) -> Dictionary:
	var out := {}
	for k in a:
		var v: Variant = a[k]
		out[k] = {"x": v.x, "y": v.y} if typeof(v) == TYPE_VECTOR2I else v
	return out

static func decode(a: Dictionary) -> Dictionary:
	var out := {}
	for k in a:
		var v: Variant = a[k]
		if typeof(v) == TYPE_DICTIONARY:
			out[k] = Vector2i(int(v.get("x", 0)), int(v.get("y", 0)))
		elif typeof(v) == TYPE_FLOAT:
			out[k] = int(v)
		else:
			out[k] = v
	return out

## Отпечаток партии: у всех устройств он должен совпадать.
func digest() -> String:
	var parts: Array = ["t%d" % turn_no, "c%d" % cur, "rng%d" % rng.state, "u%d" % used.size(), "d%d" % deck.size()]
	for q in players:
		parts.append("%d,%d:hp%d:h%d" % [q["pos"].x, q["pos"].y, q["hp"], q["hand"].size()])
	return "|".join(parts)

func _die() -> int:
	return int(die_faces[rng.randi_range(0, die_faces.size() - 1)])

func _set_roll(v: int) -> void:
	t["roll"] = v
	var n: int = maxi(0, v + int(t["bonus"]) - int(t["slow"]))
	if t["skip"] > 0:
		n = 0
	t["steps"] = n
	t["left"] = n
	t["start"] = me()["pos"]
	_ev("roll", {"p": cur, "roll": v, "steps": n})
	if n == 0 or move_targets().is_empty():      # замедление или крепкий захват: шагнуть некуда
		t["moved"] = true
		t["left"] = 0
		_say("%s в этот ход не двигается." % me()["name"])

func _reward(i: int) -> void:
	var p: Dictionary = players[i]
	var c: Vector2i = p["pos"]
	if not tier.has(c) or used.has(c):
		return
	used[c] = i
	var n: int = int(tier[c]) + 1
	var got := 0
	for k in n:
		if deck.is_empty():
			break
		p["hand"].append(deck.pop_back())
		got += 1
	_ev("reward", {"p": i, "cell": c, "tier": tier[c], "n": got})
	_say("%s: %s клетка, карт: %d." % [p["name"], ["медная", "серебряная", "золотая"][tier[c]], got])

# ---------------------------------------------------------------- цели
func hostile(card: Dictionary) -> bool:
	return card.get("atk", false)

## Можно ли вообще ударить по игроку j.
func _open_target(j: int) -> bool:
	var q: Dictionary = players[j]
	return j != cur and q["alive"] and not in_safe(q["pos"]) and not q["st"].get("invis", false)

func _in_range(j: int, r: int) -> bool:
	return shot_dist(me()["pos"], players[j]["pos"]) <= r

func _enemies(filter: Callable) -> Array:
	var out: Array = []
	for j in players.size():
		if j != cur and players[j]["alive"] and not in_safe(players[j]["pos"]) and filter.call(j):
			out.append(j)
	return out

## Массовая атака в одну клетку («Взрыв», «Ледяной взрыв»): её можно направить между целями.
func splits(card: Dictionary) -> bool:
	return card.get("mass", false) and card["target"] == "cell" and not card.has("splash") and not card.has("area")

## Это удар «между целями» (каждой достанется половина)?
func is_between(card: Dictionary, c: Vector2i) -> bool:
	return splits(card) and _enemies(func(j): return players[j]["pos"] == c).is_empty() and not area_victims(card, c).is_empty()

## Кого заденет карта по области: target — клетка или соседняя клетка-направление.
func area_victims(card: Dictionary, target: Variant) -> Array:
	var from: Vector2i = me()["pos"]
	var r := int(card.get("range", 0))
	match card["target"]:
		"same":
			return _enemies(func(j): return players[j]["pos"] == from)
		"near":
			return _enemies(func(j): return shot_dist(from, players[j]["pos"]) <= r)
		"all":
			return _enemies(func(_j): return true)
		"cell":
			var c: Vector2i = target
			if splits(card):
				# прямое попадание — по тем, кто стоит в клетке; пустая клетка между целями — по соседям
				var direct := _enemies(func(j): return players[j]["pos"] == c)
				if not direct.is_empty():
					return direct
				var beside := _enemies(func(j): return shot_dist(players[j]["pos"], c) == 1)
				return beside if beside.size() >= 2 else []
			var area := int(card.get("area", 0))
			var splash: bool = card.has("splash")
			return _enemies(func(j):
				var q: Vector2i = players[j]["pos"]
				if card.get("square", false):
					return maxi(absi(q.x - c.x), absi(q.y - c.y)) <= area
				return shot_dist(q, c) <= (1 if splash else 0))
		"dir":
			var dv: Vector2i = target
			var line: Array = []
			for k in range(1, r + 1):
				line.append(from + dv * k)
			return _enemies(func(j): return line.has(players[j]["pos"]))
	return []

## Допустимые цели карты. Игроки — числа, клетки и направления — Vector2i, «на себя» — [null].
func targets(n: int, first: int = -1) -> Array:
	var card: Dictionary = cards[n]
	var p := me()
	var r := int(card.get("range", 0))
	var out: Array = []
	match card["target"]:
		"self":
			return [null]
		"enemy", "splash":
			for j in players.size():
				if _open_target(j) and _in_range(j, r):
					if card["op"] == "steal" and (players[j]["hand"] as Array).is_empty():
						continue
					out.append(j)
		"two":
			for j in players.size():
				if j != first and _open_target(j) and _in_range(j, r):
					out.append(j)
			if first < 0 and out.size() < 2:
				return []
		"avenge":
			var j := int(p["st"].get("hurt_by", -1))
			if j >= 0 and _open_target(j):
				out.append(j)
		"same", "near", "all":
			return [null] if not area_victims(card, null).is_empty() else []
		"dir":
			for dv in DIRS:
				if not area_victims(card, dv).is_empty():
					out.append(dv)
		"cell":
			if card["op"] == "teleport":
				for y in H:
					for x in W:
						var c := Vector2i(x, y)
						if _free(c):
							out.append(c)
			elif card["op"] == "jump" or card["op"] == "dash":
				return [null]     # клетку выбирают вторым шагом
			else:
				for y in H:
					for x in W:
						var c := Vector2i(x, y)
						if shot_dist(p["pos"], c) <= r and not area_victims(card, c).is_empty():
							out.append(c)
	return out

func _free(c: Vector2i) -> bool:
	for q in players:
		if q["alive"] and q["pos"] == c:
			return false
	return true

## Пустая строка — карту можно разыграть; иначе объяснение, почему нельзя.
func why_not(n: int) -> String:
	var card: Dictionary = cards[n]
	var p := me()
	if over:
		return "Партия окончена"
	if not (t["choices"] as Array).is_empty():
		return "Сначала выбери бросок"
	if hostile(card):
		if in_safe(p["pos"]):
			return "Из сейф-зоны атаковать нельзя"
	elif t["other"]:
		return "Вторая карта в этот ход уже сыграна"
	if t["rolled"] and not t["moved"]:
		return "Сначала закончи ходить"
	if card.get("end_only", false) and not t["moved"]:
		return "Только после ходьбы"
	if card.has("need_steps") and (not t["moved"] or int(t["steps"]) < int(card["need_steps"])):
		return "Только после ходьбы минимум на %d" % int(card["need_steps"])
	if card.get("stay", false) and t["moved"]:
		return "Только без движения: сыграй до броска"
	if card.get("before_roll", false) and t["rolled"]:
		return "Только до броска"
	if card.get("safe_only", false) and not in_safe(p["pos"]):
		return "Только в сейф-зоне"
	if card.has("max_hp") and int(p["hp"]) > int(card["max_hp"]):
		return "Только если здоровья %d или меньше" % int(card["max_hp"])
	if card.has("max_hand") and (p["hand"] as Array).size() - 1 > int(card["max_hand"]):
		return "Только если в руке не больше %d карт" % int(card["max_hand"])
	if card.get("once", false) and p["once"].has(n):
		return "Уже использована в этой партии"
	if card.get("need_hurt", false) and not p["st"].has("hurt_by"):
		return "Только если тебя ранили после твоего прошлого хода"
	if targets(n).is_empty():
		return "Некого достать"
	return ""

# ---------------------------------------------------------------- урон
## Один удар картой по игроку j: сначала защита, потом урон по каждому попаданию, потом ответ.
func strike(j: int, dmg: int, hits: int, card: Dictionary) -> void:
	var q: Dictionary = players[j]
	if not q["alive"] or in_safe(q["pos"]):
		return
	var st: Dictionary = q["st"]
	var nodef: bool = card.get("nodef", false)
	if not nodef:
		if card.get("mass", false) and st.get("dome", 0) > 0:
			st.erase("dome")
			_block(j, "купол")
			return
		if st.get("cancel", 0) > 0:
			st["cancel"] -= 1
			_block(j, "атака отменена")
			return
		if st.get("intercept", 0) > 0 and shot_dist(me()["pos"], q["pos"]) <= 1:
			st.erase("intercept")
			_block(j, "перехват")
			_shove(cur, q["pos"], 1)
			return
	var total := 0
	var less := 0
	if not nodef:
		less = int(st.get("iron", 0)) + int(st.get("stance", 0))
		st.erase("iron")
	for k in hits:
		var d := dmg
		if not nodef:
			var cut := mini(d, less if k == 0 else int(st.get("stance", 0)))
			d -= cut
			if not card.get("pierce", false) and st.get("pool", 0) > 0:
				var a := mini(d, int(st["pool"]))
				st["pool"] -= a
				d -= a
			if d >= q["hp"] and st.get("chance", 0) > 0:
				st.erase("chance")
				_block(j, "второй шанс")
				d = 0
			elif d >= q["hp"] and st.get("laststand", 0) > 0:
				st.erase("laststand")
				d = q["hp"] - 1
				_say("%s: последний рубеж!" % q["name"])
		if d > 0:
			total += d
			_hurt(j, d)
		if not q["alive"]:
			break
	if total == 0:
		if q["alive"]:
			_block(j, "урон поглощён")
		return
	st["hurt_by"] = cur
	if nodef:
		return
	var back := 0
	if st.get("reflect", 0) > 0:
		back += mini(total, int(st["reflect"]))
		st.erase("reflect")
	if st.get("thorns", 0) > 0:
		back += int(st["thorns"])
		st.erase("thorns")
	if back > 0 and not in_safe(me()["pos"]):
		_say("%s отвечает: %s получает %d." % [q["name"], me()["name"], back])
		_hurt(cur, back)

func _block(j: int, how: String) -> void:
	_ev("block", {"p": j, "how": how})
	_say("%s защищается: %s." % [players[j]["name"], how])

func _hurt(j: int, d: int) -> void:
	var q: Dictionary = players[j]
	if not q["alive"]:
		return
	q["hp"] = maxi(0, q["hp"] - d)
	_ev("dmg", {"p": j, "n": d})
	if q["hp"] == 0:
		q["alive"] = false
		q["hand"] = []
		_ev("out", {"p": j})
		_say("%s выбывает из игры." % q["name"])

func _heal(j: int, n: int) -> void:
	var q: Dictionary = players[j]
	var v := mini(n, MAX_HP - int(q["hp"]))
	q["hp"] += v
	_ev("heal", {"p": j, "n": v})

## Сдвинуть игрока j на k клеток от точки from (k < 0 — к ней). За край поля не выталкивает.
func _shove(j: int, from: Vector2i, k: int) -> void:
	var q: Dictionary = players[j]
	if not q["alive"]:
		return
	var start: Vector2i = q["pos"]
	for i in absi(k):
		var d: Vector2i = q["pos"] - from
		if k < 0:
			d = -d
			if d == Vector2i.ZERO:
				break
		var step := Vector2i(signi(d.x), 0) if absi(d.x) >= absi(d.y) else Vector2i(0, signi(d.y))
		if step == Vector2i.ZERO:
			step = Vector2i(1, 0) if q["pos"].x < W / 2 else Vector2i(-1, 0)
		if not inb(q["pos"] + step):
			break
		q["pos"] += step
	if q["pos"] != start:
		_ev("shove", {"p": j, "from": start, "to": q["pos"]})

# ---------------------------------------------------------------- карты
func _play(h: int, a: Dictionary) -> bool:
	var p := me()
	if h < 0 or h >= (p["hand"] as Array).size():
		return false
	var n: int = p["hand"][h]
	var card: Dictionary = cards[n]
	if why_not(n) != "":
		return false
	var tg: Variant = a.get("target")
	var tg2: Variant = a.get("target2")
	var allowed := targets(n)
	if allowed != [null] and not allowed.has(tg):
		return false
	if card["target"] == "two" and not targets(n, int(tg)).has(tg2):
		return false
	p["hand"].remove_at(h)
	if card.get("once", false):
		p["once"][n] = true
	if not hostile(card):
		t["other"] = true      # атак за ход сколько угодно, остальная карта одна
	if card.get("stay", false):
		t["moved"] = true
		t["left"] = 0
		t["rolled"] = true
	_ev("card", {"p": cur, "card": n, "target": tg, "target2": tg2})
	_say("%s: «%s»." % [p["name"], card["name"]])
	match card["op"]:
		"hit":
			_play_hit(card, tg, tg2)
		"curse":
			var q: Dictionary = players[int(tg)]
			q["st"]["weak"] = maxi(int(q["st"].get("weak", 0)), int(card["weak"]))
		"steal":
			var q2: Dictionary = players[int(tg)]
			var k := rng.randi_range(0, q2["hand"].size() - 1)
			p["hand"].append(q2["hand"].pop_at(k))
		"pull":
			_shove(int(tg), p["pos"], -int(card["move"]))
		"push":
			_shove(int(tg), p["pos"], int(card["move"]))
		"teleport":
			var from: Vector2i = p["pos"]
			p["pos"] = tg
			_ev("jump", {"p": cur, "from": from, "to": tg, "kind": "teleport"})
		"jump", "dash":
			t["extra"].append({"kind": card["op"], "n": int(card["range"])})
		"heal":
			_heal(cur, int(card["heal"]))
			if card.has("others"):
				for j in players.size():
					if j != cur and players[j]["alive"] and players[j]["pos"] == p["pos"]:
						_heal(j, int(card["others"]))
			if card.get("cleanse", false):
				_cleanse(false)
			if card.has("pool"):
				p["st"]["pool"] = int(p["st"].get("pool", 0)) + int(card["pool"])
			if card.has("steps"):
				_more_steps(int(card["steps"]))
		"cleanse":
			_cleanse(true)
		"def":
			for k in ["pool", "cancel", "stance", "dome", "intercept", "thorns", "reflect", "chance", "laststand"]:
				if card.has(k):
					p["st"][k] = int(p["st"].get(k, 0)) + int(card[k]) if k in ["pool", "cancel"] else int(card[k])
			if card.has("iron"):
				p["st"]["iron"] = maxi(int(p["st"].get("iron", 0)), int(card["iron"]))
			if card.has("invis"):
				p["st"]["invis"] = true
		"rebound":
			t["extra"].append({"kind": "step", "n": int(card["steps"])})
		"boost":
			p["st"]["boost"] = int(p["st"].get("boost", 0)) + int(card["add"])
		"double":
			p["st"]["double"] = true
		"draw":
			for k in int(card["count"]):
				p["hand"].append(_common_card())
		"steps":
			_more_steps(int(card["steps"]))
		"double_roll":
			t["double"] = true
		"haste":
			p["st"]["haste"] = int(p["st"].get("haste", 0)) + int(card["add"])
		"extra_turn":
			p["st"]["extra_turn"] = true
	_check_over()
	return true

## Прибавка шагов: до броска — к броску, после — отдельное перемещение.
func _more_steps(n: int) -> void:
	if t["moved"]:
		# уже сходил: эти шаги делаются так же по одному, карт за клетку за них не дают
		t["moved"] = false
		t["rolled"] = true
		t["extra_walk"] = true
		t["steps"] = n
		t["left"] = n
		t["start"] = me()["pos"]
		if move_targets().is_empty():
			t["moved"] = true
			t["left"] = 0
	else:
		t["bonus"] = int(t["bonus"]) + n

func _cleanse(all: bool) -> void:
	# «действующие отрицательные эффекты»: проклятие и то, что мешает ходить
	var st: Dictionary = me()["st"]
	if all:
		st.erase("weak")
		t["slow"] = 0
		t["skip"] = 0
		t["grab"] = {}
	elif st.has("weak"):
		st.erase("weak")
	elif t["slow"] > 0 or t["skip"] > 0:
		t["slow"] = 0
		t["skip"] = 0
	else:
		t["grab"] = {}

func _play_hit(card: Dictionary, tg: Variant, tg2: Variant) -> void:
	var p := me()
	var st: Dictionary = p["st"]
	var victims: Array = []        # [игрок, урон]
	var dmg := int(card["dmg"])
	match card["target"]:
		"enemy", "avenge":
			victims = [[int(tg), dmg]]
		"two":
			victims = [[int(tg), dmg], [int(tg2), dmg]]
		"splash":
			victims = [[int(tg), dmg]]
			var at: Vector2i = players[int(tg)]["pos"]
			for j in _enemies(func(k): return k != int(tg) and shot_dist(at, players[k]["pos"]) <= 1):
				victims.append([j, int(card["splash"])])
		_:
			var half: bool = card["target"] == "cell" and is_between(card, tg)
			for j in area_victims(card, tg):
				var d := ceili(dmg / 2.0) if half else dmg
				if card["target"] == "cell" and card.has("splash") and players[j]["pos"] != tg:
					d = int(card["splash"])
				victims.append([j, d])
	# усиления и ослабление действуют на одну атаку
	var plus := 0
	var times := 1
	if dmg > 0:
		plus = int(st.get("boost", 0)) - int(st.get("weak", 0))
		if st.get("double", false):
			times = 2
		for k in ["boost", "weak", "double"]:
			st.erase(k)
	var hits := int(card.get("hits", 1))
	for v in victims:
		var j: int = v[0]
		var q: Dictionary = players[j]
		if int(v[1]) > 0:
			strike(j, maxi(0, int(v[1]) + plus) * times, hits, card)
		if q["alive"] and not in_safe(q["pos"]):
			if card.has("skip_move"):
				q["st"]["skip_move"] = 1
			if card.has("slow"):
				q["st"]["slow"] = maxi(int(q["st"].get("slow", 0)), int(card["slow"]))
			if card.get("grab", false):
				q["st"]["grab"] = {"who": cur, "dist": walk_dist(p["pos"], q["pos"])}
			if card.has("push"):
				_shove(j, p["pos"], int(card["push"]))
	if card.has("self_dmg"):
		_hurt(cur, int(card["self_dmg"]))
	if card.has("drain"):
		_heal(cur, int(card["drain"]))
	if card.has("then_step") and p["alive"]:
		t["extra"].append({"kind": "step", "n": int(card["then_step"])})

func _check_over() -> void:
	var alive: Array = []
	for i in players.size():
		if players[i]["alive"]:
			alive.append(i)
	if alive.size() <= 1:
		over = true
		winner = alive[0] if not alive.is_empty() else cur
		_ev("over", {"p": winner})
	elif not me()["alive"]:
		_end_turn()
