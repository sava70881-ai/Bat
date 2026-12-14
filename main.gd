extends Node

const SAVE_PATH: String = "user://ai_battleground_v1.json"
const SAVE_BAK: String = "user://ai_battleground_v1.bak"
const COLORS: Array = ["#ef4444", "#38bdf8", "#f59e0b", "#22c55e", "#ec4899", "#a3e635", "#fb923c", "#14b8a6"]
const SPEEDS: Array = [0.5, 1.0, 2.0, 3.0]

var arena: Arena3D
var llm: LLMClient
var ui_layer: CanvasLayer

var app_state: Dictionary = {}
var match_state: Dictionary = {}
var personas: Dictionary = {}
var memories: Dictionary = {}
var running: bool = false
var paused: bool = false
var step_requested: bool = false
var elapsed_sec: float = 0.0
var _run_token: int = 0

# Touch orbit state
var _dragging: bool = false
var _last_touch: Vector2 = Vector2.ZERO

# HUD Nodes
var game_btns: Dictionary = {}
var lbl_phase: Label
var lbl_meta: Label
var fighter_strip: HBoxContainer
var log_box: RichTextLabel
var btn_start: Button
var btn_pause: Button
var btn_step: Button
var btn_speed: Button

# Modals
var modal_roster: PanelContainer
var roster_vbox: VBoxContainer
var opt_role_mode: OptionButton
var modal_api: PanelContainer
var inp_api_key: LineEdit
var opt_provider: OptionButton
var inp_custom_url: LineEdit
var lbl_api_status: Label
var chk_fallback_router: CheckBox
var spin_max_turns: SpinBox
var spin_time_limit: SpinBox
var spin_turn_delay: SpinBox
var spin_req_delay: SpinBox
var chk_auto_play: CheckBox
var chk_show_thoughts: CheckBox
var chk_reduced_shake: CheckBox


func _ready() -> void:
	_load_state()
	arena = Arena3D.new()
	add_child(arena)
	arena.show_thoughts = bool(app_state["config"]["show_thoughts"])
	arena.reduced_shake = bool(app_state["config"]["reduced_shake"])

	llm = LLMClient.new()
	add_child(llm)

	_build_ui()
	_sync_game_tabs()
	_preview_current_game()


func _process(delta: float) -> void:
	if running and not paused:
		elapsed_sec += delta
		_update_meta_label()


func _unhandled_input(event: InputEvent) -> void:
	if modal_roster.visible or modal_api.visible:
		return
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		_dragging = st.pressed
		_last_touch = st.position
	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		arena.orbit_drag(sd.relative)
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_dragging = mb.pressed
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			arena.zoom_delta(-0.8)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			arena.zoom_delta(0.8)
	elif event is InputEventMouseMotion and _dragging:
		arena.orbit_drag((event as InputEventMouseMotion).relative)


# ============================================================
# STATE & ATOMIC SAVE
# ============================================================
func _default_state() -> Dictionary:
	return {
		"schema": 1,
		"game": "boxing",
		"api": {
			"provider": "openrouter",
			"base_url": "https://openrouter.ai/api/v1/chat/completions",
			"api_key": "",
			"use_fallback_router": true,
			"request_delay_ms": 1800,
			"timeout_sec": 25.0,
		},
		"config": {
			"speed": 1.0,
			"turn_delay": 1.6,
			"max_turns": 14,
			"time_limit": 0,
			"role_mode": "random",
			"auto_play": true,
			"show_thoughts": true,
			"reduced_shake": false,
		},
		"live_models": [],
		"roster": [
			{"id": "p1", "name": "Боец 1", "color": COLORS[0], "brain": "llm", "model": "openrouter/free", "custom_key": "", "persona_mode": "ai_self", "prompt": "", "role": "auto", "wins": 0},
			{"id": "p2", "name": "Боец 2", "color": COLORS[1], "brain": "llm", "model": "openrouter/free", "custom_key": "", "persona_mode": "ai_self", "prompt": "", "role": "auto", "wins": 0},
			{"id": "p3", "name": "Боец 3", "color": COLORS[2], "brain": "llm", "model": "openrouter/free", "custom_key": "", "persona_mode": "ai_self", "prompt": "", "role": "auto", "wins": 0},
			{"id": "p4", "name": "Боец 4", "color": COLORS[3], "brain": "llm", "model": "openrouter/free", "custom_key": "", "persona_mode": "ai_self", "prompt": "", "role": "auto", "wins": 0},
		],
	}


func _load_state() -> void:
	var base: Dictionary = _default_state()
	var path: String = SAVE_PATH if FileAccess.file_exists(SAVE_PATH) else (SAVE_BAK if FileAccess.file_exists(SAVE_BAK) else "")
	if not path.is_empty():
		var f := FileAccess.open(path, FileAccess.READ)
		if f != null:
			var parsed: Variant = JSON.parse_string(f.get_as_text())
			f.close()
			if parsed is Dictionary:
				var pd: Dictionary = parsed as Dictionary
				base["game"] = str(pd.get("game", base["game"]))
				if pd.get("api") is Dictionary:
					for k in (pd["api"] as Dictionary).keys():
						(base["api"] as Dictionary)[k] = (pd["api"] as Dictionary)[k]
				if pd.get("config") is Dictionary:
					for k in (pd["config"] as Dictionary).keys():
						(base["config"] as Dictionary)[k] = (pd["config"] as Dictionary)[k]
				if pd.get("live_models") is Array:
					base["live_models"] = pd["live_models"]
				if pd.get("roster") is Array and (pd["roster"] as Array).size() >= 2:
					base["roster"] = pd["roster"]
	app_state = base


func _save_state() -> void:
	var txt: String = JSON.stringify(app_state)
	if FileAccess.file_exists(SAVE_PATH):
		var old_f := FileAccess.open(SAVE_PATH, FileAccess.READ)
		if old_f != null:
			var old_txt: String = old_f.get_as_text()
			old_f.close()
			var bak_f := FileAccess.open(SAVE_BAK, FileAccess.WRITE)
			if bak_f != null:
				bak_f.store_string(old_txt)
				bak_f.close()
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(txt)
		f.close()


