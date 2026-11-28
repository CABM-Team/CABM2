## Live2DCharacter.gd
## Live2D 角色渲染封装（依赖 GDCubism 扩展）
## - 自动加载角色目录下的 model3.json
## - 循环播放默认动作
## - 按表情序号切换 .exp3.json 表情
## - 鼠标跟随视线（以眼睛为中心，识别 part/mesh 名称中的 eye 关键词，失败则回退模型中心）

class_name Live2DCharacter
extends Node2D

# 与普通立绘一致的参考高度（普通立绘为 1024x1024）
const REF_PIXEL_HEIGHT := 1024.0
# 视线方向计算的归一化半径（相对模型宽度）
const GAZE_RADIUS_RATIO := 0.75

const EYE_KEYWORDS := [
	"eye", "eyes", "iris", "pupil", "eyeball",
	"眼", "目", "瞳", "眸",
]

# 模型根节点（GDCubismUserModel，未安装扩展时为 null）
var model: Node2D = null
var _target_effect: Node = null
# 口型参数（模型没有时保持为 null，自动忽略）
var _param_mouth_open: Object = null
var _param_mouth_form: Object = null
var _lip_active := false
var _lip_time := 0.0
var _lip_open := 0.0
# 差分：参数名 -> GDCubismParameter
var _diff_params: Dictionary = {}

var _char_id := ""
var _char_dir := ""
var _canvas_size := Vector2(1024.0, 2048.0)
var _content_rect := Rect2()
var _base_scale := 1.0
var _scale_rate := 1.0
var _mood_index := 0
var _expressions: Array = []
var _motion_group := ""
var _motion_no := 0
var _eye_local := Vector2.ZERO
var _eye_found := false
var _loaded := false

## GDCubism 扩展是否可用
static var _probe_done := false

static func is_available() -> bool:
	return ClassDB.class_exists("GDCubismUserModel")

## 角色是否使用 Live2D 模式
static func uses_live2d(char_data: Dictionary) -> bool:
	var l2d = char_data.get("live2d", null)
	if not (l2d is Dictionary):
		return false
	return not String(l2d.get("model", "")).is_empty()

## 解析角色目录内的相对路径（也支持直接传入 user:// / res:// 绝对路径）
static func resolve_char_file(char_id: String, relative: String) -> String:
	if relative.is_empty():
		return ""
	if relative.begins_with("user://") or relative.begins_with("res://"):
		return relative if FileAccess.file_exists(relative) else ""
	if char_id.is_empty():
		return ""
	for base in ["user://characters/", "res://characters/"]:
		var p: String = base + char_id + "/" + relative
		if FileAccess.file_exists(p):
			return p
	return ""

## 加载角色（失败返回 false）
func load_character(char_data: Dictionary) -> bool:
	clear_model()
	_char_id = String(char_data.get("id", ""))
	_expressions = []
	var l2d = char_data.get("live2d", null)
	if not (l2d is Dictionary):
		return false
	var exps = l2d.get("expressions", [])
	if exps is Array:
		_expressions = exps

	var model_path := resolve_char_file(_char_id, String(l2d.get("model", "")))
	if model_path.is_empty():
		print("[Live2D] 模型路径解析失败：id=%s model=%s" % [
			_char_id, String(l2d.get("model", ""))
		])
		return false
	if not is_available():
		print("[Live2D] GDCubism 扩展不可用（ClassDB 中没有 GDCubismUserModel）")
		_probe_extensions()
		return false

	var model_script = ClassDB.instantiate("GDCubismUserModel")
	if model_script == null:
		print("[Live2D] GDCubismUserModel 实例化失败")
		return false
	model = model_script as Node2D
	if model == null:
		print("[Live2D] GDCubismUserModel 不是 Node2D")
		return false
	model.name = "Live2DModel"
	model.set("load_motions", true)
	model.set("load_expressions", true)

	# 视线与眨眼效果需要在模型初始化前挂载
	var blink = ClassDB.instantiate("GDCubismEffectEyeBlink")
	if blink is Node:
		model.add_child(blink)
	_target_effect = ClassDB.instantiate("GDCubismEffectTargetPoint")
	if _target_effect is Node:
		model.add_child(_target_effect)

	add_child(model)
	model.set("assets", model_path)

	var info = model.call("get_canvas_info")
	if not (info is Dictionary) or not info.has("size_in_pixels"):
		print("[Live2D] 模型加载失败（get_canvas_info 为空）：%s" % model_path)
		_dump_model_dir(model_path)
		clear_model()
		return false
	print("[Live2D] 模型加载成功：%s" % model_path)

	_loaded = true
	_measure_model()
	_calc_gaze_center()
	_setup_lip_sync()
	_setup_difference_params(char_data)
	_play_idle_motion()
	set_mood(_mood_index)
	apply_differences(default_differences(char_data))
	return true

