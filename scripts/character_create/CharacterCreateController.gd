## CharacterCreateController.gd
## 创建/编辑角色页面控制器
## 实时暂存到 user://temp/draft/（创建）或 user://temp/edit/（编辑），确认时直接重命名/覆盖文件夹

extends Control

# 暂存目录：与标准角色目录结构完全一致，创建时直接 rename
const DRAFT_DIR := "user://temp/draft/"
const EDIT_DIR  := "user://temp/edit/"
const DEST_BASE := "user://characters/"

# 是否处于编辑模式
var _is_edit_mode := false
var _edit_char_id := ""

# 当前使用的暂存目录（创建=DRAFT_DIR，编辑=EDIT_DIR）
var _work_dir := DRAFT_DIR

# 保留关键字（与 CharacterImporter 保持一致）
const RESERVED_IDS := ["user", "group", "groups", "saves", "settings", "system", "admin", "root", "temp"]

# ID 正则：仅字母（区分大小写）、数字、下划线
var _id_regex := RegEx.new()

# 立绘行数据：[{ "name": String, "file": String }]  file 为 draft 目录内路径或空
var _mood_rows: Array[Dictionary] = []

# ── 立绘模式 / Live2D ─────────────────────────────────────────
# "sprite" = 普通立绘，"live2d" = Live2D 模型
var _render_mode := "sprite"
var _l2d_model := ""             # 相对 _work_dir 的 model3.json 路径
var _l2d_default_motion := ""    # 相对 _work_dir 的默认动作 .motion3.json
var _l2d_expressions: Array = [] # 与 _mood_rows 对齐，元素为相对路径或空
var _l2d_info := { "motions": [], "expressions": [] }
var _l2d_preview: Node2D = null
var _l2d_ui: VBoxContainer = null
var _l2d_mode_option: OptionButton = null
var _l2d_model_label: Label = null
var _l2d_motion_label: Label = null
var _l2d_cfg: VBoxContainer = null
# 差分定义：[{ id, name, default, options: [{value, name}] }]
var _diffs: Array[Dictionary] = []
var _diff_expanded: Dictionary = {}
var _diff_section: VBoxContainer = null
var _diff_default_opts: Dictionary = {}

# 当前颜色
var _current_color := Color.WHITE

# 裁剪相关
var _crop_source_path := ""   # 待裁剪的原始图片路径
var _crop_target_row := -1    # -1 = 头像，>=0 = 立绘行索引

# ── 节点引用 ──────────────────────────────────────────────────
@onready var id_input: LineEdit              = $Scroll/VBox/FormPanel/FormRows/RowId/IdInput
@onready var id_error: Label                 = $Scroll/VBox/FormPanel/FormRows/IdError
@onready var name_input: LineEdit            = $Scroll/VBox/FormPanel/FormRows/RowName/NameInput
@onready var name_en_input: LineEdit         = $Scroll/VBox/FormPanel/FormRows/RowNameEn/NameEnInput
@onready var avatar_preview: TextureRect     = $Scroll/VBox/FormPanel/FormRows/RowAvatar/AvatarRow/AvatarPreview
@onready var avatar_btn: Button              = $Scroll/VBox/FormPanel/FormRows/RowAvatar/AvatarRow/AvatarButton
@onready var color_picker: ColorPickerButton = $Scroll/VBox/FormPanel/FormRows/RowColor/ColorPickerButton
@onready var desc_input: TextEdit            = $Scroll/VBox/FormPanel/FormRows/RowDesc/DescInput
@onready var prompt_input: TextEdit          = $Scroll/VBox/FormPanel/FormRows/RowPrompt/PromptInput
@onready var welcome_input: LineEdit         = $Scroll/VBox/FormPanel/FormRows/RowWelcome/WelcomeInput
@onready var mood_table: VBoxContainer       = $Scroll/VBox/FormPanel/FormRows/MoodTable
@onready var add_mood_btn: Button            = $Scroll/VBox/FormPanel/FormRows/AddMoodButton
@onready var calib_input: SpinBox            = $Scroll/VBox/FormPanel/FormRows/CalibScalePreviewRow/CalibScaleControls/RowCalib/CalibInput
@onready var scale_input: SpinBox            = $Scroll/VBox/FormPanel/FormRows/CalibScalePreviewRow/CalibScaleControls/RowScale/ScaleInput
@onready var preview_sprite: Sprite2D        = $Scroll/VBox/FormPanel/FormRows/CalibScalePreviewRow/SpritePreviewContainer/SpritePreviewViewport/PreviewSprite
@onready var ref_audio_btn: Button           = $Scroll/VBox/FormPanel/FormRows/RowRefAudio/RefAudioRow/RefAudioButton
@onready var ref_audio_label: Label          = $Scroll/VBox/FormPanel/FormRows/RowRefAudio/RefAudioRow/RefAudioLabel
@onready var ref_text_input: LineEdit        = $Scroll/VBox/FormPanel/FormRows/RowRefText/RefTextInput
@onready var language_option: OptionButton    = $Scroll/VBox/FormPanel/FormRows/RowLanguage/LanguageOptionButton
@onready var reset_btn: Button               = $Scroll/VBox/BottomBar/ResetButton
@onready var back_btn: Button                = $BackButton
@onready var create_btn: Button              = $Scroll/VBox/BottomBar/CreateButton
@onready var file_dialog: FileDialog         = $FileDialog
@onready var toast_label: Label              = $ToastLabel

var confirm_dialog: Control = null
const ConfirmDialogScene := preload("res://scenes/common/confirm_dialog.tscn")

var _confirm_action := &""

var crop_dialog: Control = null
const CropDialogScene := preload("res://scenes/character_create/crop_dialog.tscn")

var _file_dialog_purpose := ""  # "avatar" | "mood_N" | "ref_audio"

func _ready() -> void:
	_id_regex.compile("^[a-zA-Z0-9_]+$")

	# 判断编辑模式
	if not AppState.edit_char_id.is_empty():
		_is_edit_mode = true
		_edit_char_id = AppState.edit_char_id
		AppState.edit_char_id = ""
		_work_dir = EDIT_DIR
		# 清空并重建 edit 目录，复制角色文件夹内容
		_prepare_edit_dir(_edit_char_id)
		create_btn.text = "修改"
	else:
		_work_dir = DRAFT_DIR

	DirAccess.make_dir_recursive_absolute(_work_dir)
	crop_dialog = CropDialogScene.instantiate()
	add_child(crop_dialog)
	confirm_dialog = ConfirmDialogScene.instantiate()
	confirm_dialog.visible = false
	add_child(confirm_dialog)
	_init_default_moods()
	_connect_signals()
	_build_live2d_section()
	_build_diff_section()
	_load_draft()

	if _is_edit_mode:
		id_input.editable = false

# ── 编辑模式：准备工作目录 ───────────────────────────────────
func _prepare_edit_dir(char_id: String) -> void:
	# 删除旧的 edit 目录
	_delete_dir_recursive(EDIT_DIR.trim_suffix("/"))
	DirAccess.make_dir_recursive_absolute(EDIT_DIR)
	# 从角色目录复制内容（包含 Live2D 子目录）
	var src_dir := DEST_BASE + char_id + "/"
	Live2DModelUtil.copy_dir(src_dir, EDIT_DIR)

