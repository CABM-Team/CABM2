## ConfigManager.gd
## 全局配置管理，负责读写 API Key 等用户配置
## AutoLoad 单例

extends Node

const CONFIG_PATH := "user://config.cfg"

var _config := ConfigFile.new()

# 默认配置
var defaults := {
	# 对话模型
	"chat_api_key": "",
	"chat_api_base_url": "https://api.siliconflow.cn/v1",
	"chat_model": "deepseek-ai/DeepSeek-V3.2",
	# 决策模型
	"option_api_key": "",
	"option_api_base_url": "https://api.siliconflow.cn/v1",
	"option_model": "Qwen/Qwen3-8B",
	# 语音（TTS）模型
	"tts_api_key": "",
	"tts_api_base_url": "https://api.siliconflow.cn/v1",
	"tts_model": "FunAudioLLM/CosyVoice2-0.5B",
	# 嵌入模型（知识库）
	"embed_api_key": "",
	"embed_api_base_url": "https://api.siliconflow.cn/v1",
	"embed_model": "BAAI/bge-m3",
	# 聊天设置
	"username": "用户",
	"max_context_chars": 2000,
	"auto_play_tts": true,
	"enable_option_generation": true,
	# 功能开关（用户不可见）
	"max_history_length": 200,
	"enable_tts": true,
	# 内置密钥
	"use_builtin_key": false,
	# 窗口显示
	"window_fullscreen": true,
	"window_width": 1920,
	"window_height": 1080,
	# 自定义请求体（额外参数，不含 model/messages 等必填字段）
	"chat_body_extra": {
		"max_tokens": 4096,
		"temperature": 0.9,
		"enable_thinking": false,
		"stream": true,
		"response_format": {"type": "json_object"},
	},
	"option_body_extra": {
		"max_tokens": 64,
		"temperature": 0.3,
		"enable_thinking": false,
		"stream": false,
	},
	"tts_body_extra": {
		"response_format": "mp3",
		"stream": true,
	},
	"embed_body_extra": {
		"encoding_format": "float",
	},
}

func _ready() -> void:
	_load()
	_apply_platform_stretch()
	apply_window_settings()

## 平台显示策略：桌面铺满（expand），移动端保持 16:9 黑边（keep）
func _apply_platform_stretch() -> void:
	var win := get_window()
	if win == null:
		return
	win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP if _is_mobile() \
		else Window.CONTENT_SCALE_ASPECT_EXPAND

static func _is_mobile() -> bool:
	return OS.get_name() == "Android" or OS.get_name() == "iOS"

func _load() -> void:
	_config.load(CONFIG_PATH)  # 首次运行时文件不存在，不写入默认值，保持空白

func _save() -> void:
	for key in defaults:
		if not _config.has_section_key("app", key):
			_config.set_value("app", key, defaults[key])
	_config.save(CONFIG_PATH)

func get_value(key: String) -> Variant:
	return _config.get_value("app", key, defaults.get(key))

func set_value(key: String, value: Variant) -> void:
	_config.set_value("app", key, value)
	_config.save(CONFIG_PATH)

## 应用窗口显示配置（手机平台不调整窗口尺寸）
func apply_window_settings() -> void:
	apply_window(
		bool(get_value("window_fullscreen")),
		int(get_value("window_width")),
		int(get_value("window_height"))
	)

## 应用指定的窗口参数，不写入配置
func apply_window(fullscreen: bool, width: int, height: int) -> void:
	if _is_mobile():
		return
	var win := get_window()
	if win == null:
		return
	if fullscreen:
		win.mode = Window.MODE_FULLSCREEN
		return
	win.mode = Window.MODE_WINDOWED
	var size := Vector2i(width, height)
	win.size = size
	var screen := DisplayServer.screen_get_usable_rect(win.current_screen)
	win.position = screen.position + (screen.size - size) / 2

func is_configured() -> bool:
	return get_value("chat_api_key") != ""

## 是否首次运行（从未保存过 chat_api_key，且未启用内置密钥）
func is_first_run() -> bool:
	if get_value("use_builtin_key"):
		return false
	return not _config.has_section_key("app", "chat_api_key")

## 获取有效值：若启用内置密钥，对 API key / URL / model / max_context_chars 返回内置值
func get_effective_value(key: String) -> Variant:
	if get_value("use_builtin_key"):
		match key:
			"chat_api_key", "option_api_key", "tts_api_key", "embed_api_key":
				return BuiltinKeyManager.get_builtin_key()
			"chat_api_base_url", "option_api_base_url", "tts_api_base_url", "embed_api_base_url":
				return defaults["chat_api_base_url"]
			"chat_model":
				return defaults["chat_model"]
			"option_model":
				return defaults["option_model"]
			"tts_model":
				return defaults["tts_model"]
			"embed_model":
				return defaults["embed_model"]
			"max_context_chars":
				return mini(get_value("max_context_chars"), 2000)
	return get_value(key)

## 递归将字典中的整数浮点数（如 4096.0）转为真正的整数（4096）
static func normalize_number_types(data: Variant) -> Variant:
	if data is Dictionary:
		var result := {}
		for key in data:
			result[key] = normalize_number_types(data[key])
		return result
	elif data is Array:
		var result := []
		for item in data:
			result.append(normalize_number_types(item))
		return result
	elif data is float:
		if data == floor(data) and abs(data) < 9007199254740992.0:
			return int(data)
	return data