func is_loaded() -> bool:
	return _loaded and model != null and is_instance_valid(model)

## 扩展不可用时打印已加载的 GDExtension 与 Cubism 相关类（只打印一次）
static func _probe_extensions() -> void:
	if _probe_done:
		return
	_probe_done = true
	var mgr = Engine.get_singleton("GDExtensionManager")
	if mgr != null and mgr.has_method("get_loaded_extensions"):
		print("[Live2D] 已加载扩展：", mgr.call("get_loaded_extensions"))
	else:
		print("[Live2D] 无法获取 GDExtensionManager")
	var names: Array = []
	for c in ClassDB.get_class_list():
		if String(c).to_lower().contains("cubism"):
			names.append(c)
	print("[Live2D] ClassDB 中的 Cubism 类：", names)
	print("[Live2D] CosineCalculator 存在：", ClassDB.class_exists("CosineCalculator"))

## 加载失败时输出模型目录信息，便于定位资源缺失
func _dump_model_dir(model_path: String) -> void:
	var dir_path := model_path.get_base_dir()
	print("[Live2D] 模型目录：%s（存在=%s）" % [dir_path, DirAccess.dir_exists_absolute(dir_path)])
	var dir := DirAccess.open(dir_path)
	if dir == null:
		print("[Live2D] 无法打开模型目录")
		return
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		var full := dir_path.path_join(entry)
		var size := -1
		if not dir.current_is_dir():
			var f := FileAccess.open(full, FileAccess.READ)
			if f != null:
				size = f.get_length()
				f.close()
		print("[Live2D]   %s (%d)" % [entry, size])
		entry = dir.get_next()
	dir.list_dir_end()
	print("[Live2D] model3.json 可读字节数=%d" % FileAccess.get_file_as_bytes(model_path).size())

func clear_model() -> void:
	if model != null and is_instance_valid(model):
		if model.get_parent() == self:
			remove_child(model)
		model.queue_free()
	model = null
	_target_effect = null
	_param_mouth_open = null
	_param_mouth_form = null
	_diff_params.clear()
	_lip_active = false
	_lip_open = 0.0
	_loaded = false
	_eye_found = false
	_mood_index = 0

## 应用位置与缩放（bottom_y 为模型内容底部所在 Y，center_x 为水平中心）
func apply_placement(center_x: float, bottom_y: float, scale_rate: float, extra_scale: float = 1.0) -> void:
	if model == null:
		return
	_scale_rate = scale_rate
	var content_h := maxf(_content_rect.size.y, 1.0)
	_base_scale = REF_PIXEL_HEIGHT / content_h
	var s := _base_scale * scale_rate * extra_scale
	model.scale = Vector2(s, s)
	model.position = Vector2(
		center_x - _content_rect.get_center().x * s,
		bottom_y - _content_rect.end.y * s
	)