func _delete_dir_recursive(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	dir.list_dir_begin()
	var fname := dir.get_next()
	while fname != "":
		if not fname.begins_with("."):
			var full := path + "/" + fname
			if dir.current_is_dir():
				_delete_dir_recursive(full)
				DirAccess.remove_absolute(full)
			else:
				DirAccess.remove_absolute(full)
		fname = dir.get_next()
	DirAccess.remove_absolute(path)

# ── 默认四行立绘 ──────────────────────────────────────────────
func _init_default_moods() -> void:
	_mood_rows.clear()
	for mood_name in ["平静", "开心", "伤心", "生气"]:
		_mood_rows.append({"name": mood_name, "file": ""})
	_rebuild_mood_table()

# ── 信号连接 ──────────────────────────────────────────────────
func _connect_signals() -> void:
	id_input.text_changed.connect(_on_id_changed)
	avatar_btn.pressed.connect(_on_avatar_btn_pressed)
	color_picker.color_changed.connect(_on_color_changed)
	add_mood_btn.pressed.connect(_on_add_mood_pressed)
	ref_audio_btn.pressed.connect(_on_ref_audio_btn_pressed)
	ref_text_input.text_changed.connect(_on_ref_text_changed)
	language_option.item_selected.connect(_on_language_changed)
	reset_btn.pressed.connect(_on_reset_btn_pressed)
	back_btn.pressed.connect(_on_back_pressed)
	create_btn.pressed.connect(_on_create_btn_pressed)
	file_dialog.file_selected.connect(_on_file_selected)
	crop_dialog.crop_confirmed.connect(_on_crop_confirmed)
	confirm_dialog.confirmed.connect(_on_confirm_dialog_confirmed)
	confirm_dialog.cancelled.connect(func(): confirm_dialog.hide_dialog())
	calib_input.value_changed.connect(func(_v): _update_preview())
	scale_input.value_changed.connect(func(_v): _update_preview())

# ── Live2D 区域 ───────────────────────────────────────────────
func _build_live2d_section() -> void:
	var form_rows := $Scroll/VBox/FormPanel/FormRows
	var anchor := form_rows.get_node_or_null("MoodSectionLabel")
	_l2d_ui = VBoxContainer.new()
	_l2d_ui.name = "Live2DSection"
	_l2d_ui.add_theme_constant_override("separation", 10)
	form_rows.add_child(_l2d_ui)
	if anchor:
		form_rows.move_child(_l2d_ui, anchor.get_index())

	var mode_row := HBoxContainer.new()
	mode_row.add_theme_constant_override("separation", 20)
	mode_row.add_child(_make_form_label("立绘模式"))
	_l2d_mode_option = OptionButton.new()
	_l2d_mode_option.custom_minimum_size = Vector2(320, 44)
	_l2d_mode_option.add_theme_font_size_override("font_size", 24)
	_l2d_mode_option.add_item("普通立绘")
	_l2d_mode_option.add_item("Live2D")
	_l2d_mode_option.item_selected.connect(_on_render_mode_changed)
	mode_row.add_child(_l2d_mode_option)
	_l2d_ui.add_child(mode_row)

	_l2d_cfg = VBoxContainer.new()
	_l2d_cfg.name = "Live2DConfig"
	_l2d_cfg.add_theme_constant_override("separation", 8)
	_l2d_ui.add_child(_l2d_cfg)

	var model_row := HBoxContainer.new()
	model_row.add_theme_constant_override("separation", 20)
	model_row.add_child(_make_form_label("模型文件"))
	var model_btn := Button.new()
	model_btn.text = "上传 Live2D"
	model_btn.custom_minimum_size = Vector2(220, 44)
	model_btn.add_theme_font_size_override("font_size", 24)
	model_btn.pressed.connect(_on_l2d_model_btn_pressed)
	model_row.add_child(model_btn)
	_l2d_model_label = Label.new()
	_l2d_model_label.text = "未上传"
	_l2d_model_label.add_theme_font_size_override("font_size", 22)
	_l2d_model_label.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	_l2d_model_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	model_row.add_child(_l2d_model_label)
	_l2d_cfg.add_child(model_row)

	var motion_row := HBoxContainer.new()
	motion_row.add_theme_constant_override("separation", 20)
	motion_row.add_child(_make_form_label("默认动作"))
	var motion_btn := Button.new()
	motion_btn.text = "上传 .motion3.json"
	motion_btn.custom_minimum_size = Vector2(220, 44)
	motion_btn.add_theme_font_size_override("font_size", 24)
	motion_btn.pressed.connect(_on_l2d_motion_btn_pressed)
	motion_row.add_child(motion_btn)
	_l2d_motion_label = Label.new()
	_l2d_motion_label.text = "未上传（使用模型自带动作）"
	_l2d_motion_label.add_theme_font_size_override("font_size", 22)
	_l2d_motion_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	motion_row.add_child(_l2d_motion_label)
	_l2d_cfg.add_child(motion_row)

	var hint := Label.new()
	hint.text = "支持 .zip 压缩包（自动填充动作与表情）、.model3.json、.moc3。表情立绘栏改为上传 .exp3.json，可不填。"
	hint.add_theme_font_size_override("font_size", 20)
	hint.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
	hint.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	_l2d_cfg.add_child(hint)

	_refresh_l2d_ui()

func _make_form_label(text: String) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.custom_minimum_size = Vector2(180, 0)
	lbl.add_theme_font_size_override("font_size", 26)
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return lbl

func _on_render_mode_changed(index: int) -> void:
	_render_mode = "live2d" if index == 1 else "sprite"
	_refresh_l2d_ui()
	_rebuild_mood_table()
	_preview_load_model()
	_update_preview()
	_save_draft_json()

func _refresh_l2d_ui() -> void:
	var is_l2d := _render_mode == "live2d"
	if _l2d_mode_option:
		_l2d_mode_option.selected = 1 if is_l2d else 0
	if _l2d_cfg:
		_l2d_cfg.visible = is_l2d
	if _diff_section:
		_diff_section.visible = is_l2d
	if _l2d_model_label:
		_l2d_model_label.text = _l2d_model.get_file() if not _l2d_model.is_empty() else "未上传"
	if _l2d_motion_label:
		_l2d_motion_label.text = _l2d_default_motion.get_file() if not _l2d_default_motion.is_empty() else "未上传（使用模型自带动作）"

# ── 差分区域 ──────────────────────────────────────────────────
func _build_diff_section() -> void:
	var form_rows := $Scroll/VBox/FormPanel/FormRows
	_diff_section = form_rows.get_node_or_null("DiffSection") as VBoxContainer
	if _diff_section == null:
		_diff_section = VBoxContainer.new()
		_diff_section.name = "DiffSection"
		_diff_section.add_theme_constant_override("separation", 8)
		form_rows.add_child(_diff_section)
		var anchor := form_rows.get_node_or_null("AddMoodButton")
		if anchor:
			form_rows.move_child(_diff_section, anchor.get_index() + 1)
	_rebuild_diff_section()

func _rebuild_diff_section() -> void:
	if _diff_section == null:
		return
	_diff_default_opts.clear()
	for c in _diff_section.get_children():
		if c.name == "Header":
			continue
		_diff_section.remove_child(c)
		c.queue_free()

	if _diffs.is_empty():
		var empty := Label.new()
		empty.text = "没有差分"
		empty.add_theme_font_size_override("font_size", 22)
		empty.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
		_diff_section.add_child(empty)
	else:
		_diff_section.add_child(_make_diff_table_header())
		for i in _diffs.size():
			_diff_section.add_child(_make_diff_entry(i))

	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 10)
	var add_btn := Button.new()
	add_btn.text = "添加差分"
	add_btn.custom_minimum_size = Vector2(160, 42)
	add_btn.add_theme_font_size_override("font_size", 24)
	add_btn.pressed.connect(_on_add_diff)
	buttons.add_child(add_btn)
	var pick_btn := Button.new()
	pick_btn.text = "从模型参数添加"
	pick_btn.custom_minimum_size = Vector2(220, 42)
	pick_btn.add_theme_font_size_override("font_size", 24)
	pick_btn.pressed.connect(_on_pick_diff_param)
	buttons.add_child(pick_btn)
	_diff_section.add_child(buttons)

	if _diff_section.is_inside_tree():
		_refresh_l2d_ui()

