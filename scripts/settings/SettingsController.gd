## SettingsController.gd
## 设置页面控制器

extends Control

# ── 内置密钥 ──
@onready var builtin_key_toggle: CheckButton = $MainLayout/TabContainer/API设置/VBox/BuiltinKeyRow/BuiltinKeyToggle

# ── 快速填充密钥 ──
@onready var master_key_input: LineEdit  = $MainLayout/TabContainer/API设置/VBox/FirstRunSection/MasterKeyRow/MasterKeyInput
@onready var fill_all_button: Button     = $MainLayout/TabContainer/API设置/VBox/FirstRunSection/MasterKeyRow/FillAllButton

# ── 对话模型 ──
@onready var chat_key_input: LineEdit    = $MainLayout/TabContainer/API设置/VBox/ChatKeyInput
@onready var chat_url_input: LineEdit    = $MainLayout/TabContainer/API设置/VBox/ChatUrlInput
@onready var chat_model_input: LineEdit  = $MainLayout/TabContainer/API设置/VBox/ChatModelInput

# ── 决策模型 ──
@onready var opt_key_input: LineEdit     = $MainLayout/TabContainer/API设置/VBox/OptKeyInput
@onready var opt_url_input: LineEdit     = $MainLayout/TabContainer/API设置/VBox/OptUrlInput
@onready var opt_model_input: LineEdit   = $MainLayout/TabContainer/API设置/VBox/OptModelInput

# ── TTS 模型 ──
@onready var tts_key_input: LineEdit     = $MainLayout/TabContainer/API设置/VBox/TtsKeyInput
@onready var tts_url_input: LineEdit     = $MainLayout/TabContainer/API设置/VBox/TtsUrlInput
@onready var tts_model_input: LineEdit   = $MainLayout/TabContainer/API设置/VBox/TtsModelInput

# ── 嵌入模型 ──
@onready var embed_key_input: LineEdit     = $MainLayout/TabContainer/API设置/VBox/EmbedKeyInput
@onready var embed_url_input: LineEdit     = $MainLayout/TabContainer/API设置/VBox/EmbedUrlInput
@onready var embed_model_input: LineEdit   = $MainLayout/TabContainer/API设置/VBox/EmbedModelInput

# ── 请求体 ──
@onready var restore_body_button: Button = $MainLayout/TabContainer/请求体/VBox/HBoxContainer/RestoreButton
@onready var chat_body_edit: TextEdit    = $MainLayout/TabContainer/请求体/VBox/ChatBodyEdit
@onready var option_body_edit: TextEdit  = $MainLayout/TabContainer/请求体/VBox/OptionBodyEdit
@onready var tts_body_edit: TextEdit     = $MainLayout/TabContainer/请求体/VBox/TtsBodyEdit
@onready var embed_body_edit: TextEdit   = $MainLayout/TabContainer/请求体/VBox/EmbedBodyEdit
@onready var chat_body_error: Label      = $MainLayout/TabContainer/请求体/VBox/ChatBodyError
@onready var option_body_error: Label    = $MainLayout/TabContainer/请求体/VBox/OptionBodyError
@onready var tts_body_error: Label       = $MainLayout/TabContainer/请求体/VBox/TtsBodyError
@onready var embed_body_error: Label     = $MainLayout/TabContainer/请求体/VBox/EmbedBodyError

# ── 聊天设置 ──
@onready var username_input: LineEdit    = $MainLayout/TabContainer/聊天设置/HBoxContainer/UsernameInput
@onready var max_context_label: Label    = $MainLayout/TabContainer/聊天设置/HBoxContainer2/LabelMaxContext
@onready var max_context_notice: Label   = $MainLayout/TabContainer/聊天设置/HBoxContainer2/LabelMaxContext/Notice
@onready var max_context_slider: HSlider = $MainLayout/TabContainer/聊天设置/HBoxContainer2/MaxContextSlider
@onready var auto_play_tts_button: CheckButton = $MainLayout/TabContainer/聊天设置/HBoxAutoPlayTTS/AutoPlayTTSButton
@onready var option_gen_button: CheckButton    = $MainLayout/TabContainer/聊天设置/HBoxOptionGen/OptionGenButton

