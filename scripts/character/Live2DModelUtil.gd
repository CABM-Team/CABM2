## Live2DModelUtil.gd
## Live2D 资源处理工具：解包上传件、读取 model3.json、写入动作/表情条目

class_name Live2DModelUtil

const LIVE2D_DIR := "live2d"
const IDLE_GROUP := "CBMIdle"
const EXPRESSION_PREFIX := "cbm_mood_"

## 上传 Live2D 资源到角色工作目录
## 支持：.zip 压缩包、.model3.json、.moc3（需与 model3.json 同目录）
## 返回 { ok: bool, message: String, model: String(相对角色目录的路径), info: Dictionary }
static func import_bundle(src_path: String, work_dir: String) -> Dictionary:
	var ext := src_path.get_extension().to_lower()
	var live2d_root := work_dir + LIVE2D_DIR + "/"
	var dest_dir := ""
	match ext:
		"zip":
			dest_dir = live2d_root
			var err := _extract_zip(src_path, dest_dir)
			if err != OK:
				return { "ok": false, "message": "解压失败（错误 %d）" % err }
		"json":
			if not src_path.ends_with(".model3.json"):
				return { "ok": false, "message": "请选择 .model3.json 或 .zip 文件" }
			dest_dir = live2d_root + src_path.get_base_dir().get_file() + "/"
			_copy_dir_recursive(src_path.get_base_dir(), dest_dir)
		"moc3":
			# moc3 本身无法独立使用，尝试使用同目录下的 model3.json
			var model_path := _find_first_model3(src_path.get_base_dir())
			if model_path.is_empty():
				return { "ok": false, "message": "moc3 需要与 model3.json、贴图一起上传，建议打包为 zip" }
			dest_dir = live2d_root + model_path.get_base_dir().get_file() + "/"
			_copy_dir_recursive(src_path.get_base_dir(), dest_dir)
		_:
			return { "ok": false, "message": "不支持的文件类型：." + ext }

	var model_abs := _find_first_model3(dest_dir)
	if model_abs.is_empty():
		_remove_dir_recursive(dest_dir)
		return { "ok": false, "message": "未找到 .model3.json，请确认压缩包内容完整" }

	var rel := _relative_to(model_abs, work_dir)
	return {
		"ok": true,
		"message": "已加载模型",
		"model": rel,
		"info": read_model_info(model_abs),
	}

## 读取 model3.json 中的动作与表情列表
static func read_model_info(model_abs: String) -> Dictionary:
	var result := { "motions": [], "expressions": [] }
	var data := _read_json(model_abs)
	if data.is_empty():
		return result
	var model_dir := model_abs.get_base_dir()
	var refs = data.get("FileReferences", {})
	if not (refs is Dictionary):
		return result

	var motions = refs.get("Motions", {})
	if motions is Dictionary:
		for group in motions:
			var entries = motions[group]
			if not (entries is Array):
				continue
			for entry in entries:
				if not (entry is Dictionary):
					continue
				var file := String(entry.get("File", ""))
				if file.is_empty():
					continue
				result["motions"].append({
					"group": String(group),
					"file": model_dir.path_join(file),
				})

	var expressions = refs.get("Expressions", [])
	if expressions is Array:
		for entry in expressions:
			if not (entry is Dictionary):
				continue
			var file := String(entry.get("File", ""))
			if file.is_empty():
				continue
			result["expressions"].append({
				"name": String(entry.get("Name", "")),
				"file": model_dir.path_join(file),
			})
	return result

## 将 .motion3.json 复制到模型目录，返回相对角色目录的路径
static func install_default_motion(motion_src: String, model_abs: String, work_dir: String) -> String:
	var model_dir := model_abs.get_base_dir()
	var dest := model_dir.path_join("cbm_idle.motion3.json")
	if not _copy_file(motion_src, dest):
		return ""
	return _relative_to(dest, work_dir)

## 将 .exp3.json 复制到模型目录，返回相对角色目录的路径
static func install_expression(exp_src: String, model_abs: String, mood_index: int, work_dir: String) -> String:
	var model_dir := model_abs.get_base_dir()
	var dest := model_dir.path_join("%s%d.exp3.json" % [EXPRESSION_PREFIX, mood_index])
	if not _copy_file(exp_src, dest):
		return ""
	return _relative_to(dest, work_dir)