func _make_diff_table_header() -> HBoxContainer:
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	var cols := [["参数名", 190], ["名称", 180], ["默认值", 160], ["操作", 188]]
	for col in cols:
		var lbl := Label.new()
		lbl.text = col[0]
		lbl.custom_minimum_size = Vector2(col[1], 0)
		lbl.add_theme_font_size_override("font_size", 22)
		lbl.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
		header.add_child(lbl)
	return header

## 按当前差分选项刷新默认值下拉栏（选项增删改时调用）
func _fill_diff_default_options(idx: int, opt_btn: OptionButton) -> void:
	if opt_btn == null or idx < 0 or idx >= _diffs.size():
		return
	opt_btn.clear()
	var options: Array = _diffs[idx].get("options", [])
	var default_value := int(_diffs[idx].get("default", 0))
	var selected_idx := 0
	for j in options.size():
		var opt: Dictionary = options[j]
		opt_btn.add_item(String(opt.get("name", "选项%d" % (j + 1))))
		if int(opt.get("value", 0)) == default_value:
			selected_idx = j
	if options.is_empty():
		opt_btn.add_item("（无选项）")
		selected_idx = 0
	opt_btn.selected = selected_idx

func _refresh_diff_default_opt(idx: int) -> void:
	var btn = _diff_default_opts.get(idx)
	if btn is OptionButton:
		_fill_diff_default_options(idx, btn)

func _make_diff_entry(idx: int) -> VBoxContainer:
	var entry := _diffs[idx]
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)

	var id_edit := LineEdit.new()
	id_edit.text = String(entry.get("id", ""))
	id_edit.placeholder_text = "参数名(如 hair)"
	id_edit.custom_minimum_size = Vector2(190, 40)
	id_edit.add_theme_font_size_override("font_size", 24)
	id_edit.focus_exited.connect(func():
		_diffs[idx]["id"] = id_edit.text.strip_edges()
		_save_draft_json()
	)
	row.add_child(id_edit)

	var name_edit := LineEdit.new()
	name_edit.text = String(entry.get("name", ""))
	name_edit.placeholder_text = "名称(如 头发)"
	name_edit.custom_minimum_size = Vector2(180, 40)
	name_edit.add_theme_font_size_override("font_size", 24)
	name_edit.focus_exited.connect(func():
		_diffs[idx]["name"] = name_edit.text.strip_edges()
		_save_draft_json()
	)
	row.add_child(name_edit)

	var default_opt := OptionButton.new()
	default_opt.custom_minimum_size = Vector2(160, 40)
	default_opt.add_theme_font_size_override("font_size", 24)
	_fill_diff_default_options(idx, default_opt)
	_diff_default_opts[idx] = default_opt
	default_opt.item_selected.connect(func(_i):
		var opts: Array = _diffs[idx]["options"]
		if _i >= 0 and _i < opts.size():
			_diffs[idx]["default"] = int(opts[_i].get("value", 0))
			_save_draft_json()
	)
	row.add_child(default_opt)

	var expand_btn := Button.new()
	var expanded := bool(_diff_expanded.get(idx, false))
	expand_btn.text = "收起" if expanded else "展开"
	expand_btn.custom_minimum_size = Vector2(90, 40)
	expand_btn.add_theme_font_size_override("font_size", 24)
	expand_btn.pressed.connect(func():
		_diff_expanded[idx] = not expanded
		_rebuild_diff_section()
	)
	row.add_child(expand_btn)

	var del_btn := Button.new()
	del_btn.text = "删除"
	del_btn.custom_minimum_size = Vector2(90, 40)
	del_btn.add_theme_font_size_override("font_size", 24)
	del_btn.pressed.connect(func(): _on_remove_diff(idx))
	row.add_child(del_btn)
	box.add_child(row)

	if expanded:
		var opt_box := VBoxContainer.new()
		opt_box.add_theme_constant_override("separation", 4)
		var options: Array = entry.get("options", [])
		for j in options.size():
			opt_box.add_child(_make_diff_option_row(idx, j))
		var add_opt_btn := Button.new()
		add_opt_btn.text = "+ 添加选项"
		add_opt_btn.custom_minimum_size = Vector2(160, 38)
		add_opt_btn.add_theme_font_size_override("font_size", 22)
		add_opt_btn.pressed.connect(func(): _on_add_diff_option(idx))
		opt_box.add_child(add_opt_btn)
		box.add_child(opt_box)

	return box

func _make_diff_option_row(idx: int, opt_idx: int) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)

	var ind := Label.new()
	ind.text = "    "
	ind.add_theme_font_size_override("font_size", 22)
	row.add_child(ind)

	var val_spin := SpinBox.new()
	val_spin.min_value = -99
	val_spin.max_value = 99
	val_spin.step = 1
	val_spin.value = int(_diffs[idx]["options"][opt_idx].get("value", 0))
	val_spin.custom_minimum_size = Vector2(110, 38)
	val_spin.value_changed.connect(func(v):
		_diffs[idx]["options"][opt_idx]["value"] = int(v)
		_save_draft_json()
		_refresh_diff_default_opt(idx)
	)
	row.add_child(val_spin)

	var name_edit := LineEdit.new()
	name_edit.text = String(_diffs[idx]["options"][opt_idx].get("name", ""))
	name_edit.placeholder_text = "开关名(如 短发)"
	name_edit.custom_minimum_size = Vector2(200, 38)
	name_edit.add_theme_font_size_override("font_size", 22)
	name_edit.focus_exited.connect(func():
		_diffs[idx]["options"][opt_idx]["name"] = name_edit.text.strip_edges()
		_save_draft_json()
		_refresh_diff_default_opt(idx)
	)
	row.add_child(name_edit)

	var del_btn := Button.new()
	del_btn.text = "删除"
	del_btn.custom_minimum_size = Vector2(80, 38)
	del_btn.add_theme_font_size_override("font_size", 22)
	del_btn.pressed.connect(func(): _on_remove_diff_option(idx, opt_idx))
	row.add_child(del_btn)
	return row