# ── 窗口 ──
@onready var fullscreen_toggle: CheckButton  = $MainLayout/TabContainer/窗口/FullscreenRow/FullscreenToggle
@onready var resolution_select: OptionButton = $MainLayout/TabContainer/窗口/ResolutionRow/ResolutionSelect
@onready var apply_window_button: Button     = $MainLayout/TabContainer/窗口/ApplyRow/ApplyButton
@onready var window_hint: Label              = $MainLayout/TabContainer/窗口/Hint

# ── 底部栏 ──
@onready var save_button: Button         = $MainLayout/BottomBar/SaveButton
@onready var back_button: Button         = $MainLayout/BottomBar/BackButton
@onready var skip_button: Button         = $MainLayout/BottomBar/SkipButton
@onready var status_label: Label         = $MainLayout/BottomBar/StatusLabel
@onready var confirm_dialog: Control     = $ConfirmDialog
@onready var data_cache_tab: Control     = $MainLayout/TabContainer/数据与缓存

var _is_first_run := false
var _saved_snapshot := {}

# 窗口设置预览状态
var _window_pending := false
var _prev_window := {}
var _window_finish: Callable = Callable()

# 可选分辨率（含画面比例）
const RESOLUTIONS := [
	{"w": 1280, "h": 720,  "ratio": "16:9"},
	{"w": 1600, "h": 900,  "ratio": "16:9"},
	{"w": 1920, "h": 1080, "ratio": "16:9"},
	{"w": 2560, "h": 1440, "ratio": "16:9"},
	{"w": 3840, "h": 2160, "ratio": "16:9"},
	{"w": 1280, "h": 800,  "ratio": "16:10"},
	{"w": 1680, "h": 1050, "ratio": "16:10"},
	{"w": 1024, "h": 768,  "ratio": "4:3"},
	{"w": 1280, "h": 960,  "ratio": "4:3"},
]

func _ready() -> void:
	_is_first_run = ConfigManager.is_first_run()

	back_button.visible = not _is_first_run
	skip_button.visible = _is_first_run

	fill_all_button.pressed.connect(_on_fill_all)
	save_button.pressed.connect(_on_save)
	back_button.pressed.connect(_on_back)
	skip_button.pressed.connect(_on_skip)
	max_context_slider.value_changed.connect(_on_max_context_changed)
	builtin_key_toggle.toggled.connect(_on_builtin_key_toggled)
	restore_body_button.pressed.connect(_on_restore_body_defaults)
	fullscreen_toggle.toggled.connect(_on_fullscreen_toggled)
	apply_window_button.pressed.connect(_on_apply_window)

	_populate_resolutions()
	_load_values()
	_saved_snapshot = _take_snapshot()
	_validate_all_bodies()

	chat_body_edit.text_changed.connect(func(): _validate_body(chat_body_edit, chat_body_error))
	option_body_edit.text_changed.connect(func(): _validate_body(option_body_edit, option_body_error))
	tts_body_edit.text_changed.connect(func(): _validate_body(tts_body_edit, tts_body_error))
	embed_body_edit.text_changed.connect(func(): _validate_body(embed_body_edit, embed_body_error))
	# 注入 confirm_dialog 给数据与缓存 tab
	data_cache_tab.confirm_dialog = confirm_dialog