# ============================================================
# RESPONSIVE MOBILE NATIVE UI
# ============================================================
func _panel_style(bg: Color, border: Color = Color(0.22, 0.26, 0.34), radius: int = 10) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	return sb


func _make_btn(text: String, bg: Color = Color(0.14, 0.17, 0.22), fg: Color = Color(0.95, 0.96, 0.98), min_h: int = 48) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(56, min_h)
	b.add_theme_font_size_override("font_size", 18)
	b.add_theme_color_override("font_color", fg)
	b.add_theme_stylebox_override("normal", _panel_style(bg, bg.lightened(0.22), 8))
	b.add_theme_stylebox_override("pressed", _panel_style(bg.darkened(0.18), Color(0.96, 0.62, 0.08), 8))
	b.add_theme_stylebox_override("hover", _panel_style(bg.lightened(0.08), bg.lightened(0.32), 8))
	return b


func _build_ui() -> void:
	ui_layer = CanvasLayer.new()
	add_child(ui_layer)

	var root_ctrl := Control.new()
	root_ctrl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root_ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_layer.add_child(root_ctrl)

	var safe_top: int = 24
	var safe_rect: Rect2i = DisplayServer.get_display_safe_area()
	if safe_rect.position.y > 0:
		safe_top = maxi(24, int(safe_rect.position.y * 0.5))

	# TOP HUD
	var top_box := VBoxContainer.new()
	top_box.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	top_box.offset_top = safe_top
	top_box.offset_left = 10
	top_box.offset_right = -10
	top_box.add_theme_constant_override("separation", 6)
	top_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_ctrl.add_child(top_box)

	# Row 1: Game Selector + Roster + API Settings
	var row1 := HBoxContainer.new()
	row1.add_theme_constant_override("separation", 6)
	top_box.add_child(row1)

	var scroll_tabs := ScrollContainer.new()
	scroll_tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll_tabs.custom_minimum_size = Vector2(0, 52)
	scroll_tabs.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	row1.add_child(scroll_tabs)

	var tabs_hb := HBoxContainer.new()
	tabs_hb.add_theme_constant_override("separation", 6)
	scroll_tabs.add_child(tabs_hb)

	var tab_defs: Array = [
		["boxing", "Бокс"],
		["war", "Война"],
		["buckshot", "Дробовик"],
		["mafia", "Мафия"],
		["royale", "Битва"],
	]
	for td in tab_defs:
		var gid: String = str(td[0])
		var tb := _make_btn(str(td[1]), Color(0.13, 0.16, 0.22), Color.WHITE, 46)
		tb.pressed.connect(_on_select_game.bind(gid))
		tabs_hb.add_child(tb)
		game_btns[gid] = tb

	var btn_roster := _make_btn("Игроки", Color(0.16, 0.20, 0.28), Color.WHITE, 46)
	btn_roster.pressed.connect(_open_roster_modal)
	row1.add_child(btn_roster)

	var btn_api := _make_btn("API / ⚙", Color(0.92, 0.58, 0.08), Color(0.08, 0.09, 0.12), 46)
	btn_api.pressed.connect(_open_api_modal)
	row1.add_child(btn_api)

	# Row 2: Status strip
	var st_panel := PanelContainer.new()
	st_panel.add_theme_stylebox_override("panel", _panel_style(Color(0.08, 0.095, 0.13, 0.85), Color(0.22, 0.27, 0.35), 8))
	st_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_box.add_child(st_panel)

	var st_hb := HBoxContainer.new()
	st_hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	st_panel.add_child(st_hb)

	lbl_phase = Label.new()
	lbl_phase.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl_phase.add_theme_font_size_override("font_size", 16)
	lbl_phase.add_theme_color_override("font_color", Color(0.98, 0.72, 0.22))
	lbl_phase.text = "Нажми «API / ⚙» чтобы вписать свой ключ OpenRouter/Groq!"
	lbl_phase.clip_text = true
	st_hb.add_child(lbl_phase)

	lbl_meta = Label.new()
	lbl_meta.add_theme_font_size_override("font_size", 16)
	lbl_meta.add_theme_color_override("font_color", Color(0.72, 0.78, 0.86))
	lbl_meta.text = "Ход 0/14 | 00:00"
	st_hb.add_child(lbl_meta)

	# Row 3: Fighter status chips
	var strip_scroll := ScrollContainer.new()
	strip_scroll.custom_minimum_size = Vector2(0, 62)
	strip_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	top_box.add_child(strip_scroll)

	fighter_strip = HBoxContainer.new()
	fighter_strip.add_theme_constant_override("separation", 6)
	strip_scroll.add_child(fighter_strip)

	# BOTTOM HUD: Battle Log + Controls
	var bot_box := VBoxContainer.new()
	bot_box.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	bot_box.offset_left = 10
	bot_box.offset_right = -10
	bot_box.offset_bottom = -20
	bot_box.offset_top = -220
	bot_box.add_theme_constant_override("separation", 6)
	root_ctrl.add_child(bot_box)

	var log_panel := PanelContainer.new()
	log_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	log_panel.add_theme_stylebox_override("panel", _panel_style(Color(0.07, 0.085, 0.115, 0.88), Color(0.22, 0.27, 0.35), 10))
	bot_box.add_child(log_panel)

	log_box = RichTextLabel.new()
	log_box.bbcode_enabled = true
	log_box.scroll_following = true
	log_box.add_theme_font_size_override("normal_font_size", 16)
	log_box.text = "[color=#38bdf8]Godot 4 Native 3D Engine готов.[/color] Впиши API-ключ в [b]API / ⚙[/b], выбери модели в [b]Игроки[/b] и жми [b]Старт[/b]."
	log_panel.add_child(log_box)

	var ctrl_hb := HBoxContainer.new()
	ctrl_hb.add_theme_constant_override("separation", 6)
	bot_box.add_child(ctrl_hb)

	btn_start = _make_btn("▶ Старт матча", Color(0.86, 0.20, 0.22), Color.WHITE, 54)
	btn_start.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_start.pressed.connect(_on_start_stop)
	ctrl_hb.add_child(btn_start)

	btn_pause = _make_btn("⏸", Color(0.16, 0.20, 0.28), Color.WHITE, 54)
	btn_pause.pressed.connect(_on_pause)
	ctrl_hb.add_child(btn_pause)

	btn_step = _make_btn("⏭", Color(0.16, 0.20, 0.28), Color.WHITE, 54)
	btn_step.pressed.connect(_on_step)
	ctrl_hb.add_child(btn_step)

	btn_speed = _make_btn("1.0x", Color(0.16, 0.20, 0.28), Color.WHITE, 54)
	btn_speed.pressed.connect(_on_cycle_speed)
	ctrl_hb.add_child(btn_speed)

	_build_roster_modal(root_ctrl)
	_build_api_modal(root_ctrl)