func _on_add_diff() -> void:
	_diffs.append({ "id": "", "name": "", "default": 0, "options": [{ "value": 0, "name": "" }] })
	_diff_expanded[_diffs.size() - 1] = true
	_rebuild_diff_section()
	_save_draft_json()

func _on_remove_diff(idx: int) -> void:
	if idx < 0 or idx >= _diffs.size():
		return
	_diffs.remove_at(idx)
	_diff_expanded.clear()
	_rebuild_diff_section()
	_save_draft_json()

func _on_add_diff_option(idx: int) -> void:
	var options: Array = _diffs[idx]["options"]
	var next_value := options.size()
	options.append({ "value": next_value, "name": "" })
	_rebuild_diff_section()
	_save_draft_json()

func _on_remove_diff_option(idx: int, opt_idx: int) -> void:
	var options: Array = _diffs[idx]["options"]
	if opt_idx < 0 or opt_idx >= options.size():
		return
	options.remove_at(opt_idx)
	if options.is_empty():
		_diffs[idx]["default"] = 0
	else:
		var still_valid := false
		for o in options:
			if int(o.get("value", 0)) == int(_diffs[idx]["default"]):
				still_valid = true
				break
		if not still_valid:
			_diffs[idx]["default"] = int(options[0].get("value", 0))
	_rebuild_diff_section()
	_save_draft_json()

## 从已加载的模型中挑选参数，快速创建差分
func _on_pick_diff_param() -> void:
	var params := _model_param_values()
	if params.is_empty():
		_show_toast("请先上传 Live2D 模型")
		return
	var ids: Array = params.keys()
	var popup := PopupMenu.new()
	add_child(popup)
	for id in ids:
		popup.add_item(String(id))
	popup.index_pressed.connect(func(index):
		var pid := String(ids[index])
		var val := int(round(float(params[pid])))
		_diffs.append({
			"id": pid,
			"name": pid,
			"default": val,
			"options": [{ "value": val, "name": "默认" }],
		})
		_diff_expanded[_diffs.size() - 1] = true
		popup.queue_free()
		_rebuild_diff_section()
		_save_draft_json()
	)
	popup.popup_centered(Vector2i(520, 720))

## 读取当前模型的参数 { id: value }
func _model_param_values() -> Dictionary:
	var result := {}
	if _l2d_preview == null or not is_instance_valid(_l2d_preview):
		return result
	var node = _l2d_preview.get("model")
	if node == null or not is_instance_valid(node):
		return result
	var params = node.call("get_parameters")
	if not (params is Array):
		return result
	for p in params:
		if p == null:
			continue
		result[String(p.get("id"))] = float(p.get("value"))
	return result

func _l2d_model_abs() -> String:
	if _l2d_model.is_empty():
		return ""
	return _work_dir + _l2d_model

func _on_l2d_model_btn_pressed() -> void:
	AndroidPermissions.request_for_file_pick(func(granted: bool):
		if not granted:
			_show_toast("需要存储权限才能选择文件")
			return
		_file_dialog_purpose = "live2d"
		file_dialog.filters = ["*.zip,*.model3.json,*.moc3 ; Live2D 文件"]
		file_dialog.use_native_dialog = true
		file_dialog.popup_centered(Vector2i(900, 700))
	)

func _on_l2d_motion_btn_pressed() -> void:
	if _l2d_model.is_empty():
		_show_toast("请先上传 Live2D 模型")
		return
	AndroidPermissions.request_for_file_pick(func(granted: bool):
		if not granted:
			_show_toast("需要存储权限才能选择文件")
			return
		_file_dialog_purpose = "l2d_motion"
		file_dialog.filters = ["*.motion3.json ; 动作文件"]
		file_dialog.use_native_dialog = true
		file_dialog.popup_centered(Vector2i(900, 700))
	)

func _on_l2d_expression_btn_pressed(idx: int) -> void:
	if _l2d_model.is_empty():
		_show_toast("请先上传 Live2D 模型")
		return
	AndroidPermissions.request_for_file_pick(func(granted: bool):
		if not granted:
			_show_toast("需要存储权限才能选择文件")
			return
		_file_dialog_purpose = "l2d_exp_%d" % idx
		file_dialog.filters = ["*.exp3.json ; 表情文件"]
		file_dialog.use_native_dialog = true
		file_dialog.popup_centered(Vector2i(900, 700))
	)

func _handle_l2d_model_file(path: String) -> void:
	# 覆盖导入前清空旧的 Live2D 资源
	Live2DModelUtil.clear_live2d_dir(_work_dir)
	_l2d_model = ""
	_l2d_default_motion = ""
	_l2d_expressions.clear()
	_l2d_info = { "motions": [], "expressions": [] }
	var res := Live2DModelUtil.import_bundle(path, _work_dir)
	if not res.get("ok", false):
		_show_toast(String(res.get("message", "Live2D 导入失败")))
		_refresh_l2d_ui()
		return
	_l2d_model = String(res.get("model", ""))
	_l2d_info = res.get("info", { "motions": [], "expressions": [] })
	_auto_fill_l2d(true)
	_refresh_l2d_ui()
	_rebuild_mood_table()
	_preview_load_model()
	_update_preview()
	_save_draft_json()
	_show_toast("Live2D 模型已加载")

## 自动填充默认动作与表情（覆盖已有为空/全部）
func _auto_fill_l2d(fill_all: bool) -> void:
	var motions: Array = _l2d_info.get("motions", [])
	if not motions.is_empty():
		_l2d_default_motion = _rel_to_work(String(motions[0].get("file", "")))
	var exps: Array = _l2d_info.get("expressions", [])
	if exps.is_empty():
		return
	if _l2d_expressions.size() != _mood_rows.size():
		_l2d_expressions.resize(_mood_rows.size())
	var used: Array[int] = []
	for i in _mood_rows.size():
		if not fill_all and not String(_l2d_expressions[i]).is_empty():
			continue
		var mood_name := String(_mood_rows[i]["name"]).to_lower()
		var picked := -1
		for j in exps.size():
			if used.has(j):
				continue
			var exp_name := String(exps[j].get("name", "")).to_lower()
			if not mood_name.is_empty() and (exp_name.contains(mood_name) or mood_name.contains(exp_name)):
				picked = j
				break
		if picked < 0:
			for j in exps.size():
				if not used.has(j):
					picked = j
					break
		if picked >= 0:
			used.append(picked)
			_l2d_expressions[i] = _rel_to_work(String(exps[picked].get("file", "")))
		else:
			_l2d_expressions[i] = ""