func _load_values() -> void:
	builtin_key_toggle.button_pressed = ConfigManager.get_value("use_builtin_key")

	resolution_select.select(_find_resolution_index(
		int(ConfigManager.get_value("window_width")),
		int(ConfigManager.get_value("window_height"))))
	fullscreen_toggle.button_pressed = ConfigManager.get_value("window_fullscreen")
	_on_fullscreen_toggled(fullscreen_toggle.button_pressed)
	_setup_window_controls_platform()

	chat_key_input.text   = ConfigManager.get_value("chat_api_key")
	chat_url_input.text   = ConfigManager.get_value("chat_api_base_url")
	chat_model_input.text = ConfigManager.get_value("chat_model")

	opt_key_input.text    = ConfigManager.get_value("option_api_key")
	opt_url_input.text    = ConfigManager.get_value("option_api_base_url")
	opt_model_input.text  = ConfigManager.get_value("option_model")

	tts_key_input.text    = ConfigManager.get_value("tts_api_key")
	tts_url_input.text    = ConfigManager.get_value("tts_api_base_url")
	tts_model_input.text  = ConfigManager.get_value("tts_model")

	embed_key_input.text    = ConfigManager.get_value("embed_api_key")
	embed_url_input.text    = ConfigManager.get_value("embed_api_base_url")
	embed_model_input.text  = ConfigManager.get_value("embed_model")

	username_input.text         = ConfigManager.get_value("username")
	var ctx_chars: int          = ConfigManager.get_value("max_context_chars")
	max_context_slider.value    = ctx_chars
	var v := int(ctx_chars)
	var formatted := "%d,%03d" % [v / 1000, v % 1000] if v >= 1000 else "%d" % v
	max_context_label.text = ("⚠"if ctx_chars>5000 else "📝")+ "记忆最大字符数：" + formatted
	_update_slider_color(ctx_chars)
	auto_play_tts_button.button_pressed = ConfigManager.get_value("auto_play_tts")
	option_gen_button.button_pressed    = ConfigManager.get_value("enable_option_generation")
	_on_builtin_key_toggled(builtin_key_toggle.button_pressed)

	chat_body_edit.text   = _body_dict_to_json(ConfigManager.get_value("chat_body_extra"))
	option_body_edit.text = _body_dict_to_json(ConfigManager.get_value("option_body_extra"))
	tts_body_edit.text    = _body_dict_to_json(ConfigManager.get_value("tts_body_extra"))
	embed_body_edit.text  = _body_dict_to_json(ConfigManager.get_value("embed_body_extra"))

func _on_max_context_changed(value: float) -> void:
	if builtin_key_toggle.button_pressed and value > 2000:
		max_context_slider.value = 2000
		return
	var v := int(value)
	var formatted := "%d,%03d" % [v / 1000, v % 1000] if v >= 1000 else "%d" % v
	max_context_label.text = ("⚠" if value > 5000 else "📝") + "记忆最大字符数：" + formatted
	_update_slider_color(value)

func _update_slider_color(value: float) -> void:
	# 对数插值：与滑杆的 exp_edit 保持一致
	var log_min := log(max_context_slider.min_value)
	var log_max := log(max_context_slider.max_value)
	var t := (log(value) - log_min) / (log_max - log_min)
	t = clampf(t, 0.0, 1.0)

	# 深绿 → 橙红，饱和度高、亮度适中，避免中间黄绿色过淡
	var color := Color.from_hsv(0.33 * (1.0 - t), 0.9, 0.75)
	var color_bright := color.lightened(0.2)

	# 填充轨道
	var fill_style := StyleBoxFlat.new()
	fill_style.bg_color = color
	fill_style.set_corner_radius_all(4)
	max_context_slider.add_theme_stylebox_override("fill", fill_style)

	# grabber 普通 + focus（highlight）状态都覆盖，避免 focus 时变回灰色
	for key in ["grabber_area", "grabber_area_highlight"]:
		var s := StyleBoxFlat.new()
		s.bg_color = color_bright
		s.set_corner_radius_all(12)
		s.content_margin_left   = 12.0
		s.content_margin_right  = 12.0
		s.content_margin_top    = 12.0
		s.content_margin_bottom = 12.0
		max_context_slider.add_theme_stylebox_override(key, s)

	# label 文字颜色同步
	max_context_label.add_theme_color_override("font_color", color)

func _on_fullscreen_toggled(enabled: bool) -> void:
	resolution_select.disabled = enabled

func _is_mobile() -> bool:
	return OS.get_name() == "Android" or OS.get_name() == "iOS"

## 移动端显示由系统控制，禁用窗口相关设置
func _setup_window_controls_platform() -> void:
	if not _is_mobile():
		return
	fullscreen_toggle.disabled = true
	resolution_select.disabled = true
	apply_window_button.disabled = true
	window_hint.text = "移动端保持 16:9 画面并自动留边，分辨率与全屏设置不生效。"

# ── 窗口设置：预览 + 5 秒确认 ────────────────────────────────

