extends Node
## RALLY TELEMETRY — global, fully programmatic theme builder.
##
## Every colour, font, StyleBoxFlat and icon used by Rally World is generated
## here at runtime. No external bitmap or font file is required, so the UI stays
## crisp at 1080p, 1440p and 4K (fonts are MSDF-rendered system fonts and all
## frames are vector StyleBoxFlat geometry).
##
## Installed as the `ThemeManager` autoload. It applies the Theme to the root
## Window (every Control inherits it) and owns the fade layer used for scene
## transitions.
##
##   ThemeManager.go_to_scene(ThemeManager.SCENE_STAGE_SELECT)
##   ThemeManager.set_ui_scale(1.25)
##   ThemeManager.alert("SAVED")   # small toast, bottom-centre

# ---------------------------------------------------------------- palette ----
const BASE := Color("#0f172a")          ## deep slate — base panels
const BASE_ELEVATED := Color("#1e293b") ## elevated navy — buttons
const BORDER := Color("#334155")        ## 1px frame lines
const INDIGO := Color("#6366f1")        ## hover / controller focus
const TEAL := Color("#14b8a6")          ## focus accent bar / go state
const AMBER := Color("#f59e0b")         ## pacenotes, splits, warnings
const EMERALD := Color("#10b981")       ## faster split
const ROSE := Color("#ef4444")          ## slower split / redline
const TEXT := Color("#f8fafc")
const TEXT_MUTED := Color("#94a3b8")
const TEXT_DIM := Color("#64748b")

# ----------------------------------------------------------------- routes ----
const SCENE_MAIN_MENU := "res://ui/main_menu.tscn"
const SCENE_STAGE_SELECT := "res://ui/stage_select.tscn"
const SCENE_HUD := "res://ui/rally_hud.tscn"
const SCENE_COMPLETE := "res://ui/stage_complete.tscn"
const SCENE_STAGE := "res://game/stage/stage_01.tscn"

## Emitted after a new Theme has been generated and applied.
signal theme_rebuilt(new_theme: Theme)

var theme: Theme

# Fonts are kept as members so gameplay UI can reuse the exact same faces.
var font_display: Font     ## bold condensed geometric sans (titles, speed)
var font_ui: Font          ## UI sans (body, buttons)
var font_mono: Font        ## monospaced tabular digits (timers, telemetry)
var font_kicker: Font      ## letter-spaced display face for small caps labels

var _fade_layer: CanvasLayer
var _fade_rect: ColorRect
var _transitioning := false
var _toast: PanelContainer
var _toast_label: Label

# Path -> UiScale memory for the settings drawer.
var _ui_scale := 1.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	theme = build_theme()
	get_tree().root.theme = theme
	_build_fade_layer()
	_build_toast()
	_initial_fade()


# ============================================================================
#  THEME CONSTRUCTION
# ============================================================================

## Builds the complete Rally Telemetry Theme. Safe to call again at runtime
## (hot reload, settings changes); the result is applied to the root Window and
## announced with `theme_rebuilt`.
func build_theme() -> Theme:
	_build_fonts()

	var t := Theme.new()
	t.default_font = font_ui
	t.default_font_size = 17

	_setup_labels(t)
	_setup_buttons(t)
	_setup_panels(t)
	_setup_progress(t)
	_setup_misc(t)

	theme_rebuilt.emit(t)
	return t


func _build_fonts() -> void:
	# Condensed geometric sans. Bahnschrift ships with Windows, the rest are
	# macOS / Linux fallbacks. font_stretch < 100 requests a condensed cut.
	font_display = _make_font(
		[
			"Bahnschrift", "Bahnschrift SemiBold", "Roboto Condensed", "Oswald",
			"Archivo Narrow", "Barlow Condensed", "DejaVu Sans Condensed",
			"Arial Narrow", "Arial", "Liberation Sans", "Segoe UI", "Sans-Serif",
		],
		700, 82
	)
	font_ui = _make_font(
		[
			"Inter", "Segoe UI Variable Text", "Segoe UI", "SF Pro Text",
			"Helvetica Neue", "Roboto", "Noto Sans", "DejaVu Sans",
			"Liberation Sans", "Arial", "Sans-Serif",
		],
		500, 100
	)
	# Monospaced faces guarantee equal digit advance -> timers never jitter.
	font_mono = _make_font(
		[
			"Cascadia Mono", "Consolas", "JetBrains Mono", "SF Mono", "Menlo",
			"DejaVu Sans Mono", "Liberation Mono", "Courier New", "Monospace",
		],
		600, 100
	)

	# Letter-spaced kicker face, built by wrapping the display face.
	var kicker := FontVariation.new()
	kicker.base_font = font_display
	kicker.spacing_glyph = 3
	font_kicker = kicker