func _rel_to_work(abs_path: String) -> String:
	if abs_path.is_empty():
		return ""
	var base := _work_dir.trim_suffix("/") + "/"
	if abs_path.begins_with(base):
		return abs_path.substr(base.length())
	return abs_path

func _handle_l2d_motion_file(path: String) -> void:
	var model_abs := _l2d_model_abs()
	if model_abs.is_empty():
		return
	var rel := Live2DModelUtil.install_default_motion(path, model_abs, _work_dir)
	if rel.is_empty():
		_show_toast("动作文件读取失败")
		return
	_l2d_default_motion = rel
	_refresh_l2d_ui()
	_preview_load_model()
	_save_draft_json()

func _handle_l2d_expression_file(path: String, idx: int) -> void:
	var model_abs := _l2d_model_abs()
	if model_abs.is_empty():
		return
	var rel := Live2DModelUtil.install_expression(path, model_abs, idx + 1, _work_dir)
	if rel.is_empty():
		_show_toast("表情文件读取失败")
		return
	while _l2d_expressions.size() <= idx:
		_l2d_expressions.append("")
	_l2d_expressions[idx] = rel
	_rebuild_mood_table()
	_preview_load_model()
	_save_draft_json()

# ── 立绘表格 ──────────────────────────────────────────────────
func _rebuild_mood_table() -> void:
	for child in mood_table.get_children():
		child.queue_free()
	var is_l2d := _render_mode == "live2d"
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	var cols := [["  序号", 150], ["表情名", 260], ["表情文件(.exp3.json)", 340], ["操作", 120]]
	if not is_l2d:
		cols = [["  序号", 150], ["表情名", 260], ["立绘", 240], ["操作", 120]]
	for col in cols:
		var lbl := Label.new()
		lbl.text = col[0]
		lbl.custom_minimum_size.x = col[1]
		lbl.add_theme_font_size_override("font_size", 22)
		header.add_child(lbl)
	mood_table.add_child(header)
	for i in _mood_rows.size():
		mood_table.add_child(_make_mood_row(i))

func _make_mood_row(idx: int) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = "MoodRow_%d" % idx
	row.add_theme_constant_override("separation", 30)

	var num_lbl := Label.new()
	num_lbl.text = str(idx + 1)
	num_lbl.custom_minimum_size.x = 60
	num_lbl.add_theme_font_size_override("font_size", 22)
	num_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	row.add_child(num_lbl)

	var name_edit := LineEdit.new()
	name_edit.text = _mood_rows[idx]["name"]
	name_edit.custom_minimum_size = Vector2(220, 40)
	name_edit.add_theme_font_size_override("font_size", 32)
	name_edit.text_changed.connect(func(t): _mood_rows[idx]["name"] = t; _save_draft_json())
	row.add_child(name_edit)

	if _render_mode == "live2d":
		var exp_hbox := HBoxContainer.new()
		exp_hbox.custom_minimum_size.x = 300
		exp_hbox.add_theme_constant_override("separation", 8)
		var exp_label := Label.new()
		var exp_rel: String = ""
		if idx < _l2d_expressions.size():
			exp_rel = String(_l2d_expressions[idx])
		exp_label.text = exp_rel.get_file() if not exp_rel.is_empty() else "默认"
		exp_label.custom_minimum_size = Vector2(150, 0)
		exp_label.add_theme_font_size_override("font_size", 22)
		exp_label.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
		exp_hbox.add_child(exp_label)
		var exp_btn := Button.new()
		exp_btn.text = "上传表情"
		exp_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		exp_btn.add_theme_font_size_override("font_size", 24)
		exp_btn.pressed.connect(func(): _on_l2d_expression_btn_pressed(idx))
		exp_hbox.add_child(exp_btn)
		row.add_child(exp_hbox)
	else:
		var img_hbox := HBoxContainer.new()
		img_hbox.custom_minimum_size.x = 160
		img_hbox.add_theme_constant_override("separation", 8)
		var preview := TextureRect.new()
		preview.name = "Preview"
		preview.custom_minimum_size = Vector2(120, 80)
		preview.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
		preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		var file_path: String = _mood_rows[idx]["file"]
		if not file_path.is_empty() and FileAccess.file_exists(file_path):
			preview.texture = _load_texture(file_path)
		img_hbox.add_child(preview)
		var upload_btn := Button.new()
		upload_btn.text = "上传立绘"
		upload_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		upload_btn.add_theme_font_size_override("font_size", 26)
		upload_btn.pressed.connect(func(): _on_mood_image_btn_pressed(idx))
		img_hbox.add_child(upload_btn)
		row.add_child(img_hbox)

	row.add_child(VSeparator.new())
	var op_box := HBoxContainer.new()
	op_box.add_theme_constant_override("separation", 6)
	var del_btn := Button.new()
	del_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	del_btn.text = "删除"
	del_btn.add_theme_font_size_override("font_size", 26)
	del_btn.pressed.connect(func(): _on_mood_delete(idx))
	op_box.add_child(del_btn)
	row.add_child(op_box)

	return row

func _on_add_mood_pressed() -> void:
	_mood_rows.append({"name": "", "file": ""})
	if _render_mode == "live2d":
		_l2d_expressions.append("")
	_rebuild_mood_table()
	_save_draft_json()

func _on_mood_delete(idx: int) -> void:
	if _mood_rows.size() <= 1:
		_show_toast("至少保留一行立绘")
		return
	# 删除该行的图片文件
	var del_path := _work_dir + "%d.png" % (idx + 1)
	if FileAccess.file_exists(del_path):
		DirAccess.open(_work_dir).remove("%d.png" % (idx + 1))
	_mood_rows.remove_at(idx)
	if idx < _l2d_expressions.size():
		_l2d_expressions.remove_at(idx)
	# 把后续图片依次前移重命名（idx+2 -> idx+1, idx+3 -> idx+2, ...）
	var dir := DirAccess.open(_work_dir)
	for i in range(idx + 1, _mood_rows.size() + 1):
		var old_name := "%d.png" % (i + 1)
		var new_name := "%d.png" % i
		if FileAccess.file_exists(_work_dir + old_name):
			dir.rename(old_name, new_name)
		# 更新内存中的路径
		_mood_rows[i - 1]["file"] = _work_dir + new_name if FileAccess.file_exists(_work_dir + new_name) else ""
	_rebuild_mood_table()
	_save_draft_json()

# ── 文件选择 ──────────────────────────────────────────────────
func _on_avatar_btn_pressed() -> void:
	AndroidPermissions.request_for_file_pick(func(granted: bool):
		if not granted:
			_show_toast("需要存储权限才能选择文件")
			return
		_file_dialog_purpose = "avatar"
		file_dialog.filters = ["*.png,*.jpg,*.jpeg,*.webp ; 图片文件"]
		file_dialog.use_native_dialog = true
		file_dialog.popup_centered(Vector2i(900, 700))
	)