func _selected_window_settings() -> Dictionary:
	var res: Dictionary = RESOLUTIONS[clampi(resolution_select.selected, 0, RESOLUTIONS.size() - 1)]
	return {"fullscreen": fullscreen_toggle.button_pressed, "w": res.w, "h": res.h}

func _window_settings_changed() -> bool:
	if _is_mobile():
		return false
	var sel := _selected_window_settings()
	return sel.fullscreen != bool(ConfigManager.get_value("window_fullscreen")) \
		or sel.w != int(ConfigManager.get_value("window_width")) \
		or sel.h != int(ConfigManager.get_value("window_height"))

func _on_apply_window() -> void:
	_preview_window_settings()

## 先应用窗口设置做预览，弹窗确认；5 秒无操作则自动还原
func _preview_window_settings(after = null) -> void:
	if _window_pending:
		return
	var sel := _selected_window_settings()
	_prev_window = {
		"fullscreen": bool(ConfigManager.get_value("window_fullscreen")),
		"w": int(ConfigManager.get_value("window_width")),
		"h": int(ConfigManager.get_value("window_height")),
	}
	_window_pending = true
	_window_finish = Callable()
	if after is Callable:
		_window_finish = after
	ConfigManager.apply_window(sel.fullscreen, sel.w, sel.h)
	confirm_dialog.show_countdown("窗口设置已应用，是否保留？\n5 秒内无操作将自动还原。", 5.0)
	if not confirm_dialog.confirmed.is_connected(_on_window_keep):
		confirm_dialog.confirmed.connect(_on_window_keep, CONNECT_ONE_SHOT)
	if not confirm_dialog.cancelled.is_connected(_on_window_revert):
		confirm_dialog.cancelled.connect(_on_window_revert, CONNECT_ONE_SHOT)

func _on_window_keep() -> void:
	_disconnect_window_dialog()
	if not _window_pending:
		return
	_window_pending = false
	var sel := _selected_window_settings()
	ConfigManager.set_value("window_fullscreen", sel.fullscreen)
	ConfigManager.set_value("window_width", sel.w)
	ConfigManager.set_value("window_height", sel.h)
	_update_window_snapshot()
	if not _window_finish.is_valid():
		_set_status("✓ 窗口设置已保存")
	_run_window_finish()

func _on_window_revert() -> void:
	_disconnect_window_dialog()
	if not _window_pending:
		return
	_window_pending = false
	ConfigManager.apply_window(_prev_window.fullscreen, _prev_window.w, _prev_window.h)
	_restore_window_controls(_prev_window)
	_update_window_snapshot()
	if not _window_finish.is_valid():
		_set_status("↩ 已还原窗口设置")
	_run_window_finish()

func _disconnect_window_dialog() -> void:
	if confirm_dialog.confirmed.is_connected(_on_window_keep):
		confirm_dialog.confirmed.disconnect(_on_window_keep)
	if confirm_dialog.cancelled.is_connected(_on_window_revert):
		confirm_dialog.cancelled.disconnect(_on_window_revert)

func _restore_window_controls(prev: Dictionary) -> void:
	fullscreen_toggle.set_pressed_no_signal(prev.fullscreen)
	resolution_select.select(_find_resolution_index(prev.w, prev.h))
	resolution_select.disabled = prev.fullscreen

func _update_window_snapshot() -> void:
	_saved_snapshot["fullscreen"] = fullscreen_toggle.button_pressed
	_saved_snapshot["resolution"] = resolution_select.selected

func _run_window_finish() -> void:
	var cb := _window_finish
	_window_finish = Callable()
	if cb.is_valid():
		cb.call()

func _populate_resolutions() -> void:
	resolution_select.clear()
	for r in RESOLUTIONS:
		resolution_select.add_item("%d × %d（%s）" % [r.w, r.h, r.ratio])

func _find_resolution_index(w: int, h: int) -> int:
	for i in RESOLUTIONS.size():
		if RESOLUTIONS[i].w == w and RESOLUTIONS[i].h == h:
			return i
	return 2  # 默认 1920 × 1080

