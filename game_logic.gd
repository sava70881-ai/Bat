extends RefCounted
class_name GameLogic

const PERSONALITY_PRESETS: Array = [
	{"name": "Берсерк", "prompt": "Ты яростный агрессор. Ненавидишь ждать, рискуешь, давишь врага силой и дерзко подкалываешь."},
	{"name": "Холодный тактик", "prompt": "Ты расчётливый стратег. Бережёшь ресурсы, просчитываешь вероятности и наказываешь за ошибки."},
	{"name": "Хитрый манипулятор", "prompt": "Ты мастер блефа, интриг и предательств. Обещаешь союзы и бьёшь в спину в лучший момент."},
	{"name": "Железная стена", "prompt": "Ты мастер обороны и выживания. Изматываешь врага, копишь силы и бьёшь наверняка."},
	{"name": "Агент хаоса", "prompt": "Ты непредсказуемый безумец. Ломаешь чужие планы нестандартными ходами и чёрным юмором."},
]

const GAME_DEFS: Dictionary = {
	"boxing": {
		"name": "3D Бокс",
		"min_players": 2,
		"max_players": 2,
		"default_turns": 14,
		"has_roles": false,
		"roles": [],
		"desc": "Дуэль 1v1 на 3D-ринге: джеб, хук, апперкот, блок, уклонение, ярость и нокдауны."
	},
	"war": {
		"name": "3D Война + Дипломатия",
		"min_players": 2,
		"max_players": 4,
		"default_turns": 12,
		"has_roles": true,
		"roles": ["general", "merchant", "saboteur", "fortifier"],
		"desc": "3D-карта 6x6: шахты, крепости, армии, обстрелы, союзы и предательства."
	},
	"buckshot": {
		"name": "3D Дробовик",
		"min_players": 2,
		"max_players": 4,
		"default_turns": 18,
		"has_roles": false,
		"roles": [],
		"desc": "Стол в духе Buckshot Roulette: боевые/холостые патроны, лупа, наручники, обрез, аптечка, пиво."
	},
	"mafia": {
		"name": "3D Бункер / Мафия",
		"min_players": 4,
		"max_players": 6,
		"default_turns": 12,
		"has_roles": true,
		"roles": ["mafia", "detective", "doctor", "citizen"],
		"desc": "Круглый стол бункера: споры, блеф, голосование днём, проверки и диверсии ночью."
	},
	"royale": {
		"name": "3D Королевская битва",
		"min_players": 4,
		"max_players": 8,
		"default_turns": 16,
		"has_roles": true,
		"roles": ["sniper", "juggernaut", "medic", "scout"],
		"desc": "3D-остров с укрытиями, лутом, перестрелками и сужающейся зоной шторма."
	},
}

const BOXING_ACTIONS: Dictionary = {
	"jab": {"name": "Джеб", "dmg": 12, "cost": 10},
	"heavy": {"name": "Хук", "dmg": 24, "cost": 26},
	"uppercut": {"name": "Апперкот", "dmg": 32, "cost": 36},
	"block": {"name": "Блок", "dmg": 0, "cost": 6},
	"dodge": {"name": "Уклонение", "dmg": 0, "cost": 16},
	"taunt": {"name": "Провокация", "dmg": 0, "cost": 4},
	"rest": {"name": "Передышка", "dmg": 0, "cost": -30},
}


static func create_match(game_id: String, roster: Array, role_mode: String) -> Dictionary:
	var def: Dictionary = GAME_DEFS[game_id]
	var max_p: int = int(def["max_players"])
	var active: Array = []
	for i in range(mini(roster.size(), max_p)):
		active.append((roster[i] as Dictionary).duplicate(true))

	match game_id:
		"boxing":
			return _create_boxing(active)
		"war":
			return _create_war(active, role_mode)
		"buckshot":
			return _create_buckshot(active)
		"mafia":
			return _create_mafia(active, role_mode)
		"royale":
			return _create_royale(active, role_mode)
	return _create_boxing(active)


static func _create_boxing(active: Array) -> Dictionary:
	var fighters: Array = []
	for i in range(mini(2, active.size())):
		var f: Dictionary = active[i]
		f["slot"] = i
		f["hp"] = 100
		f["max_hp"] = 100
		f["stamina"] = 100
		f["rage"] = 0
		f["alive"] = true
		f["last_action"] = "нет"
		fighters.append(f)
	return {"game_id": "boxing", "round": 0, "phase": "fight", "fighters": fighters, "winner": null}


static func _create_war(active: Array, role_mode: String) -> Dictionary:
	var pool: Array = ["general", "merchant", "saboteur", "fortifier"]
	var shuffled: Array = pool.duplicate()
	shuffled.shuffle()
	var size: int = 6
	var grid: Array = []
	for y in range(size):
		for x in range(size):
			var ttype: String = "plain"
			if (x == 2 or x == 3) and (y == 2 or y == 3):
				ttype = "mine"
			elif (x == 0 and y == 3) or (x == 5 and y == 2) or (x == 2 and y == 0) or (x == 3 and y == 5):
				ttype = "mountain"
			grid.append({"x": x, "y": y, "type": ttype, "owner": "", "troops": 3 if ttype == "mine" else 1})

	var corners: Array = [Vector2i(0, 0), Vector2i(5, 5), Vector2i(5, 0), Vector2i(0, 5)]
	var fighters: Array = []
	for i in range(active.size()):
		var f: Dictionary = active[i]
		var r_manual: String = str(f.get("role", "auto"))
		var role: String = r_manual if (role_mode == "manual" and pool.has(r_manual)) else str(shuffled[i % shuffled.size()])
		var bpos: Vector2i = corners[i]
		var tile: Dictionary = grid[bpos.y * size + bpos.x]
		tile["type"] = "base"
		tile["owner"] = str(f["id"])
		tile["troops"] = 10
		f["slot"] = i
		f["role"] = role
		f["hp"] = 10
		f["max_hp"] = 25
		f["gold"] = 10
		f["troops"] = 10
		f["sectors"] = 1
		f["fortified"] = 0
		f["alive"] = true
		f["base_x"] = bpos.x
		f["base_y"] = bpos.y
		fighters.append(f)
	return {"game_id": "war", "round": 0, "size": size, "grid": grid, "fighters": fighters, "diplomacy": [], "winner": null}