func _build_roster_modal(parent: Control) -> void:
	modal_roster = PanelContainer.new()
	modal_roster.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	modal_roster.offset_left = 14
	modal_roster.offset_right = -14
	modal_roster.offset_top = 48
	modal_roster.offset_bottom = -28
	modal_roster.add_theme_stylebox_override("panel", _panel_style(Color(0.09, 0.11, 0.15, 0.98), Color(0.95, 0.62, 0.10), 14))
	modal_roster.visible = false
	parent.add_child(modal_roster)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	modal_roster.add_child(vb)

	var head := HBoxContainer.new()
	vb.add_child(head)
	var title := Label.new()
	title.text = "Игроки, Модели, API и Роли"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 21)
	head.add_child(title)
	var btn_close := _make_btn("Закрыть", Color(0.24, 0.28, 0.36), Color.WHITE, 44)
	btn_close.pressed.connect(func() -> void: modal_roster.visible = false)
	head.add_child(btn_close)

	var top_bar := HBoxContainer.new()
	top_bar.add_theme_constant_override("separation", 8)
	vb.add_child(top_bar)

	opt_role_mode = OptionButton.new()
	opt_role_mode.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	opt_role_mode.custom_minimum_size = Vector2(0, 46)
	opt_role_mode.add_theme_font_size_override("font_size", 17)
	opt_role_mode.add_item("Роли: Случайные", 0)
	opt_role_mode.add_item("Роли: Вручную", 1)
	opt_role_mode.item_selected.connect(func(idx: int) -> void:
		app_state["config"]["role_mode"] = "manual" if idx == 1 else "random"
		_save_state()
		_rebuild_roster_cards()
	)
	top_bar.add_child(opt_role_mode)

	var btn_add := _make_btn("+ Добавить ИИ", Color(0.92, 0.58, 0.08), Color(0.08, 0.09, 0.12), 46)
	btn_add.pressed.connect(_on_add_fighter)
	top_bar.add_child(btn_add)

	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(sc)

	roster_vbox = VBoxContainer.new()
	roster_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	roster_vbox.add_theme_constant_override("separation", 10)
	sc.add_child(roster_vbox)


func _build_api_modal(parent: Control) -> void:
	modal_api = PanelContainer.new()
	modal_api.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	modal_api.offset_left = 14
	modal_api.offset_right = -14
	modal_api.offset_top = 48
	modal_api.offset_bottom = -28
	modal_api.add_theme_stylebox_override("panel", _panel_style(Color(0.09, 0.11, 0.15, 0.98), Color(0.22, 0.72, 0.96), 14))
	modal_api.visible = false
	parent.add_child(modal_api)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	modal_api.add_child(vb)

	var head := HBoxContainer.new()
	vb.add_child(head)
	var title := Label.new()
	title.text = "Настройки API и Матча"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 21)
	head.add_child(title)
	var btn_close := _make_btn("Сохранить", Color(0.18, 0.65, 0.34), Color.WHITE, 44)
	btn_close.pressed.connect(func() -> void:
		_read_api_modal()
		modal_api.visible = false
	)
	head.add_child(btn_close)

	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(sc)

	var form := VBoxContainer.new()
	form.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	form.add_theme_constant_override("separation", 10)
	sc.add_child(form)

	opt_provider = OptionButton.new()
	opt_provider.custom_minimum_size = Vector2(0, 46)
	opt_provider.add_theme_font_size_override("font_size", 18)
	opt_provider.add_item("OpenRouter (openrouter.ai)", 0)
	opt_provider.add_item("Groq (api.groq.com)", 1)
	opt_provider.add_item("Свой OpenAI-совместимый URL", 2)
	form.add_child(_labeled("Провайдер API:", opt_provider))

	inp_custom_url = LineEdit.new()
	inp_custom_url.placeholder_text = "https://.../v1/chat/completions"
	inp_custom_url.custom_minimum_size = Vector2(0, 46)
	inp_custom_url.add_theme_font_size_override("font_size", 17)
	form.add_child(_labeled("Custom URL (если выбран Свой):", inp_custom_url))

	inp_api_key = LineEdit.new()
	inp_api_key.placeholder_text = "Вставь свой ключ (sk-or-v1-... или gsk_...)"
	inp_api_key.custom_minimum_size = Vector2(0, 50)
	inp_api_key.add_theme_font_size_override("font_size", 18)
	form.add_child(_labeled("Общий API-ключ (редактируется напрямую):", inp_api_key))

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 8)
	form.add_child(btn_row)

	var btn_check := _make_btn("Проверить ключ", Color(0.92, 0.58, 0.08), Color(0.08, 0.09, 0.12), 48)
	btn_check.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_check.pressed.connect(_on_check_api_key)
	btn_row.add_child(btn_check)

	var btn_fetch := _make_btn("Загрузить модели с API", Color(0.18, 0.48, 0.78), Color.WHITE, 48)
	btn_fetch.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_fetch.pressed.connect(_on_fetch_models)
	btn_row.add_child(btn_fetch)

	lbl_api_status = Label.new()
	lbl_api_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl_api_status.add_theme_font_size_override("font_size", 16)
	lbl_api_status.add_theme_color_override("font_color", Color(0.45, 0.85, 1.0))
	lbl_api_status.text = "Вставь свой API-ключ и нажми «Проверить ключ»."
	form.add_child(lbl_api_status)

	chk_fallback_router = CheckBox.new()
	chk_fallback_router.text = "Авто-резерв openrouter/free (при 429)"
	chk_fallback_router.add_theme_font_size_override("font_size", 17)
	form.add_child(chk_fallback_router)

	spin_max_turns = _make_spin(4, 60, 1, 14)
	form.add_child(_labeled("Макс. количество ходов:", spin_max_turns))

	spin_time_limit = _make_spin(0, 1800, 10, 0)
	form.add_child(_labeled("Лимит времени матча (сек, 0 = без лимита):", spin_time_limit))

	spin_turn_delay = _make_spin(0.3, 10.0, 0.2, 1.6)
	form.add_child(_labeled("Пауза между ходами (сек):", spin_turn_delay))

	spin_req_delay = _make_spin(400, 8000, 200, 1800)
	form.add_child(_labeled("Пауза между API-запросами (мс):", spin_req_delay))

	chk_auto_play = CheckBox.new()
	chk_auto_play.text = "Автобой (выключи для пошагового режима)"
	chk_auto_play.add_theme_font_size_override("font_size", 17)
	form.add_child(chk_auto_play)

	chk_show_thoughts = CheckBox.new()
	chk_show_thoughts.text = "Показывать скрытые мысли ИИ в 3D"
	chk_show_thoughts.add_theme_font_size_override("font_size", 17)
	form.add_child(chk_show_thoughts)

	chk_reduced_shake = CheckBox.new()
	chk_reduced_shake.text = "Уменьшить тряску камеры"
	chk_reduced_shake.add_theme_font_size_override("font_size", 17)
	form.add_child(chk_reduced_shake)