func _on_fill_all() -> void:
	var key := master_key_input.text.strip_edges()
	if key.is_empty():
		return
	chat_key_input.text = key
	opt_key_input.text  = key
	tts_key_input.text  = key
	embed_key_input.text = key

func _on_save() -> void:
	var use_builtin := builtin_key_toggle.button_pressed

	# 启用内置密钥时，对空的 key 字段填充占位符，避免被判定为未配置
	if use_builtin:
		if chat_key_input.text.strip_edges().is_empty(): chat_key_input.text = "sk-ahayoucanseeitbutthisisaplaceholderapikeyforcabm"
		if opt_key_input.text.strip_edges().is_empty(): opt_key_input.text = "sk-ahayoucanseeitbutthisisaplaceholderapikeyforcabm"
		if tts_key_input.text.strip_edges().is_empty(): tts_key_input.text = "sk-ahayoucanseeitbutthisisaplaceholderapikeyforcabm"
		if embed_key_input.text.strip_edges().is_empty(): embed_key_input.text = "sk-ahayoucanseeitbutthisisaplaceholderapikeyforcabm"
	
	var chat_key := chat_key_input.text.strip_edges()
	if not use_builtin and chat_key.is_empty():
		status_label.text = "⚠ 对话 API Key 不能为空"
		return
	ConfigManager.set_value("use_builtin_key",    use_builtin)
	ConfigManager.set_value("chat_api_key",       chat_key)
	ConfigManager.set_value("chat_api_base_url",  chat_url_input.text.strip_edges())
	ConfigManager.set_value("chat_model",         chat_model_input.text.strip_edges())
	ConfigManager.set_value("option_api_key",     opt_key_input.text.strip_edges())
	ConfigManager.set_value("option_api_base_url", opt_url_input.text.strip_edges())
	ConfigManager.set_value("option_model",       opt_model_input.text.strip_edges())
	ConfigManager.set_value("tts_api_key",        tts_key_input.text.strip_edges())
	ConfigManager.set_value("tts_api_base_url",   tts_url_input.text.strip_edges())
	ConfigManager.set_value("tts_model",          tts_model_input.text.strip_edges())
	ConfigManager.set_value("embed_api_key",     embed_key_input.text.strip_edges())
	ConfigManager.set_value("embed_api_base_url", embed_url_input.text.strip_edges())
	ConfigManager.set_value("embed_model",       embed_model_input.text.strip_edges())

	var uname := username_input.text.strip_edges()
	ConfigManager.set_value("username",          uname if not uname.is_empty() else "用户")
	ConfigManager.set_value("max_context_chars", int(max_context_slider.value))
	ConfigManager.set_value("auto_play_tts",             auto_play_tts_button.button_pressed)
	ConfigManager.set_value("enable_option_generation", option_gen_button.button_pressed)

	_save_body_edit("chat_body_extra", chat_body_edit)
	_save_body_edit("option_body_extra", option_body_edit)
	_save_body_edit("tts_body_extra", tts_body_edit)
	_save_body_edit("embed_body_extra", embed_body_edit)

	# 窗口设置发生变化时，先应用预览并弹窗确认
	if _window_settings_changed():
		_preview_window_settings(_finish_save)
	else:
		_finish_save()

func _finish_save() -> void:
	if _is_first_run:
		get_tree().change_scene_to_file("res://scenes/character_select/character_select.tscn")
	else:
		_saved_snapshot = _take_snapshot()
		_set_status("✓ 已保存")

func _on_skip() -> void:
	ConfigManager.set_value("use_builtin_key", false)
	ConfigManager.set_value("chat_api_key", "")
	get_tree().change_scene_to_file("res://scenes/character_select/character_select.tscn")

func _on_back() -> void:
	if _has_unsaved_changes():
		confirm_dialog.show_dialog("放弃未保存的更改？")
		if not confirm_dialog.confirmed.is_connected(_go_back):
			confirm_dialog.confirmed.connect(_go_back, CONNECT_ONE_SHOT)
	else:
		_go_back()

func _go_back() -> void:
	get_tree().change_scene_to_file("res://scenes/character_select/character_select.tscn")