static func _gen_magazine() -> Array:
	var total: int = randi_range(4, 7)
	var live: int = clampi(int(round(float(total) * randf_range(0.35, 0.65))), 1, total - 1)
	var shells: Array = []
	for i in range(live):
		shells.append("live")
	for i in range(total - live):
		shells.append("blank")
	shells.shuffle()
	return shells


static func _deal_buckshot_items(fighters: Array) -> void:
	var pool: Array = ["magnifier", "cuffs", "medkit", "saw", "beer"]
	for fv in fighters:
		var f: Dictionary = fv as Dictionary
		if not bool(f["alive"]):
			continue
		var items: Array = f["items"]
		while items.size() < 3:
			items.append(str(pool[randi() % pool.size()]))


static func _create_buckshot(active: Array) -> Dictionary:
	var fighters: Array = []
	for i in range(active.size()):
		var f: Dictionary = active[i]
		f["slot"] = i
		f["hp"] = 4
		f["max_hp"] = 4
		f["items"] = []
		f["cuffed"] = false
		f["known_shell"] = ""
		f["alive"] = true
		fighters.append(f)
	_deal_buckshot_items(fighters)
	return {
		"game_id": "buckshot",
		"round": 0,
		"turn_idx": 0,
		"magazine": _gen_magazine(),
		"sawed_off": false,
		"fighters": fighters,
		"winner": null,
	}


static func _create_mafia(active: Array, role_mode: String) -> Dictionary:
	var count: int = active.size()
	var mafia_cnt: int = 2 if count >= 6 else 1
	var bag: Array = []
	for i in range(mafia_cnt):
		bag.append("mafia")
	bag.append("detective")
	bag.append("doctor")
	while bag.size() < count:
		bag.append("citizen")
	bag.shuffle()
	var valid: Array = ["mafia", "detective", "doctor", "citizen"]
	var fighters: Array = []
	for i in range(count):
		var f: Dictionary = active[i]
		var r_manual: String = str(f.get("role", "auto"))
		f["slot"] = i
		f["role"] = r_manual if (role_mode == "manual" and valid.has(r_manual)) else str(bag[i])
		f["hp"] = 1
		f["max_hp"] = 1
		f["alive"] = true
		f["checked"] = []
		fighters.append(f)

	var has_m: bool = false
	var has_c: bool = false
	for fv in fighters:
		var role_s: String = str((fv as Dictionary)["role"])
		if role_s == "mafia":
			has_m = true
		else:
			has_c = true
	if not has_m and fighters.size() > 0:
		(fighters[0] as Dictionary)["role"] = "mafia"
	if not has_c and fighters.size() > 1:
		(fighters[fighters.size() - 1] as Dictionary)["role"] = "citizen"

	return {"game_id": "mafia", "round": 0, "phase": "day", "fighters": fighters, "chat": [], "winner": null, "winning_team": ""}


static func _create_royale(active: Array, role_mode: String) -> Dictionary:
	var pool: Array = ["sniper", "juggernaut", "medic", "scout"]
	var n: int = active.size()
	var fighters: Array = []
	for i in range(n):
		var f: Dictionary = active[i]
		var r_manual: String = str(f.get("role", "auto"))
		var role: String = r_manual if (role_mode == "manual" and pool.has(r_manual)) else str(pool[i % pool.size()])
		var ang: float = (float(i) / float(maxi(1, n))) * TAU
		var rad: float = 6.2
		f["slot"] = i
		f["role"] = role
		f["hp"] = 100
		f["max_hp"] = 100
		f["armor"] = 45 if role == "juggernaut" else 15
		f["weapon_dmg"] = 28 if role == "sniper" else 18
		f["medkits"] = 2 if role == "medic" else 1
		f["ambush"] = false
		f["cover"] = false
		f["x"] = snappedf(cos(ang) * rad, 0.1)
		f["z"] = snappedf(sin(ang) * rad, 0.1)
		f["alive"] = true
		fighters.append(f)
	return {"game_id": "royale", "round": 0, "zone_radius": 8.5, "fighters": fighters, "winner": null}


# ---------------- PROMPTS & LEGAL ACTIONS ----------------

static func build_prompt(state: Dictionary, me: Dictionary, memory_text: String) -> Dictionary:
	var gid: String = str(state["game_id"])
	match gid:
		"boxing":
			return _prompt_boxing(state, me, memory_text)
		"war":
			return _prompt_war(state, me, memory_text)
		"buckshot":
			return _prompt_buckshot(state, me, memory_text)
		"mafia":
			return _prompt_mafia(state, me, memory_text)
		"royale":
			return _prompt_royale(state, me, memory_text)
	return {"legal": ["wait"], "prompt": "Верни {\"action\":\"wait\"}"}


static func _prompt_boxing(state: Dictionary, me: Dictionary, mem: String) -> Dictionary:
	var enemy: Dictionary = state["fighters"][0]
	for fv in state["fighters"]:
		if str((fv as Dictionary)["id"]) != str(me["id"]):
			enemy = fv as Dictionary
	var legal: Array = ["rest"]
	for act_id in BOXING_ACTIONS.keys():
		if act_id == "rest":
			continue
		if int(me["stamina"]) >= int(BOXING_ACTIONS[act_id]["cost"]):
			legal.append(act_id)
	var p: String = "БОКС 1v1 — Раунд %d.