func _labeled(title: String, ctrl: Control) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)
	var l := Label.new()
	l.text = title
	l.add_theme_font_size_override("font_size", 15)
	l.add_theme_color_override("font_color", Color(0.68, 0.74, 0.82))
	box.add_child(l)
	box.add_child(ctrl)
	return box


func _make_spin(mn: float, mx: float, st: float, val: float) -> SpinBox:
	var sp := SpinBox.new()
	sp.min_value = mn
	sp.max_value = mx
	sp.step = st
	sp.value = val
	sp.custom_minimum_size = Vector2(0, 44)
	return sp


# ============================================================
# UI ACTIONS & MODALS
# ============================================================
func _sync_game_tabs() -> void:
	var cur: String = str(app_state["game"])
	for gid in game_btns.keys():
		var b: Button = game_btns[gid]
		if gid == cur:
			b.add_theme_stylebox_override("normal", _panel_style(Color(0.95, 0.62, 0.08), Color(1.0, 0.8, 0.3), 8))
			b.add_theme_color_override("font_color", Color(0.08, 0.09, 0.12))
		else:
			b.add_theme_stylebox_override("normal", _panel_style(Color(0.13, 0.16, 0.22), Color(0.24, 0.28, 0.36), 8))
			b.add_theme_color_override("font_color", Color(0.92, 0.94, 0.98))
	btn_speed.text = "%.1fx" % float(app_state["config"]["speed"])


func _on_select_game(gid: String) -> void:
	if running:
		_stop_match()
	app_state["game"] = gid
	app_state["config"]["max_turns"] = int(GameLogic.GAME_DEFS[gid]["default_turns"])
	_save_state()
	_sync_game_tabs()
	_preview_current_game()


func _preview_current_game() -> void:
	var gid: String = str(app_state["game"])
	var def: Dictionary = GameLogic.GAME_DEFS[gid]
	var preview_roster: Array = (app_state["roster"] as Array).duplicate(true)
	while preview_roster.size() < int(def["min_players"]):
		var idx: int = preview_roster.size()
		preview_roster.append({
			"id": "tmp_%d" % idx, "name": "Боец %d" % (idx + 1),
			"color": COLORS[idx % COLORS.size()], "brain": "llm", "model": "openrouter/free",
			"persona_mode": "ai_self", "prompt": "", "role": "auto"
		})
	var preview: Dictionary = GameLogic.create_match(gid, preview_roster, str(app_state["config"]["role_mode"]))
	arena.build_arena(preview)
	_render_fighter_strip(preview)
	lbl_phase.text = "%s — %s" % [str(def["name"]), str(def["desc"])]
	_update_meta_label()


func _open_api_modal() -> void:
	var api: Dictionary = app_state["api"]
	var cfg: Dictionary = app_state["config"]
	var prov: String = str(api.get("provider", "openrouter"))
	opt_provider.select(0 if prov == "openrouter" else (1 if prov == "groq" else 2))
	inp_custom_url.text = str(api.get("base_url", ""))
	inp_api_key.text = str(api.get("api_key", ""))
	chk_fallback_router.button_pressed = bool(api.get("use_fallback_router", true))
	spin_max_turns.value = float(cfg.get("max_turns", 14))
	spin_time_limit.value = float(cfg.get("time_limit", 0))
	spin_turn_delay.value = float(cfg.get("turn_delay", 1.6))
	spin_req_delay.value = float(api.get("request_delay_ms", 1800))
	chk_auto_play.button_pressed = bool(cfg.get("auto_play", true))
	chk_show_thoughts.button_pressed = bool(cfg.get("show_thoughts", true))
	chk_reduced_shake.button_pressed = bool(cfg.get("reduced_shake", false))
	modal_api.visible = true