func _on_mood_image_btn_pressed(idx: int) -> void:
	AndroidPermissions.request_for_file_pick(func(granted: bool):
		if not granted:
			_show_toast("需要存储权限才能选择文件")
			return
		_file_dialog_purpose = "mood_%d" % idx
		file_dialog.filters = ["*.png,*.jpg,*.jpeg,*.webp ; 图片文件"]
		file_dialog.use_native_dialog = true
		file_dialog.popup_centered(Vector2i(900, 700))
	)

func _on_ref_audio_btn_pressed() -> void:
	AndroidPermissions.request_for_file_pick(func(granted: bool):
		if not granted:
			_show_toast("需要存储权限才能选择文件")
			return
		_file_dialog_purpose = "ref_audio"
		file_dialog.filters = ["*.wav,*.mp3,*.ogg ; 音频文件"]
		file_dialog.use_native_dialog = true
		file_dialog.popup_centered(Vector2i(900, 700))
	)

func _on_file_selected(path: String) -> void:
	if _file_dialog_purpose == "avatar":
		_handle_avatar_file(path)
	elif _file_dialog_purpose == "live2d":
		_handle_l2d_model_file(path)
	elif _file_dialog_purpose == "l2d_motion":
		_handle_l2d_motion_file(path)
	elif _file_dialog_purpose.begins_with("l2d_exp_"):
		var exp_idx := int(_file_dialog_purpose.substr(8))
		_handle_l2d_expression_file(path, exp_idx)
	elif _file_dialog_purpose.begins_with("mood_"):
		var idx := int(_file_dialog_purpose.substr(5))
		_handle_mood_file(path, idx)
	elif _file_dialog_purpose == "ref_audio":
		_handle_ref_audio_file(path)

func _handle_avatar_file(path: String) -> void:
	var ext := path.get_extension().to_lower()
	var src := _work_dir + "avatar_src." + ext
	_copy_file(path, src)
	_crop_source_path = src
	_crop_target_row = -1
	crop_dialog.open_image(src, 1.0)

func _handle_mood_file(path: String, idx: int) -> void:
	var ext := path.get_extension().to_lower()
	var src := _work_dir + "mood_%d_src.%s" % [idx, ext]
	_copy_file(path, src)
	_crop_source_path = src
	_crop_target_row = idx
	crop_dialog.open_image(src, 0.0)

func _handle_ref_audio_file(path: String) -> void:
	var ext := path.get_extension().to_lower()
	# 清理旧的参考音频文件
	var dir := DirAccess.open(_work_dir)
	if dir:
		for f in ["ref.wav", "ref.mp3", "ref.ogg"]:
			if FileAccess.file_exists(_work_dir + f):
				dir.remove(f)
	var dest := _work_dir + "ref." + ext
	_copy_file(path, dest)
	ref_audio_label.text = path.get_file()
	# 参考音频变更，清除该角色的 voice URI 缓存
	_invalidate_voice_cache()
	_save_draft_json()

# ── 裁剪回调 ──────────────────────────────────────────────────
func _on_crop_confirmed(cropped_image: Image) -> void:
	# 删除原始临时文件
	if not _crop_source_path.is_empty() and FileAccess.file_exists(_crop_source_path):
		DirAccess.open(_crop_source_path.get_base_dir()).remove(_crop_source_path.get_file())
	_crop_source_path = ""

	if _crop_target_row == -1:
		cropped_image.resize(150, 150, Image.INTERPOLATE_LANCZOS)
		cropped_image.save_png(_work_dir + "avatar.png")
		avatar_preview.texture = ImageTexture.create_from_image(cropped_image)
	else:
		cropped_image.save_png(_work_dir + "%d.png" % (_crop_target_row + 1))
		_mood_rows[_crop_target_row]["file"] = _work_dir + "%d.png" % (_crop_target_row + 1)
		_rebuild_mood_table()
		if _crop_target_row == 0:
			_update_preview()
	_save_draft_json()

# ── 颜色 ──────────────────────────────────────────────────────
func _on_color_changed(color: Color) -> void:
	_current_color = color
	_save_draft_json()

# ── 参考文本 ──────────────────────────────────────────────────
func _on_ref_text_changed(text: String) -> void:
	var f := FileAccess.open(_work_dir + "ref.txt", FileAccess.WRITE)
	if f:
		f.store_string(text)
		f.close()
	# 参考文本变更，清除该角色的 voice URI 缓存
	_invalidate_voice_cache()
	_save_draft_json()

# ── 语言选择 ──────────────────────────────────────────────────
func _on_language_changed(_index: int) -> void:
	_save_draft_json()

# ── 清除 voice URI 缓存 ───────────────────────────────────────
func _invalidate_voice_cache() -> void:
	var char_id := id_input.text.strip_edges()
	if char_id.is_empty():
		return
	if VoiceUploadManager.get_cached_uri(char_id).is_empty():
		return
	VoiceUploadManager.invalidate_cache(char_id)

# ── ID 校验 ───────────────────────────────────────────────────
func _on_id_changed(_text: String) -> void:
	_validate_id()
	_save_draft_json()

func _validate_id() -> bool:
	var id := id_input.text.strip_edges()
	if id.is_empty():
		id_error.text = "ID 不能为空"
		return false
	if not _id_regex.search(id):
		id_error.text = "ID 只允许字母、数字、下划线"
		return false
	if id in RESERVED_IDS:
		id_error.text = "ID '%s' 是保留关键字" % id
		return false
	# 编辑模式不检查 ID 冲突
	if not _is_edit_mode:
		for base in ["res://characters/", "user://characters/"]:
			if FileAccess.file_exists(base + id + "/" + id + ".json"):
				id_error.text = "ID '%s' 已存在" % id
				return false
	id_error.text = ""
	return true

# ── 暂存（只写 JSON，文件已在 draft 目录） ────────────────────
func _build_char_json(char_id: String) -> Dictionary:
	var mood_names: Array = []
	for m in _mood_rows:
		mood_names.append(m["name"])
	var data := {
		"id": char_id,
		"name": name_input.text.strip_edges(),
		"name_en": name_en_input.text.strip_edges(),
		"color": "#" + _current_color.to_html(false),
		"description": desc_input.text.strip_edges(),
		"prompt": prompt_input.text.strip_edges(),
		"welcome": welcome_input.text.strip_edges(),
		"calib": int(calib_input.value),
		"scale_rate": int(scale_input.value),
		"moods": mood_names,
		"language": language_option.get_item_text(language_option.selected),
	}
	if _render_mode == "live2d":
		var l2d := {
			"model": _l2d_model,
			"default_motion": _l2d_default_motion,
			"expressions": _l2d_expressions.duplicate(),
		}
		var diffs_dict := _build_diffs_dict()
		if not diffs_dict.is_empty():
			l2d["differences"] = diffs_dict
		data["live2d"] = l2d
	return data

## 把 _diffs 转成角色 JSON 里的 differences 结构
func _build_diffs_dict() -> Dictionary:
	var result := {}
	for entry in _diffs:
		var id := String(entry.get("id", "")).strip_edges()
		if id.is_empty():
			continue
		var options: Array = []
		for o in entry.get("options", []):
			options.append({ "value": int(o.get("value", 0)), "name": String(o.get("name", "")) })
		result[id] = {
			"name": String(entry.get("name", "")),
			"default": int(entry.get("default", 0)),
			"options": options,
		}
	return result