func _make_font(names: Array, weight: int, stretch: int) -> SystemFont:
	var f := SystemFont.new()
	f.font_names = PackedStringArray(names)
	f.font_weight = weight
	f.font_stretch = stretch
	f.allow_system_fallback = true
	# MSDF keeps glyph edges sharp at any resolution / UI scale.
	f.multichannel_signed_distance_field = true
	f.msdf_pixel_range = 12
	f.msdf_size = 48
	f.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	f.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO
	f.hinting = TextServer.HINTING_LIGHT
	return f


# ------------------------------------------------------------ label styles ---

func _setup_labels(t: Theme) -> void:
	t.set_color("font_color", "Label", TEXT)
	t.set_color("font_outline_color", "Label", Color(0, 0, 0, 0))
	t.set_color("font_shadow_color", "Label", Color(0, 0, 0, 0.55))
	t.set_constant("outline_size", "Label", 0)
	t.set_constant("shadow_offset_x", "Label", 0)
	t.set_constant("shadow_offset_y", "Label", 2)
	t.set_constant("shadow_outline_size", "Label", 0)
	t.set_constant("line_spacing", "Label", 2)

	# Display / headers -------------------------------------------------------
	_label_variation(t, "H1", font_display, 66, TEXT)
	_label_variation(t, "H2", font_display, 46, TEXT)
	_label_variation(t, "H3", font_display, 27, TEXT)
	_label_variation(t, "H4", font_display, 22, TEXT)

	# Small letter-spaced caps ------------------------------------------------
	_label_variation(t, "Kicker", font_kicker, 12, TEXT_MUTED)
	_label_variation(t, "KickerAmber", font_kicker, 12, AMBER)
	_label_variation(t, "KickerTeal", font_kicker, 12, TEAL)
	_label_variation(t, "Micro", font_ui, 11, TEXT_DIM)

	# Monospaced numerics -----------------------------------------------------
	_label_variation(t, "Mono", font_mono, 18, TEXT)
	_label_variation(t, "MonoAmber", font_mono, 28, AMBER)
	_label_variation(t, "MonoMuted", font_mono, 15, TEXT_MUTED)

	# HUD instruments ---------------------------------------------------------
	_label_variation(t, "TimerValue", font_mono, 42, TEXT)
	_label_variation(t, "ResultTime", font_mono, 64, TEXT)
	_label_variation(t, "SpeedValue", font_mono, 96, TEXT)
	_label_variation(t, "SpeedValueMax", font_mono, 88, ROSE)
	_label_variation(t, "GearValue", font_mono, 52, AMBER)
	_label_variation(t, "SeverityValue", font_mono, 34, AMBER)
	_label_variation(t, "DeltaNeutral", font_mono, 22, TEXT_MUTED)
	_label_variation(t, "DeltaPositive", font_mono, 22, EMERALD)
	_label_variation(t, "DeltaNegative", font_mono, 22, ROSE)

	# Menu / misc -------------------------------------------------------------
	_label_variation(t, "NavTitle", font_display, 25, TEXT)
	_label_variation(t, "IndexLabel", font_mono, 13, TEXT_DIM)
	_label_variation(t, "ChipLabel", font_kicker, 11, TEXT_MUTED)
	_label_variation(t, "ChipLabelTeal", font_kicker, 11, TEAL)
	_label_variation(t, "ChipLabelAmber", font_kicker, 11, AMBER)
	_label_variation(t, "ChipLabelRose", font_kicker, 11, ROSE)
	_label_variation(t, "Muted", font_ui, 15, TEXT_MUTED)
	_label_variation(t, "RowLabel", font_ui, 16, TEXT_MUTED)