func _read_api_modal() -> void:
	var api: Dictionary = app_state["api"]
	var cfg: Dictionary = app_state["config"]
	var pidx: int = opt_provider.selected
	api["provider"] = "openrouter" if pidx == 0 else ("groq" if pidx == 1 else "custom")
	api["base_url"] = inp_custom_url.text.strip_edges()
	api["api_key"] = LLMClient.sanitize_key(inp_api_key.text)
	inp_api_key.text = str(api["api_key"])
	api["use_fallback_router"] = chk_fallback_router.button_pressed
	api["request_delay_ms"] = int(spin_req_delay.value)

	cfg["max_turns"] = int(spin_max_turns.value)
	cfg["time_limit"] = int(spin_time_limit.value)
	cfg["turn_delay"] = float(spin_turn_delay.value)
	cfg["auto_play"] = chk_auto_play.button_pressed
	cfg["show_thoughts"] = chk_show_thoughts.button_pressed
	cfg["reduced_shake"] = chk_reduced_shake.button_pressed

	arena.show_thoughts = bool(cfg["show_thoughts"])
	arena.reduced_shake = bool(cfg["reduced_shake"])
	_save_state()
	_update_meta_label()


func _on_check_api_key() -> void:
	_read_api_modal()
	lbl_api_status.text = "Проверяю ключ на сервере OpenRouter..."
	var res: Dictionary = await llm.check_openrouter_key(str(app_state["api"]["api_key"]))
	if not is_instance_valid(self):
		return
	if bool(res["ok"]):
		lbl_api_status.text = "✅ Ключ рабочий: %s (%s)" % [str(res["label"]), str(res["info"])]
	else:
		lbl_api_status.text = "❌ Ошибка: " + str(res["error"])


func _on_fetch_models() -> void:
	lbl_api_status.text = "Загружаю живой список :free моделей с OpenRouter..."
	var res: Dictionary = await llm.fetch_openrouter_models(true)
	if not is_instance_valid(self):
		return
	if bool(res["ok"]):
		app_state["live_models"] = res["models"]
		_save_state()
		lbl_api_status.text = "✅ Загружено %d реальных :free моделей! Они доступны в окне «Игроки»." % (res["models"] as Array).size()
	else:
		lbl_api_status.text = "❌ " + str(res["error"])


func _open_roster_modal() -> void:
	opt_role_mode.select(1 if str(app_state["config"]["role_mode"]) == "manual" else 0)
	_rebuild_roster_cards()
	modal_roster.visible = true


func _on_add_fighter() -> void:
	var roster: Array = app_state["roster"]
	if roster.size() >= 8:
		return
	var n: int = roster.size() + 1
	roster.append({
		"id": "p%d_%d" % [n, randi() % 999],
		"name": "Боец %d" % n,
		"color": COLORS[(n - 1) % COLORS.size()],
		"brain": "llm",
		"model": "openrouter/free",
		"custom_key": "",
		"persona_mode": "ai_self",
		"prompt": "",
		"role": "auto",
		"wins": 0,
	})
	_save_state()
	_rebuild_roster_cards()
	if not running:
		_preview_current_game()