func _save_draft_json() -> void:
	var data := _build_char_json(id_input.text.strip_edges())
	var f := FileAccess.open(_work_dir + "draft.json", FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(data, "\t"))
		f.close()

func _load_draft() -> void:
	# 编辑模式优先读取角色原始 JSON
	var path: String
	if _is_edit_mode:
		path = _work_dir + _edit_char_id + ".json"
		if not FileAccess.file_exists(path):
			path = _work_dir + "draft.json"
	else:
		path = _work_dir + "draft.json"
	if not FileAccess.file_exists(path):
		return
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return
	var json := JSON.new()
	if json.parse(f.get_as_text()) != OK:
		f.close()
		return
	f.close()
	var data = json.get_data()
	if not data is Dictionary:
		return

	id_input.text = data.get("id", "")
	name_input.text = data.get("name", "")
	name_en_input.text = data.get("name_en", "")
	desc_input.text = data.get("description", "")
	prompt_input.text = data.get("prompt", "")
	welcome_input.text = data.get("welcome", "")
	calib_input.value = float(data.get("calib", 0))
	scale_input.value = float(data.get("scale_rate", 100))

	var color_str: String = data.get("color", "#ffffff")
	_current_color = Color.from_string(color_str, Color.WHITE)
	color_picker.color = _current_color

	# 恢复头像预览
	for ext: String in ["png", "jpg", "jpeg", "webp"]:
		var ap := _work_dir + "avatar." + ext
		if FileAccess.file_exists(ap):
			avatar_preview.texture = _load_texture(ap)
			break

	# 恢复参考音频标签
	for ext: String in ["wav", "mp3", "ogg"]:
		var ap: String = _work_dir + "ref." + ext
		if FileAccess.file_exists(ap):
			ref_audio_label.text = "ref." + ext
			break

	# 恢复参考文本
	var ref_txt_path := _work_dir + "ref.txt"
	if FileAccess.file_exists(ref_txt_path):
		var rf := FileAccess.open(ref_txt_path, FileAccess.READ)
		if rf:
			ref_text_input.text = rf.get_as_text()
			rf.close()

	# 恢复语言设置
	var lang_text: String = data.get("language", "汉语")
	for i in language_option.item_count:
		if language_option.get_item_text(i) == lang_text:
			language_option.selected = i
			break

	# 恢复立绘行
	var moods_raw = data.get("moods", [])
	if moods_raw is Array and not moods_raw.is_empty():
		_mood_rows.clear()
		for i in moods_raw.size():
			var mood_file := _work_dir + "%d.png" % (i + 1)
			_mood_rows.append({
				"name": moods_raw[i] if moods_raw[i] is String else "",
				"file": mood_file if FileAccess.file_exists(mood_file) else ""
			})
		_rebuild_mood_table()

	# 恢复 Live2D 配置（旧角色没有该字段，自动按普通立绘处理）
	var l2d = data.get("live2d", null)
	_l2d_model = ""
	_l2d_default_motion = ""
	_l2d_expressions.clear()
	_l2d_info = { "motions": [], "expressions": [] }
	_render_mode = "sprite"
	if l2d is Dictionary and not String(l2d.get("model", "")).is_empty():
		_render_mode = "live2d"
		_l2d_model = String(l2d.get("model", ""))
		_l2d_default_motion = String(l2d.get("default_motion", ""))
		var exps = l2d.get("expressions", [])
		if exps is Array:
			for e in exps:
				_l2d_expressions.append(String(e))
		while _l2d_expressions.size() < _mood_rows.size():
			_l2d_expressions.append("")
		var model_abs := _l2d_model_abs()
		if FileAccess.file_exists(model_abs):
			_l2d_info = Live2DModelUtil.read_model_info(model_abs)
		# 恢复差分定义
		_diffs.clear()
		_diff_expanded.clear()
		var diffs_raw = l2d.get("differences", null)
		if diffs_raw is Dictionary:
			for key in diffs_raw:
				var cfg = diffs_raw[key]
				if not (cfg is Dictionary):
					continue
				var opts: Array[Dictionary] = []
				for o in cfg.get("options", []):
					if o is Dictionary:
						opts.append({ "value": int(o.get("value", 0)), "name": String(o.get("name", "")) })
				_diffs.append({
					"id": String(key),
					"name": String(cfg.get("name", "")),
					"default": int(cfg.get("default", 0)),
					"options": opts,
				})
		_rebuild_diff_section()
		_refresh_l2d_ui()
		_rebuild_mood_table()
		_preview_load_model()
	_update_preview()

# ── 重置 ──────────────────────────────────────────────────────
func _on_reset_btn_pressed() -> void:
	_confirm_action = &"reset"
	confirm_dialog.show_dialog("确定要重置所有内容吗？")

# ── 返回 ──────────────────────────────────────────────────────
func _on_back_pressed() -> void:
	if _is_edit_mode:
		_confirm_action = &"back"
		confirm_dialog.show_dialog("放弃所有修改？")
	else:
		get_tree().change_scene_to_file("res://scenes/character_select/character_select.tscn")

# ── 创建 ──────────────────────────────────────────────────────
func _on_create_btn_pressed() -> void:
	if not _validate_all():
		return
	_do_create()

func _on_confirm_dialog_confirmed() -> void:
	match _confirm_action:
		&"reset":
			_do_reset()
		&"create":
			_do_create()
		&"back":
			get_tree().change_scene_to_file("res://scenes/character_select/character_select.tscn")

func _do_reset() -> void:
	id_input.text = ""
	id_error.text = ""
	name_input.text = ""
	name_en_input.text = ""
	desc_input.text = ""
	prompt_input.text = ""
	welcome_input.text = ""
	calib_input.value = 0
	scale_input.value = 100
	_current_color = Color.WHITE
	color_picker.color = Color.WHITE
	avatar_preview.texture = null
	ref_audio_label.text = "未选择"
	_init_default_moods()
	# 重置 Live2D 状态
	_render_mode = "sprite"
	_l2d_model = ""
	_l2d_default_motion = ""
	_l2d_expressions.clear()
	_l2d_info = { "motions": [], "expressions": [] }
	Live2DModelUtil.clear_live2d_dir(_work_dir)
	_diffs.clear()
	_diff_expanded.clear()
	_rebuild_diff_section()
	_refresh_l2d_ui()
	_update_preview()
	# 清空工作目录
	var dir := DirAccess.open(_work_dir)
	if dir:
		dir.list_dir_begin()
		var entry := dir.get_next()
		while entry != "":
			if not dir.current_is_dir():
				dir.remove(entry)
			entry = dir.get_next()