func _label_variation(t: Theme, name: String, font: Font, size: int, color: Color) -> void:
	t.set_type_variation(StringName(name), "Label")
	t.set_font("font", StringName(name), font)
	t.set_font_size("font_size", StringName(name), size)
	t.set_color("font_color", StringName(name), color)


# ----------------------------------------------------------- button styles ---

func _setup_buttons(t: Theme) -> void:
	var pad := Vector4(23, 11, 23, 11)

	var normal := _box(BASE_ELEVATED, BORDER, 1, 2, pad, 0.045)
	var hover := _box(INDIGO, TEAL, 1, 2, pad, 0.045)
	hover.border_width_left = 6
	hover.shadow_color = Color(TEAL, 0.32)
	hover.shadow_size = 10
	var pressed := _box(INDIGO.darkened(0.22), TEAL, 1, 2, pad, 0.045)
	pressed.border_width_left = 6
	var focus := _box(INDIGO, TEAL, 1, 2, pad, 0.045)
	focus.border_width_left = 6
	focus.shadow_color = Color(TEAL, 0.45)
	focus.shadow_size = 13
	var disabled := _box(BASE_ELEVATED.darkened(0.18), BORDER.darkened(0.35), 1, 2, pad, 0.045)

	t.set_font("font", "Button", font_ui)
	t.set_font_size("font_size", "Button", 18)
	t.set_constant("h_separation", "Button", 10)
	t.set_constant("outline_size", "Button", 0)
	t.set_stylebox("normal", "Button", normal)
	t.set_stylebox("hover", "Button", hover)
	t.set_stylebox("pressed", "Button", pressed)
	t.set_stylebox("focus", "Button", focus)
	t.set_stylebox("disabled", "Button", disabled)
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_focus_color", "Button", Color.WHITE)
	t.set_color("font_pressed_color", "Button", Color.WHITE)
	t.set_color("font_disabled_color", "Button", TEXT_DIM)
	t.set_color("font_outline_color", "Button", Color(0, 0, 0, 0))

	# --- Large left-aligned navigation entries ------------------------------
	var nav_pad := Vector4(26, 10, 22, 10)
	var nav_normal := _box(Color(BASE, 0.42), Color(BORDER, 0.85), 1, 2, nav_pad, 0.06)
	var nav_hover := _box(INDIGO, TEAL, 1, 2, nav_pad, 0.06)
	nav_hover.border_width_left = 6
	nav_hover.shadow_color = Color(TEAL, 0.30)
	nav_hover.shadow_size = 12
	var nav_focus := _box(INDIGO, TEAL, 1, 2, nav_pad, 0.06)
	nav_focus.border_width_left = 6
	nav_focus.shadow_color = Color(TEAL, 0.42)
	nav_focus.shadow_size = 14
	var nav_pressed := _box(INDIGO.darkened(0.25), TEAL, 1, 2, nav_pad, 0.06)
	nav_pressed.border_width_left = 6
	var nav_disabled := _box(Color(BASE, 0.22), Color(BORDER, 0.4), 1, 2, nav_pad, 0.06)

	# NOTE: the variation is called NavButton because "MenuButton" is already a
	# built-in Godot control class and variation names must not collide with it.
	t.set_type_variation(&"NavButton", "Button")
	t.set_stylebox("normal", "NavButton", nav_normal)
	t.set_stylebox("hover", "NavButton", nav_hover)
	t.set_stylebox("pressed", "NavButton", nav_pressed)
	t.set_stylebox("focus", "NavButton", nav_focus)
	t.set_stylebox("disabled", "NavButton", nav_disabled)
	t.set_font("font", "NavButton", font_display)
	t.set_font_size("font_size", "NavButton", 25)
	t.set_color("font_color", "NavButton", TEXT)
	t.set_color("font_hover_color", "NavButton", Color.WHITE)
	t.set_color("font_focus_color", "NavButton", Color.WHITE)

	# --- Primary call to action (deploy / next stage) -----------------------
	var pri_normal := _box(TEAL, TEAL.lightened(0.15), 1, 2, pad, 0.05)
	var pri_hover := _box(TEAL.lightened(0.12), Color.WHITE, 1, 2, pad, 0.05)
	pri_hover.border_width_left = 6
	pri_hover.shadow_color = Color(TEAL, 0.5)
	pri_hover.shadow_size = 16
	var pri_pressed := _box(TEAL.darkened(0.22), TEAL, 1, 2, pad, 0.05)
	pri_pressed.border_width_left = 6
	var pri_focus := _box(TEAL, Color.WHITE, 1, 2, pad, 0.05)
	pri_focus.border_width_left = 6
	pri_focus.shadow_color = Color(TEAL, 0.55)
	pri_focus.shadow_size = 18
	var pri_disabled := _box(Color(TEAL.darkened(0.55), 0.4), BORDER, 1, 2, pad, 0.05)

	t.set_type_variation(&"PrimaryButton", "Button")
	t.set_stylebox("normal", "PrimaryButton", pri_normal)
	t.set_stylebox("hover", "PrimaryButton", pri_hover)
	t.set_stylebox("pressed", "PrimaryButton", pri_pressed)
	t.set_stylebox("focus", "PrimaryButton", pri_focus)
	t.set_stylebox("disabled", "PrimaryButton", pri_disabled)
	t.set_font("font", "PrimaryButton", font_display)
	t.set_font_size("font_size", "PrimaryButton", 22)
	t.set_color("font_color", "PrimaryButton", BASE)
	t.set_color("font_hover_color", "PrimaryButton", BASE)
	t.set_color("font_focus_color", "PrimaryButton", BASE)
	t.set_color("font_pressed_color", "PrimaryButton", BASE)
	t.set_color("font_disabled_color", "PrimaryButton", TEXT_DIM)

	# --- Ghost / utility -----------------------------------------------------
	var ghost_normal := _box(Color(BASE_ELEVATED, 0.6), Color(BORDER, 0.95), 1, 2, pad, 0.05)
	var ghost_hover := _box(Color(TEAL, 0.12), TEAL, 1, 2, pad, 0.05)
	ghost_hover.border_width_left = 6
	var ghost_focus := _box(Color(TEAL, 0.10), TEAL, 1, 2, pad, 0.05)
	ghost_focus.border_width_left = 6
	ghost_focus.shadow_color = Color(TEAL, 0.35)
	ghost_focus.shadow_size = 10

	t.set_type_variation(&"GhostButton", "Button")
	t.set_stylebox("normal", "GhostButton", ghost_normal)
	t.set_stylebox("hover", "GhostButton", ghost_hover)
	t.set_stylebox("pressed", "GhostButton", _box(Color(TEAL, 0.2), TEAL, 1, 2, pad, 0.05))
	t.set_stylebox("focus", "GhostButton", ghost_focus)
	t.set_stylebox("disabled", "GhostButton", _box(Color(0, 0, 0, 0), Color(BORDER, 0.4), 1, 2, pad, 0.05))
	t.set_font_size("font_size", "GhostButton", 16)
	t.set_color("font_color", "GhostButton", TEXT_MUTED)
	t.set_color("font_hover_color", "GhostButton", TEXT)
	t.set_color("font_focus_color", "GhostButton", TEXT)

	# --- Danger (quit / abandon) --------------------------------------------
	var danger_normal := _box(Color(ROSE, 0.08), Color(ROSE, 0.55), 1, 2, pad, 0.05)
	var danger_hover := _box(ROSE, ROSE.lightened(0.2), 1, 2, pad, 0.05)
	danger_hover.border_width_left = 6
	var danger_focus := _box(Color(ROSE, 0.9), Color.WHITE, 1, 2, pad, 0.05)
	danger_focus.border_width_left = 6
	danger_focus.shadow_color = Color(ROSE, 0.4)
	danger_focus.shadow_size = 12

	t.set_type_variation(&"DangerButton", "Button")
	t.set_stylebox("normal", "DangerButton", danger_normal)
	t.set_stylebox("hover", "DangerButton", danger_hover)
	t.set_stylebox("pressed", "DangerButton", _box(ROSE.darkened(0.25), ROSE, 1, 2, pad, 0.05))
	t.set_stylebox("focus", "DangerButton", danger_focus)
	t.set_stylebox("disabled", "DangerButton", _box(Color(ROSE, 0.04), Color(ROSE, 0.25), 1, 2, pad, 0.05))
	t.set_font_size("font_size", "DangerButton", 16)
	t.set_color("font_color", "DangerButton", ROSE)
	t.set_color("font_hover_color", "DangerButton", Color.WHITE)
	t.set_color("font_focus_color", "DangerButton", Color.WHITE)

	# --- Compact segmented button (settings toggles) ------------------------
	var seg_normal := _box(Color(BASE_ELEVATED, 0.9), BORDER, 1, 2, Vector4(16, 7, 16, 7), 0.05)
	var seg_hover := _box(Color(INDIGO, 0.85), TEAL, 1, 2, Vector4(16, 7, 16, 7), 0.05)
	var seg_focus := _box(INDIGO, TEAL, 1, 2, Vector4(16, 7, 16, 7), 0.05)
	seg_focus.border_width_left = 6
	seg_focus.shadow_color = Color(TEAL, 0.4)
	seg_focus.shadow_size = 8

	t.set_type_variation(&"SegButton", "Button")
	t.set_stylebox("normal", "SegButton", seg_normal)
	t.set_stylebox("hover", "SegButton", seg_hover)
	t.set_stylebox("pressed", "SegButton", _box(INDIGO.darkened(0.2), TEAL, 1, 2, Vector4(16, 7, 16, 7), 0.05))
	t.set_stylebox("focus", "SegButton", seg_focus)
	t.set_font_size("font_size", "SegButton", 15)
	t.set_font("font", "SegButton", font_mono)
	t.set_color("font_color", "SegButton", TEXT)
	t.set_color("font_focus_color", "SegButton", Color.WHITE)


