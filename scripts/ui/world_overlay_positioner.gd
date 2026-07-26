extends RefCounted
class_name WorldOverlayPositioner

const VIEWPORT_MARGIN: float = 12.0
const ANCHOR_GAP: float = 12.0


static func update_panel(panel: Control, anchor: Marker2D, viewport_rect: Rect2) -> void:
	panel.position = calculate_panel_position(
		anchor.get_global_transform_with_canvas().origin,
		panel.size,
		viewport_rect
	)


static func calculate_panel_position(
	anchor_position: Vector2,
	panel_size: Vector2,
	viewport_rect: Rect2,
	viewport_margin: float = VIEWPORT_MARGIN,
	anchor_gap: float = ANCHOR_GAP
) -> Vector2:
	var target := anchor_position - Vector2(panel_size.x * 0.5, panel_size.y + anchor_gap)
	var minimum := viewport_rect.position + Vector2(viewport_margin, viewport_margin)
	var maximum := viewport_rect.end - panel_size - Vector2(viewport_margin, viewport_margin)
	maximum.x = maxf(maximum.x, minimum.x)
	maximum.y = maxf(maximum.y, minimum.y)
	return target.clamp(minimum, maximum)