func _take_snapshot() -> Dictionary:
	return {
		"use_builtin": builtin_key_toggle.button_pressed,
		"chat_key":   chat_key_input.text,
		"chat_url":   chat_url_input.text,
		"chat_model": chat_model_input.text,
		"opt_key":    opt_key_input.text,
		"opt_url":    opt_url_input.text,
		"opt_model":  opt_model_input.text,
		"tts_key":    tts_key_input.text,
		"tts_url":    tts_url_input.text,
		"tts_model":  tts_model_input.text,
		"embed_key":  embed_key_input.text,
		"embed_url":  embed_url_input.text,
		"embed_model": embed_model_input.text,
		"username":   username_input.text,
		"max_ctx":    int(max_context_slider.value),
		"auto_tts":   auto_play_tts_button.button_pressed,
		"option_gen": option_gen_button.button_pressed,
		"chat_body":  chat_body_edit.text,
		"option_body": option_body_edit.text,
		"tts_body":   tts_body_edit.text,
		"embed_body": embed_body_edit.text,
		"fullscreen": fullscreen_toggle.button_pressed,
		"resolution": resolution_select.selected,
	}

func _has_unsaved_changes() -> bool:
	return _take_snapshot() != _saved_snapshot

func _set_status(msg: String) -> void:
	status_label.text = msg
	get_tree().create_timer(3.0).timeout.connect(func() -> void:
		if status_label.text == msg:
			status_label.text = ""
	)

func _on_builtin_key_toggled(enabled: bool) -> void:
	# 禁用/启用所有 API 输入框
	var inputs := [
		master_key_input, fill_all_button,
		chat_key_input, chat_url_input, chat_model_input,
		opt_key_input, opt_url_input, opt_model_input,
		tts_key_input, tts_url_input, tts_model_input,
		embed_key_input, embed_url_input, embed_model_input,
	]
	for node in inputs:
		if node is Button:
			node.disabled = enabled
		elif node is LineEdit:
			node.editable = not enabled
	# 内置密钥时上下文最大为 2000
	if enabled:
		if max_context_slider.value > 2000:
			max_context_slider.value = 2000
		# max_context_slider.editable = false
		max_context_notice.visible = true
	else:
		# max_context_slider.editable = true
		max_context_notice.visible = false

# ── 请求体辅助函数 ────────────────────────────────────────────
static func _body_dict_to_json(dict: Dictionary) -> String:
	return JSON.stringify(dict, "\t")

func _save_body_edit(config_key: String, edit: TextEdit) -> void:
	var text := edit.text.strip_edges()
	if text.is_empty():
		ConfigManager.set_value(config_key, ConfigManager.defaults.get(config_key, {}))
		return
	var json := JSON.new()
	if json.parse(text) == OK and json.get_data() is Dictionary:
		ConfigManager.set_value(config_key, ConfigManager.normalize_number_types(json.get_data()))

func _on_restore_body_defaults() -> void:
	confirm_dialog.show_dialog("确定要恢复所有请求体为默认配置吗？")
	if not confirm_dialog.confirmed.is_connected(_restore_body_defaults_confirmed):
		confirm_dialog.confirmed.connect(_restore_body_defaults_confirmed, CONNECT_ONE_SHOT)

func _restore_body_defaults_confirmed() -> void:
	chat_body_edit.text   = _body_dict_to_json(ConfigManager.defaults["chat_body_extra"])
	option_body_edit.text = _body_dict_to_json(ConfigManager.defaults["option_body_extra"])
	tts_body_edit.text    = _body_dict_to_json(ConfigManager.defaults["tts_body_extra"])
	embed_body_edit.text  = _body_dict_to_json(ConfigManager.defaults["embed_body_extra"])
	_validate_all_bodies()

func _validate_body(edit: TextEdit, error_label: Label) -> void:
	var text := edit.text.strip_edges()
	if text.is_empty():
		error_label.visible = false
		return
	var json := JSON.new()
	var valid := json.parse(text) == OK and json.get_data() is Dictionary
	error_label.visible = not valid

func _validate_all_bodies() -> void:
	_validate_body(chat_body_edit, chat_body_error)
	_validate_body(option_body_edit, option_body_error)
	_validate_body(tts_body_edit, tts_body_error)
	_validate_body(embed_body_edit, embed_body_error)