func _rebuild_roster_cards() -> void:
	for c in roster_vbox.get_children():
		c.queue_free()
	var roster: Array = app_state["roster"]
	var def: Dictionary = GameLogic.GAME_DEFS[str(app_state["game"])]
	var show_roles: bool = bool(def["has_roles"]) and str(app_state["config"]["role_mode"]) == "manual"
	var live_models: Array = app_state["live_models"]

	for idx in range(roster.size()):
		var f: Dictionary = roster[idx]
		var card := PanelContainer.new()
		var col := Color.from_string(str(f["color"]), Color.ORANGE)
		card.add_theme_stylebox_override("panel", _panel_style(Color(0.13, 0.16, 0.21), col, 10))
		roster_vbox.add_child(card)

		var cv := VBoxContainer.new()
		cv.add_theme_constant_override("separation", 6)
		card.add_child(cv)

		# Header: Name + Wins + Delete
		var top_hb := HBoxContainer.new()
		top_hb.add_theme_constant_override("separation", 6)
		cv.add_child(top_hb)

		var name_ed := LineEdit.new()
		name_ed.text = str(f["name"])
		name_ed.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_ed.custom_minimum_size = Vector2(0, 44)
		name_ed.add_theme_font_size_override("font_size", 17)
		name_ed.text_changed.connect(func(t: String) -> void:
			f["name"] = t
			_save_state()
		)
		top_hb.add_child(name_ed)

		var wins_lbl := Label.new()
		wins_lbl.text = "🏆 %d" % int(f.get("wins", 0))
		wins_lbl.add_theme_font_size_override("font_size", 16)
		top_hb.add_child(wins_lbl)

		if roster.size() > 2:
			var del_btn := _make_btn("✕", Color(0.55, 0.16, 0.18), Color.WHITE, 42)
			del_btn.pressed.connect(func() -> void:
				roster.remove_at(idx)
				_save_state()
				_rebuild_roster_cards()
				if not running:
					_preview_current_game()
			)
			top_hb.add_child(del_btn)

		# Brain + Persona Mode
		var r2 := HBoxContainer.new()
		r2.add_theme_constant_override("separation", 6)
		cv.add_child(r2)

		var brain_opt := OptionButton.new()
		brain_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		brain_opt.custom_minimum_size = Vector2(0, 42)
		brain_opt.add_item("🌐 Реальный ИИ (API)", 0)
		brain_opt.add_item("⚡ Локальный бот", 1)
		brain_opt.select(1 if str(f["brain"]) == "bot" else 0)
		brain_opt.item_selected.connect(func(sel: int) -> void:
			f["brain"] = "bot" if sel == 1 else "llm"
			_save_state()
		)
		r2.add_child(brain_opt)

		var pm_opt := OptionButton.new()
		pm_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pm_opt.custom_minimum_size = Vector2(0, 42)
		pm_opt.add_item("🤖 ИИ сам выберет характер", 0)
		pm_opt.add_item("🎲 Случайный характер", 1)
		pm_opt.add_item("✍️ Свой промпт", 2)
		var cur_pm: String = str(f.get("persona_mode", "ai_self"))
		pm_opt.select(0 if cur_pm == "ai_self" else (1 if cur_pm == "random" else 2))
		pm_opt.item_selected.connect(func(sel: int) -> void:
			f["persona_mode"] = "ai_self" if sel == 0 else ("random" if sel == 1 else "manual")
			_save_state()
			_rebuild_roster_cards()
		)
		r2.add_child(pm_opt)

		# Direct Editable Model ID + optional Live Model Picker
		var model_ed := LineEdit.new()
		model_ed.text = str(f.get("model", ""))
		model_ed.placeholder_text = "Впиши ID любой модели (например openrouter/free)"
		model_ed.custom_minimum_size = Vector2(0, 44)
		model_ed.add_theme_font_size_override("font_size", 16)
		model_ed.text_changed.connect(func(t: String) -> void:
			f["model"] = t.strip_edges()
			_save_state()
		)
		cv.add_child(_labeled("Model ID (вписывай любой):", model_ed))

		if live_models.size() > 0:
			var m_pick := OptionButton.new()
			m_pick.custom_minimum_size = Vector2(0, 40)
			m_pick.add_item("-- Выбрать из загруженных моделей --", 0)
			for mi in range(live_models.size()):
				m_pick.add_item(str(live_models[mi]), mi + 1)
			m_pick.item_selected.connect(func(sel: int) -> void:
				if sel > 0:
					var chosen: String = str(live_models[sel - 1])
					f["model"] = chosen
					model_ed.text = chosen
					_save_state()
			)
			cv.add_child(m_pick)

		# Optional Per-Fighter API Key
		var ckey_ed := LineEdit.new()
		ckey_ed.text = str(f.get("custom_key", ""))
		ckey_ed.placeholder_text = "Свой API-ключ для этого игрока (пусто = общий ключ)"
		ckey_ed.custom_minimum_size = Vector2(0, 42)
		ckey_ed.add_theme_font_size_override("font_size", 15)
		ckey_ed.text_changed.connect(func(t: String) -> void:
			f["custom_key"] = LLMClient.sanitize_key(t)
			_save_state()
		)
		cv.add_child(ckey_ed)

		if show_roles:
			var r_opt := OptionButton.new()
			r_opt.custom_minimum_size = Vector2(0, 42)
			r_opt.add_item("Роль: Авто", 0)
			var roles: Array = def["roles"]
			var sel_r: int = 0
			for ri in range(roles.size()):
				var rn: String = str(roles[ri])
				r_opt.add_item("Роль: " + rn, ri + 1)
				if str(f.get("role", "auto")) == rn:
					sel_r = ri + 1
			r_opt.select(sel_r)
			r_opt.item_selected.connect(func(sel: int) -> void:
				f["role"] = "auto" if sel == 0 else str(roles[sel - 1])
				_save_state()
			)
			cv.add_child(r_opt)

		if str(f.get("persona_mode", "ai_self")) == "manual":
			var p_ed := TextEdit.new()
			p_ed.text = str(f.get("prompt", ""))
			p_ed.placeholder_text = "Опиши характер и тактику этого ИИ..."
			p_ed.custom_minimum_size = Vector2(0, 74)
			p_ed.add_theme_font_size_override("font_size", 16)
			p_ed.text_changed.connect(func() -> void:
				f["prompt"] = p_ed.text
				_save_state()
			)
			cv.add_child(p_ed)


func _render_fighter_strip(state: Dictionary) -> void:
	for c in fighter_strip.get_children():
		c.queue_free()
	var fighters: Array = state.get("fighters", [])
	for fv in fighters:
		var f: Dictionary = fv as Dictionary
		var col := Color.from_string(str(f.get("color", "#f59e0b")), Color.ORANGE)
		var chip := PanelContainer.new()
		chip.custom_minimum_size = Vector2(145, 56)
		chip.add_theme_stylebox_override("panel", _panel_style(Color(0.10, 0.12, 0.16, 0.88), col, 8))
		if not bool(f.get("alive", true)):
			chip.modulate = Color(0.5, 0.5, 0.5, 0.6)
		fighter_strip.add_child(chip)

		var vb := VBoxContainer.new()
		vb.add_theme_constant_override("separation", 2)
		chip.add_child(vb)

		var l1 := Label.new()
		l1.text = str(f["name"])
		l1.add_theme_font_size_override("font_size", 14)
		l1.add_theme_color_override("font_color", col.lightened(0.25))
		vb.add_child(l1)

		var l2 := Label.new()
		var gid: String = str(state.get("game_id", "boxing"))
		if gid == "boxing":
			l2.text = "HP:%d СТ:%d" % [int(f["hp"]), int(f["stamina"])]
		elif gid == "war":
			l2.text = "⚔%d 🪙%d 🚩%d" % [int(f["troops"]), int(f["gold"]), int(f["sectors"])]
		elif gid == "buckshot":
			l2.text = "❤%d/%d 🎒%d" % [int(f["hp"]), int(f["max_hp"]), (f["items"] as Array).size()]
		elif gid == "mafia":
			l2.text = "Жив" if bool(f["alive"]) else ("Выбыл (%s)" % str(f["role"]))
		else:
			l2.text = "❤%d 🛡%d" % [int(f["hp"]), int(f["armor"])]
		l2.add_theme_font_size_override("font_size", 13)
		vb.add_child(l2)


func _update_meta_label() -> void:
	var r: int = int(match_state.get("round", 0))
	var max_t: int = int(app_state["config"]["max_turns"])
	var lim: int = int(app_state["config"]["time_limit"])
	var show_sec: int = maxi(0, lim - int(elapsed_sec)) if lim > 0 else int(elapsed_sec)
	lbl_meta.text = "Ход %d/%d | %02d:%02d" % [r, max_t, show_sec / 60, show_sec % 60]