# ------------------------------------------------------------ panel styles ---

func _setup_panels(t: Theme) -> void:
	# Base dark panel (90% opacity per the HUD spec).
	var base_panel := _box(Color(BASE, 0.90), BORDER, 1, 2, Vector4(20, 16, 20, 16), 0.015)
	base_panel.shadow_color = Color(0, 0, 0, 0.35)
	base_panel.shadow_size = 12
	base_panel.shadow_offset = Vector2(0, 4)

	t.set_stylebox("panel", "PanelContainer", base_panel)
	t.set_stylebox("panel", "Panel", base_panel)

	# In-race HUD panel.
	var hud := _box(Color(BASE, 0.88), BORDER, 1, 3, Vector4(18, 13, 18, 13), 0.025)
	hud.shadow_color = Color(0, 0, 0, 0.45)
	hud.shadow_size = 18
	hud.shadow_offset = Vector2(0, 6)

	t.set_type_variation(&"HudPanel", "PanelContainer")
	t.set_stylebox("panel", "HudPanel", hud)

	# Stage card.
	var card := _box(Color(BASE_ELEVATED, 0.94), BORDER, 1, 3, Vector4(0, 0, 0, 0), 0.02)
	card.shadow_color = Color(0, 0, 0, 0.5)
	card.shadow_size = 16
	card.shadow_offset = Vector2(0, 8)

	t.set_type_variation(&"CardButton", "Button")
	t.set_stylebox("normal", "CardButton", card)
	var card_hover := _box(Color(BASE_ELEVATED, 0.98), TEAL, 1, 3, Vector4(0, 0, 0, 0), 0.02)
	card_hover.shadow_color = Color(TEAL, 0.35)
	card_hover.shadow_size = 22
	card_hover.shadow_offset = Vector2(0, 8)
	var card_focus := _box(Color(BASE_ELEVATED, 0.98), TEAL, 2, 3, Vector4(0, 0, 0, 0), 0.02)
	card_focus.shadow_color = Color(TEAL, 0.5)
	card_focus.shadow_size = 26
	card_focus.shadow_offset = Vector2(0, 6)
	var card_pressed := _box(Color(BASE_ELEVATED, 0.98), AMBER, 2, 3, Vector4(0, 0, 0, 0), 0.02)

	t.set_stylebox("hover", "CardButton", card_hover)
	t.set_stylebox("focus", "CardButton", card_focus)
	t.set_stylebox("pressed", "CardButton", card_pressed)
	t.set_stylebox("disabled", "CardButton", card)

	# Player badge (translucent over the 3D garage).
	var badge := _box(Color(BASE, 0.92), BORDER, 1, 3, Vector4(22, 18, 22, 18), 0.0)
	badge.border_width_top = 2
	badge.border_color = TEAL
	badge.shadow_color = Color(0, 0, 0, 0.55)
	badge.shadow_size = 24
	badge.shadow_offset = Vector2(0, 10)

	t.set_type_variation(&"BadgePanel", "PanelContainer")
	t.set_stylebox("panel", "BadgePanel", badge)

	# Pacenote banner — amber warning accent + left severity bar.
	var pacenote := _box(Color(BASE, 0.94), AMBER, 1, 3, Vector4(16, 12, 18, 12), 0.03)
	pacenote.border_width_left = 6
	pacenote.shadow_color = Color(AMBER, 0.28)
	pacenote.shadow_size = 26
	pacenote.shadow_offset = Vector2(0, 8)

	t.set_type_variation(&"PacenoteBanner", "PanelContainer")
	t.set_stylebox("panel", "PacenoteBanner", pacenote)

	# Severity token (big number).
	var severity := _box(Color(AMBER, 0.14), AMBER, 1, 2, Vector4(10, 2, 10, 2), 0.10)
	severity.shadow_color = Color(AMBER, 0.22)
	severity.shadow_size = 10
	t.set_type_variation(&"SeverityBox", "PanelContainer")
	t.set_stylebox("panel", "SeverityBox", severity)

	# Result sheet.
	var sheet := _box(Color(BASE, 0.97), BORDER, 1, 4, Vector4(38, 30, 38, 30), 0.0)
	sheet.border_width_top = 3
	sheet.border_color = TEAL
	sheet.shadow_color = Color(0, 0, 0, 0.7)
	sheet.shadow_size = 48
	sheet.shadow_offset = Vector2(0, 18)
	t.set_type_variation(&"ResultSheet", "PanelContainer")
	t.set_stylebox("panel", "ResultSheet", sheet)

	# Slide-out drawer.
	var drawer := _box(Color(BASE, 0.97), BORDER, 1, 4, Vector4(30, 26, 30, 26), 0.0)
	drawer.border_width_right = 0
	drawer.border_color = Color(BORDER, 0.9)
	drawer.shadow_color = Color(0, 0, 0, 0.6)
	drawer.shadow_size = 40
	drawer.shadow_offset = Vector2(-10, 0)
	t.set_type_variation(&"DrawerPanel", "PanelContainer")
	t.set_stylebox("panel", "DrawerPanel", drawer)

	# Chips / tags.
	var chip := _box(Color(BASE_ELEVATED, 0.75), Color(BORDER, 0.9), 1, 2, Vector4(10, 4, 10, 4), 0.10)
	t.set_type_variation(&"Chip", "PanelContainer")
	t.set_stylebox("panel", "Chip", chip)

	var chip_teal: StyleBoxFlat = chip.duplicate() as StyleBoxFlat
	chip_teal.bg_color = Color(TEAL, 0.14)
	chip_teal.border_color = Color(TEAL, 0.8)
	t.set_type_variation(&"ChipTeal", "PanelContainer")
	t.set_stylebox("panel", "ChipTeal", chip_teal)

	var chip_amber: StyleBoxFlat = chip.duplicate() as StyleBoxFlat
	chip_amber.bg_color = Color(AMBER, 0.14)
	chip_amber.border_color = Color(AMBER, 0.8)
	t.set_type_variation(&"ChipAmber", "PanelContainer")
	t.set_stylebox("panel", "ChipAmber", chip_amber)

	var chip_rose: StyleBoxFlat = chip.duplicate() as StyleBoxFlat
	chip_rose.bg_color = Color(ROSE, 0.14)
	chip_rose.border_color = Color(ROSE, 0.8)
	t.set_type_variation(&"ChipRose", "PanelContainer")
	t.set_stylebox("panel", "ChipRose", chip_rose)

	# Hairline separator used for telemetry rules.
	var rule := StyleBoxFlat.new()
	rule.bg_color = Color(BORDER, 0.7)
	rule.content_margin_top = 1
	rule.content_margin_bottom = 0
	rule.anti_aliasing = true
	t.set_stylebox("separator", "HSeparator", rule)
	t.set_constant("separation", "HSeparator", 14)
	t.set_stylebox("separator", "VSeparator", rule)
	t.set_constant("separation", "VSeparator", 14)