## 循环播放默认动作
func _play_idle_motion() -> void:
	if model == null:
		return
	_motion_group = ""
	_motion_no = 0
	# 优先使用自定义默认动作（上传时已写入 CBMIdle 组）
	var motions = model.call("get_motions")
	if motions is Dictionary and motions.has("CBMIdle"):
		_motion_group = "CBMIdle"
		_motion_no = 0
	elif motions is Dictionary and not motions.is_empty():
		for group in motions:
			if int(motions[group]) > 0:
				_motion_group = String(group)
				_motion_no = 0
				break
	if _motion_group.is_empty():
		return
	# PRIORITY_IDLE = 1
	model.call("start_motion_loop", _motion_group, _motion_no, 1, true, true)

## 切换表情（mood_index 从 1 开始；0 或未配置则恢复默认）
func set_mood(mood_index: int) -> void:
	_mood_index = mood_index
	if model == null:
		return
	var exp_id := ""
	if mood_index >= 1 and mood_index <= _expressions.size():
		var rel := String(_expressions[mood_index - 1])
		if not rel.is_empty():
			exp_id = "cbm_mood_%d" % mood_index
	if exp_id.is_empty():
		model.call("stop_expression")
		return
	var available = model.call("get_expressions")
	if available is Array and available.has(exp_id):
		model.call("start_expression", exp_id)
	else:
		model.call("stop_expression")

## ── 口型同步 ─────────────────────────────────────────────────
## 缓存 ParamMouthOpenY / ParamMouthForm（模型没有则忽略）
func _setup_lip_sync() -> void:
	_param_mouth_open = null
	_param_mouth_form = null
	if model == null:
		return
	var params = model.call("get_parameters")
	if not (params is Array):
		return
	for p in params:
		if p == null:
			continue
		var pid := String(p.get("id"))
		if pid == "ParamMouthOpenY":
			_param_mouth_open = p
		elif pid == "ParamMouthForm":
			_param_mouth_form = p

func has_lip_sync() -> bool:
	return _param_mouth_open != null or _param_mouth_form != null

func is_lip_active() -> bool:
	return _lip_active

## 播放语音时驱动口型（hold 优先级高于表情）
func update_lip_sync(delta: float, amplitude: float) -> void:
	if not has_lip_sync():
		return
	_lip_active = true
	_lip_time += delta
	var target := amplitude * (0.85 + 0.15 * sin(_lip_time * 13.0))
	_lip_open = lerpf(_lip_open, clampf(target, 0.0, 1.0), clampf(delta * 18.0, 0.0, 1.0))
	var form := clampf(0.25 * sin(_lip_time * 1.9), -0.5, 0.5)
	if _param_mouth_open != null:
		_param_mouth_open.set("hold", true)
		_param_mouth_open.set("value", _lip_open)
	if _param_mouth_form != null:
		_param_mouth_form.set("hold", true)
		_param_mouth_form.set("value", form)

## 播放结束，恢复表情对嘴部的控制
func stop_lip_sync() -> void:
	_lip_active = false
	_lip_open = 0.0
	if _param_mouth_open != null:
		_param_mouth_open.set("hold", false)
		_param_mouth_open.call("reset")
	if _param_mouth_form != null:
		_param_mouth_form.set("hold", false)
		_param_mouth_form.call("reset")

## ── 差分（部件切换参数）────────────────────────────────────────
## 读取角色配置里的差分默认值 { 参数名: 默认值 }
static func default_differences(char_data: Dictionary) -> Dictionary:
	var result := {}
	var l2d = char_data.get("live2d", null)
	if not (l2d is Dictionary):
		return result
	var diffs = l2d.get("differences", null)
	if not (diffs is Dictionary):
		return result
	for key in diffs:
		var cfg = diffs[key]
		if cfg is Dictionary:
			result[String(key)] = int(cfg.get("default", 0))
	return result

func _setup_difference_params(char_data: Dictionary) -> void:
	_diff_params.clear()
	var l2d = char_data.get("live2d", null)
	if not (l2d is Dictionary):
		return
	var diffs = l2d.get("differences", null)
	if not (diffs is Dictionary) or diffs.is_empty():
		return
	var params = model.call("get_parameters")
	if not (params is Array):
		return
	var by_id := {}
	for p in params:
		if p != null:
			by_id[String(p.get("id"))] = p
	for key in diffs:
		var pid := String(key)
		if by_id.has(pid):
			_diff_params[pid] = by_id[pid]