func _log(bbcode: String) -> void:
	log_box.append_text("\n" + bbcode)


# ============================================================
# MATCH ORCHESTRATOR (REAL API — ZERO FAKE STUB)
# ============================================================
func _on_start_stop() -> void:
	if running:
		_stop_match()
	else:
		_start_match()


func _stop_match() -> void:
	running = false
	paused = false
	_run_token += 1
	btn_start.text = "▶ Старт матча"
	btn_pause.text = "⏸"
	lbl_phase.text = "Матч остановлен."


func _on_pause() -> void:
	if not running:
		return
	paused = not paused
	btn_pause.text = "▶" if paused else "⏸"
	lbl_phase.text = "Пауза" if paused else "Продолжаем..."


func _on_step() -> void:
	step_requested = true


func _on_cycle_speed() -> void:
	var cur: float = float(app_state["config"]["speed"])
	var idx: int = 1
	for i in range(SPEEDS.size()):
		if is_equal_approx(float(SPEEDS[i]), cur):
			idx = i
			break
	app_state["config"]["speed"] = float(SPEEDS[(idx + 1) % SPEEDS.size()])
	btn_speed.text = "%.1fx" % float(app_state["config"]["speed"])
	_save_state()


func _ask_fighter(fighter: Dictionary, prompt_data: Dictionary, token: int) -> Dictionary:
	if str(fighter.get("brain", "llm")) == "bot":
		await get_tree().create_timer(0.25 / float(app_state["config"]["speed"])).timeout
		return GameLogic.bot_decision(match_state, fighter)

	var p_info: Dictionary = personas.get(str(fighter["id"]), {"prompt": "Играй умно и на победу."})
	var sys_p: String = str(p_info["prompt"]) + "\nВАЖНО: Отвечай СТРОГО одним JSON-объектом без markdown и лишнего текста."
	var res: Dictionary = await llm.call_chat(app_state["api"], fighter, sys_p, str(prompt_data["prompt"]), 220, 0.82)
	if not is_instance_valid(self) or token != _run_token:
		return {}
	if not bool(res["ok"]):
		_log("[color=#ef4444]❌ Ошибка API (%s / %s): %s[/color]" % [str(fighter["name"]), str(fighter["model"]), str(res["error"])])
		lbl_phase.text = "Ошибка API! Проверь ключ/модель в «API / ⚙»"
		return {"_api_error": true, "error": str(res["error"])}
	return LLMClient.parse_action_json(str(res["text"]), prompt_data["legal"])


func _draft_persona(fighter: Dictionary, game_name: String, token: int) -> Dictionary:
	var pm: String = str(fighter.get("persona_mode", "ai_self"))
	if pm == "manual":
		return {"title": "Свой промпт", "prompt": str(fighter.get("prompt", "Играй на победу.")), "catchphrase": "Готов к бою!"}
	if pm == "random":
		var p: Dictionary = GameLogic.PERSONALITY_PRESETS[randi() % GameLogic.PERSONALITY_PRESETS.size()]
		return {"title": str(p["name"]), "prompt": str(p["prompt"]), "catchphrase": "Мой стиль — " + str(p["name"])}
	if str(fighter.get("brain", "llm")) == "bot":
		var p: Dictionary = GameLogic.PERSONALITY_PRESETS[randi() % GameLogic.PERSONALITY_PRESETS.size()]
		return {"title": str(p["name"]), "prompt": str(p["prompt"]), "catchphrase": "Локальный бот готов."}

	var res: Dictionary = await llm.call_chat(
		app_state["api"],
		fighter,
		"Ты участник 3D-арены нейросетей. Придумай себе яркий характер перед боем.",
		"Игра: %s. Твоё имя: %s. Ответь СТРОГО JSON: {\"title\":\"титул 2 слова\",\"style\":\"тактика в 1 предложении\",\"catchphrase\":\"коронная фраза\"}" % [game_name, str(fighter["name"])],
		150,
		0.95
	)
	if not is_instance_valid(self) or token != _run_token:
		return {"_api_error": true}
	if not bool(res["ok"]):
		_log("[color=#ef4444]❌ API (%s): %s[/color]" % [str(fighter["name"]), str(res["error"])])
		return {"_api_error": true, "error": str(res["error"])}
	var raw: String = str(res["text"])
	var s: int = raw.find("{")
	var e: int = raw.rfind("}")
	if s != -1 and e > s:
		var parsed: Variant = JSON.parse_string(raw.substr(s, e - s + 1))
		if parsed is Dictionary:
			var d: Dictionary = parsed as Dictionary
			var t: String = str(d.get("title", "Свободный ИИ")).left(28)
			var st: String = str(d.get("style", "Играю на победу.")).left(180)
			var cp: String = str(d.get("catchphrase", "Погнали!")).left(70)
			return {"title": t, "prompt": "Твой выбранный характер: %s. %s" % [t, st], "catchphrase": cp}
	return {"title": "Свободный ИИ", "prompt": "Играй ярко и на победу.", "catchphrase": "Погнали!"}