func _validate_all() -> bool:
	if not _validate_id():
		_show_toast("请检查角色 ID")
		return false
	if name_input.text.strip_edges().is_empty():
		_show_toast("角色名不能为空")
		return false
	var has_avatar := false
	for ext in ["png", "jpg", "jpeg", "webp"]:
		if FileAccess.file_exists(_work_dir + "avatar." + ext):
			has_avatar = true
			break
	if not has_avatar:
		_show_toast("请上传头像")
		return false
	if desc_input.text.strip_edges().is_empty():
		_show_toast("描述不能为空")
		return false
	if prompt_input.text.strip_edges().is_empty():
		_show_toast("基础提示词不能为空")
		return false
	if welcome_input.text.strip_edges().is_empty():
		_show_toast("欢迎词不能为空")
		return false
	if _mood_rows.is_empty():
		_show_toast("至少需要一行立绘")
		return false
	if _render_mode == "live2d":
		if _l2d_model.is_empty() or not FileAccess.file_exists(_l2d_model_abs()):
			_show_toast("请上传 Live2D 模型")
			return false
		if not Live2DCharacter.is_available():
			_show_toast("当前设备不支持 Live2D 渲染")
			return false
	var has_ref_audio := false
	for ext in ["wav", "mp3", "ogg"]:
		if FileAccess.file_exists(_work_dir + "ref." + ext):
			has_ref_audio = true
			break
	if has_ref_audio and ref_text_input.text.strip_edges().is_empty():
		_show_toast("上传了参考音频，请填写参考音频文本")
		return false
	return true

func _do_create() -> void:
	var char_id: String = id_input.text.strip_edges()

	# Live2D：把默认动作与表情写入 model3.json
	if _render_mode == "live2d":
		var model_abs := _l2d_model_abs()
		if not model_abs.is_empty() and FileAccess.file_exists(model_abs):
			Live2DModelUtil.patch_model(model_abs, _work_dir, _l2d_default_motion, _l2d_expressions)

	# 写最终 JSON（用真实 id 命名）
	var json_data := _build_char_json(char_id)
	var jf := FileAccess.open(_work_dir + char_id + ".json", FileAccess.WRITE)
	if jf:
		jf.store_string(JSON.stringify(json_data, "\t"))
		jf.close()

	# 删除临时占位文件
	if FileAccess.file_exists(_work_dir + "draft.json"):
		DirAccess.open(_work_dir).remove("draft.json")

	DirAccess.make_dir_recursive_absolute(DEST_BASE)
	var dest_dir := DEST_BASE + char_id

	if _is_edit_mode:
		# 编辑模式：删除原角色文件夹，把 edit 目录内容复制过去
		_delete_dir_recursive(dest_dir)
		DirAccess.make_dir_recursive_absolute(dest_dir + "/")
		Live2DModelUtil.copy_dir(_work_dir, dest_dir + "/")
		# 清空 edit 目录
		_delete_dir_recursive(EDIT_DIR.trim_suffix("/"))
		DirAccess.make_dir_recursive_absolute(EDIT_DIR)
		_show_toast("角色修改成功！")
	else:
		# 创建模式：直接重命名 draft 目录
		var draft_path := DRAFT_DIR.trim_suffix("/")
		var err := DirAccess.rename_absolute(draft_path, dest_dir)
		if err != OK:
			_show_toast("创建失败，无法移动文件夹（错误 %d）" % err)
			return
		DirAccess.make_dir_recursive_absolute(DRAFT_DIR)
		_show_toast("角色创建成功！")

	# await get_tree().create_timer(1.2).timeout
	get_tree().change_scene_to_file("res://scenes/character_select/character_select.tscn")

# ── 工具函数 ──────────────────────────────────────────────────
const PREVIEW_SCALE := 352.0 / 1920.0
const BASE_Y_PREVIEW := 1080.0 * PREVIEW_SCALE  # = 198.0
const OFFSET_Y := -512.0

func _update_preview() -> void:
	var scale_rate: float = scale_input.value / 100.0
	
	# 预览中的缩放值
	var final_scale: float = scale_rate * PREVIEW_SCALE
	preview_sprite.scale = Vector2(final_scale, final_scale)
	
	# 正确的 Y 位置计算
	# 实际 Y = 1080 + calib + (offset.y * scale_rate)
	var actual_y: float = 1080.0 + calib_input.value + (OFFSET_Y * scale_rate)
	# 转换到预览坐标(你问我这个20是哪来的？不知道，但是加上就对了)
	preview_sprite.position.y = 20 + actual_y * PREVIEW_SCALE

	# Live2D 预览优先
	if _render_mode == "live2d" and _l2d_model_preview_ready():
		preview_sprite.texture = null
		preview_sprite.visible = false
		if _l2d_preview:
			var bottom_y := (1080.0 + calib_input.value) * PREVIEW_SCALE
			_l2d_preview.call("apply_placement", 176.0, bottom_y, scale_rate, PREVIEW_SCALE)
		return
	preview_sprite.visible = true
	_clear_l2d_preview()

	# 加载纹理
	var first_file := ""
	if not _mood_rows.is_empty():
		first_file = _mood_rows[0].get("file", "")
	if not first_file.is_empty() and FileAccess.file_exists(first_file):
		preview_sprite.texture = _load_texture(first_file)
	else:
		preview_sprite.texture = null

func _l2d_model_preview_ready() -> bool:
	return _l2d_preview != null and is_instance_valid(_l2d_preview)

func _preview_load_model() -> void:
	_clear_l2d_preview()
	if _render_mode != "live2d":
		return
	if _l2d_model.is_empty() or not FileAccess.file_exists(_l2d_model_abs()):
		return
	if not Live2DCharacter.is_available():
		return
	var preview_viewport := preview_sprite.get_parent()
	if preview_viewport == null:
		return
	var l2d := Live2DCharacter.new()
	if l2d == null:
		return
	l2d.z_index = -100
	_l2d_preview = l2d
	preview_viewport.add_child(l2d)
	var data := { "id": id_input.text.strip_edges(), "live2d": {
		"model": _l2d_model_abs(),
		"default_motion": _work_dir + _l2d_default_motion if not _l2d_default_motion.is_empty() else "",
		"expressions": _l2d_expressions.duplicate(),
	} }
	if not l2d.call("load_character", data):
		_clear_l2d_preview()
		return
	l2d.call("set_mood", 1)
	_update_preview()

func _clear_l2d_preview() -> void:
	if _l2d_preview != null and is_instance_valid(_l2d_preview):
		_l2d_preview.queue_free()
	_l2d_preview = null


func _copy_file(src: String, dst: String) -> void:
	var data := FileAccess.get_file_as_bytes(src)
	if data.is_empty():
		push_warning("CharacterCreate: 无法读取文件 " + src)
		return
	var f := FileAccess.open(dst, FileAccess.WRITE)
	if f:
		f.store_buffer(data)
		f.close()

func _load_texture(path: String) -> ImageTexture:
	var img := Image.new()
	if img.load(path) != OK:
		return null
	return ImageTexture.create_from_image(img)

func _show_toast(msg: String) -> void:
	toast_label.text = msg
	toast_label.visible = true
	await get_tree().create_timer(2.5).timeout
	toast_label.visible = false
