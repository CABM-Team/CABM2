## ConfirmDialog.gd
## 通用确认对话框，带全屏半透明遮罩
## 信号：confirmed / cancelled

extends Control

signal confirmed
signal cancelled

@onready var overlay: ColorRect     = $Overlay
@onready var panel: PanelContainer  = $Panel
@onready var label: Label           = $Panel/VBox/ConfirmLabel
@onready var confirm_btn: Button    = $Panel/VBox/ButtonBox/ConfirmButton
@onready var cancel_btn: Button     = $Panel/VBox/ButtonBox/CancelButton

const CANCEL_TEXT := "取消"

var _countdown_left := 0.0

func _ready() -> void:
	set_process(false)
	confirm_btn.pressed.connect(_on_confirm)
	cancel_btn.pressed.connect(_on_cancel)
	overlay.gui_input.connect(_on_overlay_input)

## 设置提示文字后显示对话框
func show_dialog(message: String = "") -> void:
	_stop_countdown()
	if not message.is_empty():
		label.text = message
	visible = true

## 显示带倒计时的确认框，倒计时结束视为取消
func show_countdown(message: String, seconds: float) -> void:
	if not message.is_empty():
		label.text = message
	_countdown_left = seconds
	set_process(true)
	visible = true

func _process(delta: float) -> void:
	if not visible or _countdown_left <= 0.0:
		return
	_countdown_left -= delta
	if _countdown_left <= 0.0:
		_on_cancel()
		return
	cancel_btn.text = "%s（%d）" % [CANCEL_TEXT, ceili(_countdown_left)]

func _stop_countdown() -> void:
	_countdown_left = 0.0
	set_process(false)
	cancel_btn.text = CANCEL_TEXT

func hide_dialog() -> void:
	_stop_countdown()
	visible = false

func _on_confirm() -> void:
	hide_dialog()
	confirmed.emit()

func _on_cancel() -> void:
	hide_dialog()
	cancelled.emit()

func _on_overlay_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_on_cancel()