## 应用差分 { 参数名: 数值 }（hold 优先级，保持到下次切换）
func apply_differences(diffs: Dictionary) -> void:
	for key in diffs:
		var p = _diff_params.get(String(key))
		if p == null:
			continue
		p.set("hold", true)
		p.set("value", float(diffs[key]))

## 鼠标视线跟随
func update_gaze(global_mouse: Vector2) -> void:
	if model == null or _target_effect == null:
		return
	var eye_pos := model.to_global(_eye_local)
	var radius := maxf(_content_rect.size.x * model.scale.x * GAZE_RADIUS_RATIO, 1.0)
	var dir := (global_mouse - eye_pos) / radius
	# 屏幕坐标 Y 向下，而视线参数 Y 向上，需要取反
	_target_effect.call("set_target", Vector2(clampf(dir.x, -1.0, 1.0), clampf(-dir.y, -1.0, 1.0)))

## 整身色调（群聊中非发言角色变暗）
func set_tint(color: Color) -> void:
	if model == null:
		return
	for child in model.get_children():
		if child is CanvasItem:
			child.modulate = color

## 读取模型画布尺寸与内容包围盒（用于与普通立绘保持一致的视觉高度）
func _measure_model() -> void:
	var info = model.call("get_canvas_info")
	if info is Dictionary and info.has("size_in_pixels"):
		_canvas_size = info["size_in_pixels"]
	if _canvas_size.y <= 0.0:
		_canvas_size = Vector2(1024.0, 2048.0)

	var found := false
	var rect := Rect2()
	var meshes = model.call("get_meshes")
	if meshes is Dictionary:
		for name in meshes:
			var mesh_node = meshes[name]
			if not (mesh_node is MeshInstance2D):
				continue
			var mesh_res = (mesh_node as MeshInstance2D).mesh
			if mesh_res == null:
				continue
			var aabb: AABB = mesh_res.get_aabb()
			if aabb.size == Vector3.ZERO:
				continue
			var r := Rect2(Vector2(aabb.position.x, aabb.position.y), Vector2(aabb.size.x, aabb.size.y))
			rect = r if not found else rect.merge(r)
			found = true
	if not found:
		# 回退：以画布为内容范围（原点为画布底部中心）
		rect = Rect2(-_canvas_size.x * 0.5, -_canvas_size.y, _canvas_size.x, _canvas_size.y)
	_content_rect = rect
	_base_scale = REF_PIXEL_HEIGHT / maxf(rect.size.y, 1.0)

## 计算眼睛中心（模型局部坐标；失败则回退内容中心偏上）
func _calc_gaze_center() -> void:
	_eye_local = Vector2(_content_rect.get_center().x, _content_rect.position.y + _content_rect.size.y * 0.16)
	_eye_found = false
	if model == null:
		return
	var meshes = model.call("get_meshes")
	if not (meshes is Dictionary):
		return
	var found := false
	var rect := Rect2()
	for name in meshes:
		var lname := String(name).to_lower()
		var matched := false
		for kw in EYE_KEYWORDS:
			if lname.contains(kw):
				matched = true
				break
		if not matched:
			continue
		var mesh_node = meshes[name]
		if not (mesh_node is MeshInstance2D):
			continue
		var mesh_res = (mesh_node as MeshInstance2D).mesh
		if mesh_res == null:
			continue
		var aabb: AABB = mesh_res.get_aabb()
		if aabb.size == Vector3.ZERO:
			continue
		var r := Rect2(Vector2(aabb.position.x, aabb.position.y), Vector2(aabb.size.x, aabb.size.y))
		rect = r if not found else rect.merge(r)
		found = true
	if found:
		_eye_local = rect.get_center()
		_eye_found = true