# --------------------------------------------------------- progress styles ---

func _setup_progress(t: Theme) -> void:
	var track := StyleBoxFlat.new()
	track.bg_color = Color(BORDER, 0.35)
	track.border_color = Color(BORDER, 0.8)
	track.set_border_width_all(1)
	track.set_corner_radius_all(1)
	track.anti_aliasing = true

	var fill := StyleBoxFlat.new()
	fill.bg_color = TEAL
	fill.set_corner_radius_all(1)
	fill.anti_aliasing = true

	t.set_stylebox("background", "ProgressBar", track)
	t.set_stylebox("fill", "ProgressBar", fill)
	t.set_font("font", "ProgressBar", font_mono)
	t.set_font_size("font_size", "ProgressBar", 14)
	t.set_color("font_color", "ProgressBar", TEXT)

	var grip_fill: StyleBoxFlat = fill.duplicate() as StyleBoxFlat
	grip_fill.bg_color = AMBER
	t.set_type_variation(&"GripBar", "ProgressBar")
	t.set_stylebox("fill", "GripBar", grip_fill)


# --------------------------------------------------------------- misc UI -----

func _setup_misc(t: Theme) -> void:
	# Procedural icons keep the project free of bitmap assets.
	var grabber := _icon_box(Vector2i(12, 22), TEAL, BASE, 2)
	var grabber_hi := _icon_box(Vector2i(12, 22), AMBER, BASE, 2)
	var grabber_off := _icon_box(Vector2i(12, 22), TEXT_DIM, BASE, 2)

	var slider := StyleBoxFlat.new()
	slider.bg_color = Color(BORDER, 0.55)
	slider.content_margin_top = 3
	slider.content_margin_bottom = 3
	slider.set_corner_radius_all(1)
	var slider_fill := StyleBoxFlat.new()
	slider_fill.bg_color = Color(TEAL, 0.85)
	slider_fill.content_margin_top = 3
	slider_fill.content_margin_bottom = 3
	slider_fill.set_corner_radius_all(1)

	for slider_type in ["HSlider", "VSlider"]:
		t.set_stylebox("slider", slider_type, slider)
		t.set_stylebox("grabber_area", slider_type, slider_fill)
		t.set_stylebox("grabber_area_highlight", slider_type, slider_fill)
		t.set_icon("grabber", slider_type, grabber)
		t.set_icon("grabber_highlight", slider_type, grabber_hi)
		t.set_icon("grabber_disabled", slider_type, grabber_off)

	# Tooltips.
	var tip := _box(Color(BASE, 0.97), TEAL, 1, 2, Vector4(12, 8, 12, 8), 0.05)
	t.set_stylebox("panel", "TooltipPanel", tip)
	t.set_color("font_color", "TooltipLabel", TEXT)
	t.set_font_size("font_size", "TooltipLabel", 14)