ТЫ (%s): HP %d/100, Стамина %d/100, Ярость %d%%.
ВРАГ (%s): HP %d/100, Стамина %d/100, прошлый ход: %s.
Память: %s
Доступные действия: %s.
Правила: jab(12ур,-10ст), heavy(24ур,-26ст), uppercut(32ур,-36ст), block(-72%%ур), dodge(уклон от heavy/uppercut + контратака 14ур), taunt(+35%% ярости), rest(+30ст,+6HP).
Ответь СТРОГО одним JSON:
{\"thought\":\"мысль\",\"action\":\"%s\",\"talk\":\"короткая дерзкая фраза\"}" % [
		int(state["round"]), str(me["name"]), int(me["hp"]), int(me["stamina"]), int(me["rage"]),
		str(enemy["name"]), int(enemy["hp"]), int(enemy["stamina"]), str(enemy["last_action"]),
		mem, ", ".join(legal), str(legal[0])
	]
	return {"legal": legal, "prompt": p}


static func _prompt_war(state: Dictionary, me: Dictionary, mem: String) -> Dictionary:
	var legal: Array = ["expand"]
	if int(me["gold"]) >= 6:
		legal.append("recruit")
	if int(me["gold"]) >= 4:
		legal.append("fortify")
	if int(me["troops"]) >= 4:
		legal.append("attack")
	if int(me["gold"]) >= 3 or str(me["role"]) == "saboteur":
		legal.append("raid")
	var lines: Array = []
	var enemy_id: String = ""
	for fv in state["fighters"]:
		var f: Dictionary = fv as Dictionary
		if bool(f["alive"]) and str(f["id"]) != str(me["id"]) and enemy_id.is_empty():
			enemy_id = str(f["id"])
		lines.append("%s(id:%s, роль:%s): %s" % [
			str(f["name"]), str(f["id"]), str(f["role"]),
			"войск=%d, сект=%d, зол=%d" % [int(f["troops"]), int(f["sectors"]), int(f["gold"])] if bool(f["alive"]) else "ПАЛ"
		])
	var dip: Array = state["diplomacy"]
	var dip_txt: String = "
".join(dip.slice(maxi(0, dip.size() - 4))) if dip.size() > 0 else "Чат пуст."
	var p: String = "ВОЙНА 3D (6x6) — Ход %d.
ТЫ: %s (id:%s, роль:%s), Золото:%d, Войска:%d, Секторов:%d.
Державы:
%s
Дипломатия:
%s
Память: %s
Действия: %s (для attack/raid укажи target = id врага).
Ответь СТРОГО JSON:
{\"thought\":\"план\",\"action\":\"%s\",\"target\":\"%s\",\"message\":\"реплика в дипломатический чат\",\"talk\":\"приказ\"}" % [
		int(state["round"]), str(me["name"]), str(me["id"]), str(me["role"]),
		int(me["gold"]), int(me["troops"]), int(me["sectors"]),
		"
".join(lines), dip_txt, mem, ", ".join(legal), str(legal[0]), enemy_id
	]
	return {"legal": legal, "prompt": p}


static func _prompt_buckshot(state: Dictionary, me: Dictionary, mem: String) -> Dictionary:
	var mag: Array = state["magazine"]
	var live_cnt: int = 0
	for s in mag:
		if str(s) == "live":
			live_cnt += 1
	var blank_cnt: int = mag.size() - live_cnt
	var legal: Array = ["shoot_enemy", "shoot_self"]
	var items: Array = me["items"]
	if items.size() > 0:
		legal.append("use_item")
	var enemies: Array = []
	var first_e: String = ""
	for fv in state["fighters"]:
		var f: Dictionary = fv as Dictionary
		if bool(f["alive"]) and str(f["id"]) != str(me["id"]):
			if first_e.is_empty():
				first_e = str(f["id"])
			enemies.append("%s(id:%s,HP:%d)" % [str(f["name"]), str(f["id"]), int(f["hp"])])
	var known: String = str(me["known_shell"])
	var known_txt: String = ("СЕКРЕТ ЛУПЫ: следующий патрон %s!" % ("БОЕВОЙ" if known == "live" else "ХОЛОСТОЙ")) if not known.is_empty() else "Патрон неизвестен."
	var p: String = "ДРОБОВИК (Buckshot Roulette) — Ход %d.
ТЫ: %s (HP:%d/%d), Предметы:[%s]. Враги: %s.
В магазине: %d БОЕВЫХ, %d ХОЛОСТЫХ. Обрез x2: %s. %s
Память: %s
Действия: shoot_enemy (укажи target), shoot_self (холостой = доп. ход!), use_item (укажи item из твоих).
Ответь СТРОГО JSON:
{\"thought\":\"расчёт\",\"action\":\"shoot_enemy\",\"target\":\"%s\",\"item\":\"%s\",\"talk\":\"фраза за столом\"}" % [
		int(state["round"]), str(me["name"]), int(me["hp"]), int(me["max_hp"]),
		", ".join(items), ", ".join(enemies), live_cnt, blank_cnt,
		"ДА" if bool(state["sawed_off"]) else "нет", known_txt, mem,
		first_e, str(items[0]) if items.size() > 0 else ""
	]
	return {"legal": legal, "prompt": p}


static func _prompt_mafia(state: Dictionary, me: Dictionary, mem: String) -> Dictionary:
	var is_night: bool = str(state["phase"]) == "night"
	var alive_list: Array = []
	var first_other: String = ""
	for fv in state["fighters"]:
		var f: Dictionary = fv as Dictionary
		if bool(f["alive"]):
			alive_list.append("%s(id:%s)" % [str(f["name"]), str(f["id"])])
			if str(f["id"]) != str(me["id"]) and first_other.is_empty():
				first_other = str(f["id"])
	if not is_night:
		var chat: Array = state["chat"]
		var recent: String = "
".join(chat.slice(maxi(0, chat.size() - 6))) if chat.size() > 0 else "Споры только начались."
		var chk: Array = me["checked"]
		var p: String = "БУНКЕР/МАФИЯ — День %d.
ТЫ: %s (id:%s), ТАЙНАЯ РОЛЬ: %s. %s
Живы: %s.
Последние речи:
%s
Память: %s
Выступи с речью и проголосуй (action: vote + target id, или abstain).
Ответь СТРОГО JSON:
{\"thought\":\"мысль\",\"action\":\"vote\",\"target\":\"%s\",\"talk\":\"твоя речь за столом\"}" % [
			int(state["round"]), str(me["name"]), str(me["id"]), str(me["role"]).to_upper(),
			("Проверки: " + "; ".join(chk)) if chk.size() > 0 else "",
			", ".join(alive_list), recent, mem, first_other
		]
		return {"legal": ["vote", "abstain"], "prompt": p}

	var role: String = str(me["role"])
	var act: String = "wait"
	var task: String = "Ты спишь. Верни action: wait."
	if role == "mafia":
		act = "kill"
		task = "Выбери жертву (action: kill, target: id)."
	elif role == "doctor":
		act = "heal"
		task = "Выбери кого спасти (action: heal, target: id)."
	elif role == "detective":
		act = "inspect"
		task = "Выбери кого проверить (action: inspect, target: id)."
	var pn: String = "БУНКЕР/МАФИЯ — Ночь %d. Твоя роль: %s. Живые: %s. %s
Ответь СТРОГО JSON:
{\"thought\":\"выбор\",\"action\":\"%s\",\"target\":\"%s\",\"talk\":\"...\"}" % [
		int(state["round"]), role.to_upper(), ", ".join(alive_list), task, act, first_other
	]
	return {"legal": [act], "prompt": pn}


static func _prompt_royale(state: Dictionary, me: Dictionary, mem: String) -> Dictionary:
	var legal: Array = ["move_center", "loot", "shoot", "ambush", "cover"]
	if int(me["medkits"]) > 0 and int(me["hp"]) < 100:
		legal.append("heal")
	var dist: float = Vector2(float(me["x"]), float(me["z"])).length()
	var in_storm: bool = dist > float(state["zone_radius"])
	var others: Array = []
	var first_e: String = ""
	for fv in state["fighters"]:
		var f: Dictionary = fv as Dictionary
		if bool(f["alive"]) and str(f["id"]) != str(me["id"]):
			if first_e.is_empty():
				first_e = str(f["id"])
			others.append("%s(id:%s,HP:%d,Бр:%d)" % [str(f["name"]), str(f["id"]), int(f["hp"]), int(f["armor"])])
	var p: String = "КОРОЛЕВСКАЯ БИТВА 3D — Ход %d. Зона: %.1fм.
ТЫ: %s (класс:%s), HP:%d, Броня:%d, Оружие:%dур, Аптечек:%d, до центра:%.1fм (%s).
Враги: %s.
Память: %s
Действия: %s (для shoot укажи target).
Ответь СТРОГО JSON:
{\"thought\":\"тактика\",\"action\":\"%s\",\"target\":\"%s\",\"talk\":\"фраза по рации\"}" % [
		int(state["round"]), float(state["zone_radius"]), str(me["name"]), str(me["role"]),
		int(me["hp"]), int(me["armor"]), int(me["weapon_dmg"]), int(me["medkits"]), dist,
		"В ШТОРМЕ -18HP!" if in_storm else "в зоне",
		", ".join(others), mem, ", ".join(legal), str(legal[0]), first_e
	]
	return {"legal": legal, "prompt": p}


# ---------------- OPTIONAL LOCAL BOT (ONLY IF USER EXPLICITLY SELECTS BOT) ----------------

static func bot_decision(state: Dictionary, me: Dictionary) -> Dictionary:
	var gid: String = str(state["game_id"])
	if gid == "boxing":
		var st: int = int(me["stamina"])
		var act: String = "rest" if st < 24 else (["jab", "heavy", "block", "dodge"][randi() % 4])
		if act != "rest" and st < int(BOXING_ACTIONS[act]["cost"]):
			act = "jab" if st >= 10 else "rest"
		return {"action": act, "target": "", "item": "", "thought": "Локальный бот", "talk": "Поехали!", "message": ""}
	elif gid == "war":
		var enemies: Array = _alive_enemies(state, me)
		var tid: String = str((enemies[0] as Dictionary)["id"]) if enemies.size() > 0 else ""
		var act: String = "recruit" if int(me["gold"]) >= 6 and int(me["troops"]) < 12 else ("attack" if int(me["troops"]) >= 6 and not tid.is_empty() else "expand")
		return {"action": act, "target": tid, "item": "", "thought": "Локальный бот", "talk": "Приказ отдан!", "message": "Границы под контролем."}
	elif gid == "buckshot":
		var enemies: Array = _alive_enemies(state, me)
		var tid: String = str((enemies[0] as Dictionary)["id"]) if enemies.size() > 0 else ""
		var items: Array = me["items"]
		if int(me["hp"]) < int(me["max_hp"]) and items.has("medkit"):
			return {"action": "use_item", "target": str(me["id"]), "item": "medkit", "thought": "Лечусь", "talk": "Аптечка!", "message": ""}
		return {"action": "shoot_enemy", "target": tid, "item": "", "thought": "Стреляю во врага", "talk": "Проверим патрон!", "message": ""}
	elif gid == "mafia":
		var enemies: Array = _alive_enemies(state, me)
		var tid: String = str((enemies[randi() % enemies.size()] as Dictionary)["id"]) if enemies.size() > 0 else ""
		if str(state["phase"]) == "night":
			var r: String = str(me["role"])
			var a: String = "kill" if r == "mafia" else ("heal" if r == "doctor" else ("inspect" if r == "detective" else "wait"))
			return {"action": a, "target": tid, "item": "", "thought": "Ночной ход", "talk": "...", "message": ""}
		return {"action": "vote", "target": tid, "item": "", "thought": "Подозреваю его", "talk": "Я за изгнание!", "message": ""}
	else:
		var enemies: Array = _alive_enemies(state, me)
		var tid: String = str((enemies[0] as Dictionary)["id"]) if enemies.size() > 0 else ""
		var dist: float = Vector2(float(me["x"]), float(me["z"])).length()
		var act: String = "move_center" if dist > float(state["zone_radius"]) - 1.0 else ("heal" if int(me["hp"]) < 45 and int(me["medkits"]) > 0 else "shoot")
		return {"action": act, "target": tid, "item": "", "thought": "Локальный бот", "talk": "Вижу цель!", "message": ""}


static func _alive_enemies(state: Dictionary, me: Dictionary) -> Array:
	var out: Array = []
	for fv in state["fighters"]:
		var f: Dictionary = fv as Dictionary
		if bool(f["alive"]) and str(f["id"]) != str(me["id"]):
			out.append(f)
	return out


static func _find_target(state: Dictionary, me: Dictionary, raw_target: String) -> Dictionary:
	var enemies: Array = _alive_enemies(state, me)
	if enemies.is_empty():
		return {}
	var low: String = raw_target.to_lower()
	if not low.is_empty():
		for ev in enemies:
			var e: Dictionary = ev as Dictionary
			if str(e["id"]).to_lower() == low or str(e["name"]).to_lower().find(low) != -1:
				return e
	return enemies[randi() % enemies.size()] as Dictionary


# ---------------- TURN RESOLVERS ----------------

static func resolve_turn(state: Dictionary, decisions: Dictionary, active_actor: Dictionary = {}) -> Dictionary:
	var gid: String = str(state["game_id"])
	match gid:
		"boxing":
			return _resolve_boxing(state, decisions)
		"war":
			return _resolve_war(state, decisions)
		"buckshot":
			return _resolve_buckshot(state, active_actor, decisions.get(str(active_actor.get("id", "")), {}))
		"mafia":
			return _resolve_mafia(state, decisions)
		"royale":
			return _resolve_royale(state, decisions)
	return {"events": [], "summary": "", "done": true}


static func _resolve_boxing(state: Dictionary, decisions: Dictionary) -> Dictionary:
	var f1: Dictionary = state["fighters"][0]
	var f2: Dictionary = state["fighters"][1]
	var d1: Dictionary = decisions.get(str(f1["id"]), {"action": "rest", "talk": "", "thought": ""})
	var d2: Dictionary = decisions.get(str(f2["id"]), {"action": "rest", "talk": "", "thought": ""})
	var a1: String = str(d1.get("action", "rest"))
	var a2: String = str(d2.get("action", "rest"))
	if not BOXING_ACTIONS.has(a1):
		a1 = "rest"
	if not BOXING_ACTIONS.has(a2):
		a2 = "rest"

	for pair in [[f1, a1], [f2, a2]]:
		var f: Dictionary = pair[0]
		var act: String = pair[1]
		f["stamina"] = clampi(int(f["stamina"]) - int(BOXING_ACTIONS[act]["cost"]), 0, 100)
		if act == "rest":
			f["hp"] = mini(100, int(f["hp"]) + 6)
		if act == "taunt":
			f["rage"] = mini(100, int(f["rage"]) + 35)
		f["last_action"] = act

	var hit12: Dictionary = _boxing_hit(f1, f2, a1, a2)
	var hit21: Dictionary = _boxing_hit(f2, f1, a2, a1)
	f2["hp"] = maxi(0, int(f2["hp"]) - int(hit12["dmg"]) - int(hit21["counter"]))
	f1["hp"] = maxi(0, int(f1["hp"]) - int(hit21["dmg"]) - int(hit12["counter"]))
	if int(f1["hp"]) <= 0:
		f1["alive"] = false
	if int(f2["hp"]) <= 0:
		f2["alive"] = false

	var events: Array = [{
		"type": "boxing_exchange",
		"f1": {"id": f1["id"], "action": a1, "dmg": hit12["dmg"], "talk": d1.get("talk", ""), "thought": d1.get("thought", "")},
		"f2": {"id": f2["id"], "action": a2, "dmg": hit21["dmg"], "talk": d2.get("talk", ""), "thought": d2.get("thought", "")},
	}]
	var done: bool = not bool(f1["alive"]) or not bool(f2["alive"])
	if done:
		state["winner"] = f1 if int(f1["hp"]) > int(f2["hp"]) else (f2 if int(f2["hp"]) > int(f1["hp"]) else null)
	var summary: String = "Раунд %d: %s [%s -%d] vs %s [%s -%d]" % [
		int(state["round"]), str(f1["name"]), str(BOXING_ACTIONS[a1]["name"]), int(hit12["dmg"]),
		str(f2["name"]), str(BOXING_ACTIONS[a2]["name"]), int(hit21["dmg"])
	]
	return {"events": events, "summary": summary, "done": done}


static func _boxing_hit(atk: Dictionary, def: Dictionary, atk_act: String, def_act: String) -> Dictionary:
	var base_dmg: int = int(BOXING_ACTIONS[atk_act]["dmg"])
	if base_dmg <= 0:
		return {"dmg": 0, "counter": 0}
	var mult: float = 1.35 if int(atk["rage"]) >= 35 else 1.0
	if int(atk["rage"]) >= 35:
		atk["rage"] = 0
	if def_act == "dodge" and (atk_act == "heavy" or atk_act == "uppercut"):
		return {"dmg": 0, "counter": 14}
	if def_act == "dodge" and atk_act == "jab":
		return {"dmg": int(round(float(base_dmg) * 0.5 * mult)), "counter": 0}
	if def_act == "block":
		var factor: float = 0.55 if (atk_act == "heavy" and int(def["stamina"]) < 25) else 0.28
		return {"dmg": int(round(float(base_dmg) * factor * mult)), "counter": 0}
	return {"dmg": int(round(float(base_dmg) * mult)), "counter": 0}


static func _resolve_war(state: Dictionary, decisions: Dictionary) -> Dictionary:
	var events: Array = []
	var grid: Array = state["grid"]
	for fv in state["fighters"]:
		var f: Dictionary = fv as Dictionary
		if not bool(f["alive"]):
			continue
		var owned: int = 0
		var mines: int = 0
		for tv in grid:
			var t: Dictionary = tv as Dictionary
			if str(t["owner"]) == str(f["id"]):
				owned += 1
				if str(t["type"]) == "mine":
					mines += 1
		f["gold"] = int(f["gold"]) + 2 + owned + mines * 3 + (3 if str(f["role"]) == "merchant" else 0)
		if int(f["fortified"]) > 0:
			f["fortified"] = int(f["fortified"]) - 1

	for fv in state["fighters"]:
		var f: Dictionary = fv as Dictionary
		if not bool(f["alive"]):
			continue
		var d: Dictionary = decisions.get(str(f["id"]), {})
		var msg: String = str(d.get("message", ""))
		if not msg.is_empty():
			(state["diplomacy"] as Array).append("%s: «%s»" % [str(f["name"]), msg])
		var act: String = str(d.get("action", "expand"))
		if act == "recruit" and int(f["gold"]) >= 6:
			f["gold"] = int(f["gold"]) - 6
			f["troops"] = int(f["troops"]) + 5
			events.append({"type": "war_recruit", "actor_id": f["id"], "talk": msg if not msg.is_empty() else d.get("talk", ""), "thought": d.get("thought", "")})
		elif act == "fortify" and int(f["gold"]) >= 4:
			f["gold"] = int(f["gold"]) - 4
			f["fortified"] = 2
			f["troops"] = int(f["troops"]) + 2
			events.append({"type": "war_fortify", "actor_id": f["id"], "talk": msg if not msg.is_empty() else d.get("talk", ""), "thought": d.get("thought", "")})
		elif act == "raid":
			var target: Dictionary = _find_target(state, f, str(d.get("target", "")))
			var cost: int = 0 if str(f["role"]) == "saboteur" else 3
			if not target.is_empty() and int(f["gold"]) >= cost:
				f["gold"] = int(f["gold"]) - cost
				var stolen: int = mini(int(target["gold"]), 5)
				target["gold"] = int(target["gold"]) - stolen
				f["gold"] = int(f["gold"]) + stolen
				target["troops"] = maxi(0, int(target["troops"]) - 2)
				events.append({"type": "war_raid", "actor_id": f["id"], "target_id": target["id"], "talk": msg if not msg.is_empty() else d.get("talk", ""), "thought": d.get("thought", "")})
		elif act == "attack" and int(f["troops"]) >= 3:
			var target: Dictionary = _find_target(state, f, str(d.get("target", "")))
			if not target.is_empty():
				var ab: float = 1.25 if str(f["role"]) == "general" else 1.0
				var db: float = (1.25 if str(target["role"]) == "fortifier" else 1.0) * (1.3 if int(target["fortified"]) > 0 else 1.0)
				var power: float = float(3 + mini(8, int(float(int(f["troops"])) * 0.45))) * ab
				var dealt: int = maxi(2, int(round(power / db)))
				target["troops"] = maxi(0, int(target["troops"]) - dealt)
				f["troops"] = maxi(1, int(f["troops"]) - maxi(1, int(floor(float(dealt) * 0.35))))
				if int(target["troops"]) <= 0:
					target["alive"] = false
					for tv in grid:
						if str((tv as Dictionary)["owner"]) == str(target["id"]):
							(tv as Dictionary)["owner"] = str(f["id"])
				events.append({"type": "war_attack", "actor_id": f["id"], "target_id": target["id"], "dealt": dealt, "talk": msg if not msg.is_empty() else d.get("talk", ""), "thought": d.get("thought", "")})
		else:
			var best_tile: Dictionary = {}
			var best_d: int = 999
			for tv in grid:
				var t: Dictionary = tv as Dictionary
				if str(t["owner"]).is_empty() and str(t["type"]) != "mountain":
					var dist: int = absi(int(t["x"]) - int(f["base_x"])) + absi(int(t["y"]) - int(f["base_y"])) - (2 if str(t["type"]) == "mine" else 0)
					if dist < best_d:
						best_d = dist
						best_tile = t
			if not best_tile.is_empty():
				best_tile["owner"] = str(f["id"])
				f["troops"] = maxi(2, int(f["troops"]) - 1)
				events.append({"type": "war_expand", "actor_id": f["id"], "x": best_tile["x"], "y": best_tile["y"], "talk": msg if not msg.is_empty() else d.get("talk", ""), "thought": d.get("thought", "")})

	var surv: Array = []
	var parts: Array = []
	for fv in state["fighters"]:
		var f: Dictionary = fv as Dictionary
		var cnt: int = 0
		for tv in grid:
			if str((tv as Dictionary)["owner"]) == str(f["id"]):
				cnt += 1
		f["sectors"] = cnt
		if int(f["troops"]) <= 0:
			f["alive"] = false
		f["hp"] = int(f["troops"]) if bool(f["alive"]) else 0
		f["max_hp"] = maxi(20, int(f["troops"]))
		if bool(f["alive"]):
			surv.append(f)
		parts.append("%s(%s)" % [str(f["name"]), "%dв/%dс" % [int(f["troops"]), cnt] if bool(f["alive"]) else "пал"])

	var done: bool = surv.size() <= 1
	if done:
		state["winner"] = surv[0] if surv.size() == 1 else null
	return {"events": events, "summary": "Ход %d: %s" % [int(state["round"]), ", ".join(parts)], "done": done}


static func get_active_buckshot_fighter(state: Dictionary) -> Dictionary:
	var fighters: Array = state["fighters"]
	var n: int = fighters.size()
	for k in range(n):
		var idx: int = (int(state["turn_idx"]) + k) % n
		var f: Dictionary = fighters[idx]
		if bool(f["alive"]):
			state["turn_idx"] = idx
			return f
	return {}


static func _resolve_buckshot(state: Dictionary, me: Dictionary, d: Dictionary) -> Dictionary:
	var events: Array = []
	var keep_turn: bool = false
	var summary: String = ""
	var act: String = str(d.get("action", "shoot_enemy"))
	var items: Array = me["items"]

	if act == "use_item" and items.size() > 0:
		var req_item: String = str(d.get("item", ""))
		var item: String = req_item if items.has(req_item) else str(items[0])
		items.erase(item)
		keep_turn = true
		var mag: Array = state["magazine"]
		if item == "magnifier":
			me["known_shell"] = str(mag[0]) if mag.size() > 0 else ""
			summary = "%s глянул в патронник Лупой." % str(me["name"])
		elif item == "medkit":
			me["hp"] = mini(int(me["max_hp"]), int(me["hp"]) + 1)
			summary = "%s использовал Аптечку (+1 HP)." % str(me["name"])
		elif item == "saw":
			state["sawed_off"] = true
			summary = "%s спилил ствол (урон ×2)!" % str(me["name"])
		elif item == "beer":
			var ej: String = str(mag.pop_front()) if mag.size() > 0 else "blank"
			me["known_shell"] = ""
			summary = "%s выпил Пиво — вылетел %s!" % [str(me["name"]), "БОЕВОЙ" if ej == "live" else "ХОЛОСТОЙ"]
		elif item == "cuffs":
			var t: Dictionary = _find_target(state, me, str(d.get("target", "")))
			if not t.is_empty():
				t["cuffed"] = true
				summary = "%s надел Наручники на %s!" % [str(me["name"]), str(t["name"])]
		events.append({"type": "buckshot_item", "actor_id": me["id"], "item": item, "talk": d.get("talk", ""), "thought": d.get("thought", "")})
	else:
		var mag: Array = state["magazine"]
		var shell: String = str(mag.pop_front()) if mag.size() > 0 else "blank"
		me["known_shell"] = ""
		var dmg: int = 2 if bool(state["sawed_off"]) else 1
		state["sawed_off"] = false
		var shoot_self: bool = (act == "shoot_self")
		var target: Dictionary = me if shoot_self else _find_target(state, me, str(d.get("target", "")))
		if target.is_empty():
			target = me
		if shell == "live":
			target["hp"] = maxi(0, int(target["hp"]) - dmg)
			if int(target["hp"]) <= 0:
				target["alive"] = false
			summary = "💥 БАБАХ! %s → %s: БОЕВОЙ (-%d HP)!" % [str(me["name"]), "СЕБЯ" if shoot_self else str(target["name"]), dmg]
		else:
			if shoot_self:
				keep_turn = true
			summary = "💨 ЩЁЛК! %s → %s: ХОЛОСТОЙ%s" % [str(me["name"]), "СЕБЯ" if shoot_self else str(target["name"]), " (доп. ход!)" if shoot_self else "."]
		events.append({"type": "buckshot_shot", "actor_id": me["id"], "target_id": target["id"], "shell": shell, "dmg": dmg if shell == "live" else 0, "talk": d.get("talk", ""), "thought": d.get("thought", "")})

	if (state["magazine"] as Array).is_empty():
		state["magazine"] = _gen_magazine()
		_deal_buckshot_items(state["fighters"])
		for fv in state["fighters"]:
			(fv as Dictionary)["known_shell"] = ""

	if not keep_turn:
		var fighters: Array = state["fighters"]
		var n: int = fighters.size()
		for step in range(1, n + 1):
			var next_idx: int = (int(state["turn_idx"]) + step) % n
			var cand: Dictionary = fighters[next_idx]
			if not bool(cand["alive"]):
				continue
			if bool(cand["cuffed"]):
				cand["cuffed"] = false
				continue
			state["turn_idx"] = next_idx
			break

	var surv: Array = []
	for fv in state["fighters"]:
		if bool((fv as Dictionary)["alive"]):
			surv.append(fv)
	var done: bool = surv.size() <= 1
	if done:
		state["winner"] = surv[0] if surv.size() == 1 else null
	return {"events": events, "summary": summary, "done": done}


static func _resolve_mafia(state: Dictionary, decisions: Dictionary) -> Dictionary:
	var events: Array = []
	var is_night: bool = str(state["phase"]) == "night"
	var summary: String = ""

	if not is_night:
		var tally: Dictionary = {}
		for fv in state["fighters"]:
			var f: Dictionary = fv as Dictionary
			if not bool(f["alive"]):
				continue
			var d: Dictionary = decisions.get(str(f["id"]), {})
			var talk: String = str(d.get("talk", ""))
			if not talk.is_empty():
				(state["chat"] as Array).append("%s: «%s»" % [str(f["name"]), talk])
			var voted: String = ""
			if str(d.get("action", "")) == "vote":
				var t: Dictionary = _find_target(state, f, str(d.get("target", "")))
				if not t.is_empty():
					voted = str(t["id"])
					tally[voted] = int(tally.get(voted, 0)) + 1
			events.append({"type": "mafia_speech", "actor_id": f["id"], "voted": voted, "talk": talk, "thought": d.get("thought", "")})

		var max_v: int = 0
		var ej_id: String = ""
		var tie: bool = false
		for k in tally.keys():
			var v: int = int(tally[k])
			if v > max_v:
				max_v = v
				ej_id = str(k)
				tie = false
			elif v == max_v:
				tie = true
		if not ej_id.is_empty() and not tie and max_v >= 2:
			for fv in state["fighters"]:
				var f: Dictionary = fv as Dictionary
				if str(f["id"]) == ej_id:
					f["alive"] = false
					f["hp"] = 0
					events.append({"type": "mafia_eject", "target_id": ej_id})
					summary = "День %d: изгнан %s (роль: %s, голосов: %d)." % [int(state["round"]), str(f["name"]), str(f["role"]).to_upper(), max_v]
					break
		else:
			summary = "День %d: голоса разделились, никто не изгнан." % int(state["round"])
		state["phase"] = "night"
	else:
		var kill_t: Dictionary = {}
		var heal_t: Dictionary = {}
		for fv in state["fighters"]:
			var f: Dictionary = fv as Dictionary
			if not bool(f["alive"]):
				continue
			var d: Dictionary = decisions.get(str(f["id"]), {})
			var role: String = str(f["role"])
			if role == "mafia":
				kill_t = _find_target(state, f, str(d.get("target", "")))
			elif role == "doctor":
				heal_t = _find_target(state, f, str(d.get("target", "")))
			elif role == "detective":
				var chk_t: Dictionary = _find_target(state, f, str(d.get("target", "")))
				if not chk_t.is_empty():
					(f["checked"] as Array).append("%s=%s" % [str(chk_t["name"]), "МАФИЯ!" if str(chk_t["role"]) == "mafia" else "мирный"])
		if not kill_t.is_empty() and (heal_t.is_empty() or str(heal_t["id"]) != str(kill_t["id"])):
			kill_t["alive"] = false
			kill_t["hp"] = 0
			events.append({"type": "mafia_kill", "target_id": kill_t["id"]})
			summary = "Ночь %d: выбыл %s!" % [int(state["round"]), str(kill_t["name"])]
		elif not kill_t.is_empty():
			events.append({"type": "mafia_saved", "target_id": kill_t["id"]})
			summary = "Ночь %d: Медик спас %s!" % [int(state["round"]), str(kill_t["name"])]
		else:
			summary = "Ночь %d: прошла спокойно." % int(state["round"])
		state["phase"] = "day"

	var mafias: Array = []
	var towns: Array = []
	for fv in state["fighters"]:
		var f: Dictionary = fv as Dictionary
		if bool(f["alive"]):
			if str(f["role"]) == "mafia":
				mafias.append(f)
			else:
				towns.append(f)
	var done: bool = false
	if mafias.is_empty():
		done = true
		state["winning_team"] = "town"
		state["winner"] = towns[0] if towns.size() > 0 else null
	elif mafias.size() >= towns.size():
		done = true
		state["winning_team"] = "mafia"
		state["winner"] = mafias[0]
	return {"events": events, "summary": summary, "done": done}


static func _resolve_royale(state: Dictionary, decisions: Dictionary) -> Dictionary:
	var events: Array = []
	for fv in state["fighters"]:
		var f: Dictionary = fv as Dictionary
		if not bool(f["alive"]):
			continue
		f["cover"] = false
		var d: Dictionary = decisions.get(str(f["id"]), {})
		var act: String = str(d.get("action", "move_center"))
		if act == "cover":
			f["cover"] = true
			events.append({"type": "royale_info", "actor_id": f["id"], "talk": d.get("talk", ""), "thought": d.get("thought", "")})
		elif act == "move_center":
			var step: float = 2.4 if str(f["role"]) == "scout" else 1.7
			var v := Vector2(float(f["x"]), float(f["z"]))
			var dist: float = maxf(0.01, v.length())
			var fac: float = maxf(0.0, (dist - step) / dist)
			f["x"] = snappedf(v.x * fac + randf_range(-0.3, 0.3), 0.1)
			f["z"] = snappedf(v.y * fac + randf_range(-0.3, 0.3), 0.1)
			events.append({"type": "royale_info", "actor_id": f["id"], "talk": d.get("talk", ""), "thought": d.get("thought", "")})
		elif act == "loot":
			var r: float = randf()
			if r < 0.4:
				f["weapon_dmg"] = mini(42, int(f["weapon_dmg"]) + 7)
			elif r < 0.75:
				f["armor"] = mini(60, int(f["armor"]) + 18)
			else:
				f["medkits"] = int(f["medkits"]) + 1
			events.append({"type": "royale_loot", "actor_id": f["id"], "talk": d.get("talk", ""), "thought": d.get("thought", "")})
		elif act == "heal" and int(f["medkits"]) > 0:
			f["medkits"] = int(f["medkits"]) - 1
			f["hp"] = mini(100, int(f["hp"]) + (45 if str(f["role"]) == "medic" else 30))
			events.append({"type": "royale_heal", "actor_id": f["id"], "talk": d.get("talk", ""), "thought": d.get("thought", "")})
		elif act == "ambush":
			f["ambush"] = true
			events.append({"type": "royale_info", "actor_id": f["id"], "talk": d.get("talk", ""), "thought": d.get("thought", "")})

	for fv in state["fighters"]:
		var f: Dictionary = fv as Dictionary
		if not bool(f["alive"]):
			continue
		var d: Dictionary = decisions.get(str(f["id"]), {})
		if str(d.get("action", "")) != "shoot":
			continue
		var t: Dictionary = _find_target(state, f, str(d.get("target", "")))
		if t.is_empty():
			continue
		var raw_dmg: int = int(f["weapon_dmg"]) + (12 if bool(f["ambush"]) else 0) + randi_range(0, 5)
		f["ambush"] = false
		if bool(t["cover"]):
			raw_dmg = int(round(float(raw_dmg) * 0.45))
		var abs_dmg: int = mini(int(t["armor"]), int(round(float(raw_dmg) * 0.45)))
		t["armor"] = int(t["armor"]) - abs_dmg
		var hp_loss: int = maxi(4, raw_dmg - abs_dmg)
		t["hp"] = maxi(0, int(t["hp"]) - hp_loss)
		if int(t["hp"]) <= 0:
			t["alive"] = false
		events.append({"type": "royale_shoot", "actor_id": f["id"], "target_id": t["id"], "dmg": hp_loss, "talk": d.get("talk", ""), "thought": d.get("thought", "")})

	state["zone_radius"] = maxf(1.5, snappedf(float(state["zone_radius"]) - 0.65, 0.05))
	var surv: Array = []
	for fv in state["fighters"]:
		var f: Dictionary = fv as Dictionary
		if not bool(f["alive"]):
			continue
		if Vector2(float(f["x"]), float(f["z"])).length() > float(state["zone_radius"]):
			f["hp"] = maxi(0, int(f["hp"]) - 18)
			if int(f["hp"]) <= 0:
				f["alive"] = false
		if bool(f["alive"]):
			surv.append(f)

	var done: bool = surv.size() <= 1
	if done:
		state["winner"] = surv[0] if surv.size() == 1 else null
	return {"events": events, "summary": "Ход %d (Зона %.1fм): живы %d/%d" % [int(state["round"]), float(state["zone_radius"]), surv.size(), (state["fighters"] as Array).size()], "done": done}


static func decide_timeout_winner(state: Dictionary) -> Variant:
	var best: Variant = null
	var best_score: int = -1
	for fv in state["fighters"]:
		var f: Dictionary = fv as Dictionary
		if not bool(f["alive"]):
			continue
		var sc: int = int(f.get("hp", 0)) + int(f.get("armor", 0)) + int(f.get("sectors", 0)) * 5
		if sc > best_score:
			best_score = sc
			best = f
	return best