func _start_match() -> void:
	var gid: String = str(app_state["game"])
	var def: Dictionary = GameLogic.GAME_DEFS[gid]
	var roster: Array = app_state["roster"]
	if roster.size() < int(def["min_players"]):
		_log("[color=#ef4444]❌ Для «%s» нужно минимум %d бойцов! Добавь их в «Игроки».[/color]" % [str(def["name"]), int(def["min_players"])])
		return

	# Check API key honestly BEFORE starting if any active fighter uses real LLM
	var max_p: int = int(def["max_players"])
	var global_key: String = LLMClient.sanitize_key(str(app_state["api"]["api_key"]))
	for i in range(mini(roster.size(), max_p)):
		var rf: Dictionary = roster[i]
		if str(rf["brain"]) == "llm" and global_key.is_empty() and str(rf.get("custom_key", "")).is_empty():
			_log("[color=#ef4444]❌ Нет API-ключа! Открой «API / ⚙» и вставь свой ключ OpenRouter/Groq (или переключи бойца на «Локальный бот»).[/color]")
			_open_api_modal()
			return

	_run_token += 1
	var token: int = _run_token
	running = true
	paused = false
	elapsed_sec = 0.0
	btn_start.text = "⏹ Стоп"
	log_box.text = ""

	match_state = GameLogic.create_match(gid, roster, str(app_state["config"]["role_mode"]))
	arena.build_arena(match_state)
	_render_fighter_strip(match_state)
	personas.clear()
	memories.clear()
	for fv in match_state["fighters"]:
		memories[str((fv as Dictionary)["id"])] = []

	_log("[color=#38bdf8]🎬 Старт: %s (%d участников)[/color]" % [str(def["name"]), (match_state["fighters"] as Array).size()])
	lbl_phase.text = "ИИ выбирают характеры..."

	for fv in match_state["fighters"]:
		var f: Dictionary = fv as Dictionary
		var p: Dictionary = await _draft_persona(f, str(def["name"]), token)
		if not is_instance_valid(self) or token != _run_token:
			return
		if bool(p.get("_api_error", false)):
			_stop_match()
			return
		personas[str(f["id"])] = p
		var rtxt: String = (" | Роль: " + str(f.get("role", ""))) if bool(def["has_roles"]) else ""
		_log("[color=#fde68a]🎭 %s → «%s»%s: «%s»[/color]" % [str(f["name"]), str(p["title"]), rtxt, str(p["catchphrase"])])

	while running and token == _run_token:
		var cfg: Dictionary = app_state["config"]
		var lim: int = int(cfg["time_limit"])
		if lim > 0 and elapsed_sec >= float(lim):
			_finish_match(GameLogic.decide_timeout_winner(match_state), "⏱ Время вышло!")
			break
		if int(match_state["round"]) >= int(cfg["max_turns"]):
			_finish_match(GameLogic.decide_timeout_winner(match_state), "🏁 Лимит ходов!")
			break

		# Wait if paused or step-by-step mode
		if paused or not bool(cfg["auto_play"]):
			step_requested = false
			lbl_phase.text = "Пауза" if paused else "Нажми ⏭ для следующего хода"
			while running and token == _run_token and (paused or (not bool(cfg["auto_play"]) and not step_requested)):
				await get_tree().create_timer(0.1).timeout
			if not running or token != _run_token:
				return

		match_state["round"] = int(match_state["round"]) + 1
		_update_meta_label()
		var decisions: Dictionary = {}
		var active_actor: Dictionary = {}

		if gid == "buckshot":
			active_actor = GameLogic.get_active_buckshot_fighter(match_state)
			if active_actor.is_empty():
				break
			lbl_phase.text = "Ход %d: думает %s..." % [int(match_state["round"]), str(active_actor["name"])]
			var mem_s: String = "; ".join(memories[str(active_actor["id"])])
			var dec: Dictionary = await _ask_fighter(active_actor, GameLogic.build_prompt(match_state, active_actor, mem_s), token)
			if not is_instance_valid(self) or token != _run_token or bool(dec.get("_api_error", false)):
				_stop_match()
				return
			decisions[str(active_actor["id"])] = dec
		else:
			lbl_phase.text = "Ход %d: нейросети принимают решения..." % int(match_state["round"])
			for fv in match_state["fighters"]:
				var f: Dictionary = fv as Dictionary
				if not bool(f["alive"]):
					continue
				if gid == "mafia" and str(match_state["phase"]) == "night" and str(f["role"]) == "citizen":
					decisions[str(f["id"])] = {"action": "wait", "target": "", "talk": "", "thought": ""}
					continue
				var mem_s: String = "; ".join(memories[str(f["id"])])
				var dec: Dictionary = await _ask_fighter(f, GameLogic.build_prompt(match_state, f, mem_s), token)
				if not is_instance_valid(self) or token != _run_token or bool(dec.get("_api_error", false)):
					_stop_match()
					return
				decisions[str(f["id"])] = dec

		var res: Dictionary = GameLogic.resolve_turn(match_state, decisions, active_actor)
		var sum_txt: String = str(res["summary"])
		for fid in memories.keys():
			var m_arr: Array = memories[fid]
			m_arr.append(sum_txt)
			if m_arr.size() > 5:
				m_arr.pop_front()

		_log(sum_txt)
		arena.handle_events(match_state, res["events"])
		_render_fighter_strip(match_state)

		if bool(res["done"]):
			_finish_match(match_state["winner"], "")
			break

		var delay: float = maxf(0.2, float(cfg["turn_delay"]) / float(cfg["speed"]))
		await get_tree().create_timer(delay).timeout


func _finish_match(winner: Variant, prefix: String) -> void:
	var txt: String = prefix + " " if not prefix.is_empty() else ""
	if str(match_state["game_id"]) == "mafia" and not str(match_state.get("winning_team", "")).is_empty():
		txt += "🏆 Победила МАФИЯ!" if str(match_state["winning_team"]) == "mafia" else "🏆 Победили ВЫЖИВШИЕ!"
	elif winner is Dictionary:
		var wd: Dictionary = winner as Dictionary
		txt += "🏆 Победитель: %s!" % str(wd["name"])
		for rf in app_state["roster"]:
			if str((rf as Dictionary)["id"]) == str(wd["id"]):
				(rf as Dictionary)["wins"] = int((rf as Dictionary).get("wins", 0)) + 1
		_save_state()
	else:
		txt += "🤝 Ничья!"
	lbl_phase.text = txt
	_log("[color=#22c55e][b]%s[/b][/color]" % txt)
	_stop_match()
	lbl_phase.text = txt