## Small box icon, drawn into an ImageTexture at runtime.
func _icon_box(icon_size: Vector2i, fill: Color, outline: Color, outline_width: int) -> ImageTexture:
	var img := Image.create(icon_size.x, icon_size.y, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in icon_size.y:
		for x in icon_size.x:
			var edge := x < outline_width or y < outline_width \
				or x >= icon_size.x - outline_width or y >= icon_size.y - outline_width
			if edge:
				img.set_pixel(x, y, outline)
			else:
				img.set_pixel(x, y, fill)
	return ImageTexture.create_from_image(img)


## Shared StyleBoxFlat builder. `margins` = (left, top, right, bottom).
func _box(
	bg: Color,
	border_color: Color = BORDER,
	border_width: int = 1,
	radius: int = 2,
	margins: Vector4 = Vector4(16, 10, 16, 10),
	skew_x: float = 0.0
) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border_color
	sb.set_border_width_all(border_width)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = margins.x
	sb.content_margin_top = margins.y
	sb.content_margin_right = margins.z
	sb.content_margin_bottom = margins.w
	sb.skew = Vector2(skew_x, 0.0)
	sb.anti_aliasing = true
	sb.anti_aliasing_size = 1.0
	return sb


# ============================================================================
#  SCREEN-SPACE UI SCALE
# ============================================================================

## Multiplies the 1080p design space. 1.0 = baseline, 1.25 = 25% larger UI.
func set_ui_scale(value: float) -> void:
	_ui_scale = clampf(value, 0.75, 1.5)
	var win := get_tree().root
	if is_instance_valid(win):
		win.content_scale_factor = _ui_scale


func get_ui_scale() -> float:
	return _ui_scale


func toggle_fullscreen() -> void:
	var mode := DisplayServer.window_get_mode()
	if mode == DisplayServer.WINDOW_MODE_FULLSCREEN or mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)