## 把默认动作与表情写进 model3.json
## expressions: 与 mood 行对齐的数组，元素为相对角色目录的路径或空字符串
static func patch_model(model_abs: String, work_dir: String, default_motion: String, expressions: Array) -> bool:
	var data := _read_json(model_abs)
	if data.is_empty():
		return false
	var model_dir := model_abs.get_base_dir()
	var refs = data.get("FileReferences", {})
	if not (refs is Dictionary):
		refs = {}

	var motions = refs.get("Motions", {})
	if not (motions is Dictionary):
		motions = {}
	if not default_motion.is_empty():
		var motion_abs := work_dir.path_join(default_motion)
		if FileAccess.file_exists(motion_abs):
			var entry := {
				"File": _relative_to(motion_abs, model_dir),
				"FadeInTime": 1.0,
				"FadeOutTime": 1.0,
			}
			motions[IDLE_GROUP] = [entry]
	refs["Motions"] = motions

	var exps = refs.get("Expressions", [])
	if not (exps is Array):
		exps = []
	# 清除旧的自动表情条目
	var kept: Array = []
	for entry in exps:
		if not (entry is Dictionary):
			continue
		var name := String(entry.get("Name", ""))
		if name.begins_with(EXPRESSION_PREFIX):
			continue
		kept.append(entry)
	for i in expressions.size():
		var rel := String(expressions[i])
		if rel.is_empty():
			continue
		var exp_abs := work_dir.path_join(rel)
		if not FileAccess.file_exists(exp_abs):
			continue
		kept.append({
			"Name": "%s%d" % [EXPRESSION_PREFIX, i + 1],
			"File": _relative_to(exp_abs, model_dir),
		})
	refs["Expressions"] = kept
	data["FileReferences"] = refs

	return _write_json(model_abs, data)

## 递归查找目录下的 model3.json
static func find_model3(dir_path: String) -> String:
	if dir_path.is_empty():
		return ""
	return _find_first_model3(dir_path)

## 删除 Live2D 目录
static func clear_live2d_dir(work_dir: String) -> void:
	_remove_dir_recursive(work_dir + LIVE2D_DIR)

## 递归复制目录（跳过 .import 与隐藏文件）
static func copy_dir(src_dir: String, dst_dir: String) -> void:
	_copy_dir_recursive(src_dir.trim_suffix("/"), dst_dir.trim_suffix("/"))

# ── 内部实现 ──────────────────────────────────────────────────
static func _extract_zip(zip_path: String, dest_dir: String) -> int:
	var reader := ZIPReader.new()
	if reader.open(zip_path) != OK:
		return ERR_CANT_OPEN
	var files := reader.get_files()
	for f in files:
		if f.ends_with("/") or f.begins_with("__MACOSX") or f.begins_with("."):
			continue
		if f.get_file().begins_with(".") or f.ends_with(".import"):
			continue
		var out_path := dest_dir.path_join(f)
		DirAccess.make_dir_recursive_absolute(out_path.get_base_dir())
		var bytes := reader.read_file(f)
		var out := FileAccess.open(out_path, FileAccess.WRITE)
		if out == null:
			reader.close()
			return ERR_CANT_CREATE
		out.store_buffer(bytes)
		out.close()
	reader.close()
	return OK

static func _find_first_model3(dir_path: String) -> String:
	for f in _list_files_recursive(dir_path):
		if f.to_lower().ends_with(".model3.json"):
			return f
	return ""

static func _list_files_recursive(dir_path: String) -> Array[String]:
	var result: Array[String] = []
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return result
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if entry.begins_with("."):
			entry = dir.get_next()
			continue
		var full := dir_path.path_join(entry)
		if dir.current_is_dir():
			result.append_array(_list_files_recursive(full))
		else:
			result.append(full)
		entry = dir.get_next()
	return result

static func _copy_dir_recursive(src_dir: String, dst_dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dst_dir)
	var dir := DirAccess.open(src_dir)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if not entry.begins_with(".") and not entry.ends_with(".import"):
			var src := src_dir.path_join(entry)
			var dst := dst_dir.path_join(entry)
			if dir.current_is_dir():
				_copy_dir_recursive(src, dst)
			else:
				_copy_file(src, dst)
		entry = dir.get_next()

static func _copy_file(src: String, dst: String) -> bool:
	var data := FileAccess.get_file_as_bytes(src)
	if data.is_empty():
		return false
	DirAccess.make_dir_recursive_absolute(dst.get_base_dir())
	var f := FileAccess.open(dst, FileAccess.WRITE)
	if f == null:
		return false
	f.store_buffer(data)
	f.close()
	return true

static func _remove_dir_recursive(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if not entry.begins_with("."):
			var full := path.path_join(entry)
			if dir.current_is_dir():
				_remove_dir_recursive(full)
				DirAccess.remove_absolute(full)
			else:
				DirAccess.remove_absolute(full)
		entry = dir.get_next()
	DirAccess.remove_absolute(path)

static func _relative_to(abs_path: String, base_dir: String) -> String:
	var base := base_dir.trim_suffix("/") + "/"
	if abs_path.begins_with(base):
		return abs_path.substr(base.length())
	return abs_path

static func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var text := f.get_as_text()
	f.close()
	var json := JSON.new()
	if json.parse(text) != OK:
		return {}
	var data = json.get_data()
	return data if data is Dictionary else {}

static func _write_json(path: String, data: Dictionary) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(data, "\t"))
	f.close()
	return true