func is_fullscreen() -> bool:
	var mode := DisplayServer.window_get_mode()
	return mode == DisplayServer.WINDOW_MODE_FULLSCREEN or mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN


# ============================================================================
#  TRANSITIONS
# ============================================================================

func _build_fade_layer() -> void:
	_fade_layer = CanvasLayer.new()
	_fade_layer.name = "ScreenFadeLayer"
	_fade_layer.layer = 128
	add_child(_fade_layer)

	_fade_rect = ColorRect.new()
	_fade_rect.name = "ScreenFade"
	_fade_rect.color = Color(BASE, 1.0)
	_fade_rect.mouse_filter = Control.MOUSE_FILTER_STOP
	_fade_layer.add_child(_fade_rect)
	_fade_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _initial_fade() -> void:
	_fade_rect.color.a = 1.0
	fade_in(0.45)


## Fades to the base slate colour (input is blocked while fading).
func fade_out(duration: float = 0.22) -> void:
	_fade_rect.visible = true
	_fade_rect.mouse_filter = Control.MOUSE_FILTER_STOP
	await _fade_to(1.0, duration)


## Fades in from the base slate colour.
func fade_in(duration: float = 0.22) -> void:
	_fade_rect.visible = true
	await _fade_to(0.0, duration)
	_fade_rect.visible = false
	_fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE


func _fade_to(alpha: float, duration: float) -> void:
	var start := _fade_rect.color.a
	if duration <= 0.0:
		_set_fade_alpha(alpha)
		return
	var tw := create_tween()
	tw.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_method(_set_fade_alpha, start, alpha, duration)
	await tw.finished


func _set_fade_alpha(alpha: float) -> void:
	var c := _fade_rect.color
	c.a = alpha
	_fade_rect.color = c


func is_transitioning() -> bool:
	return _transitioning


## Fades out, swaps scene, fades back in. Safe to call from any UI script.
func go_to_scene(path: String, duration: float = 0.22) -> void:
	if _transitioning:
		return
	if not ResourceLoader.exists(path):
		push_error("ThemeManager.go_to_scene: scene not found -> %s" % path)
		return
	_transitioning = true
	await fade_out(duration)
	var err := get_tree().change_scene_to_file(path)
	if err != OK:
		push_error("ThemeManager.go_to_scene: failed to change scene (%d)" % err)
	await get_tree().process_frame
	await get_tree().process_frame
	await fade_in(duration)
	_transitioning = false


## Fades to slate and quits.
func quit_game(duration: float = 0.25) -> void:
	if _transitioning:
		return
	_transitioning = true
	await fade_out(duration)
	get_tree().quit()


# ============================================================================
#  TOAST
# ============================================================================

func _build_toast() -> void:
	var layer := CanvasLayer.new()
	layer.name = "ToastLayer"
	layer.layer = 120
	add_child(layer)

	_toast = PanelContainer.new()
	_toast.name = "Toast"
	_toast.theme_type_variation = &"HudPanel"
	_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast.modulate.a = 0.0
	layer.add_child(_toast)
	_toast.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_toast.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_toast.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_toast.offset_top = -64.0
	_toast.offset_bottom = -64.0

	_toast_label = Label.new()
	_toast_label.theme_type_variation = &"KickerTeal"
	_toast_label.text = "READY"
	_toast.add_child(_toast_label)


## Brief telemetry-style notification at the bottom of the screen.
func alert(text: String, hold: float = 1.2) -> void:
	if not is_instance_valid(_toast):
		return
	_toast_label.text = text.to_upper()
	_toast.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(_toast, "modulate:a", 1.0, 0.16)
	tw.tween_interval(hold)
	tw.tween_property(_toast, "modulate:a", 0.0, 0.3)
