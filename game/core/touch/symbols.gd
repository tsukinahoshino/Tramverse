extends RefCounted
## Selbst gezeichnete Bildzeichen, damit keine fremden Symbole und keine Schriftart nötig sind.


static func paint(on: CanvasItem, name: String, box: Rect2, color: Color) -> void:
	var s := minf(box.size.x, box.size.y)
	var c := box.get_center()
	var w := maxf(2.0, s * 0.09)
	var p := func(x: float, y: float) -> Vector2: return c + Vector2(x, y) * s * 0.5
	match name:
		"bell":
			on.draw_arc(c + Vector2(0, -s * 0.04), s * 0.30, PI, TAU, 20, color, w, true)
			on.draw_polyline([p.call(-0.60, -0.08), p.call(-0.62, 0.42), p.call(-0.86, 0.60), p.call(0.86, 0.60), p.call(0.62, 0.42), p.call(0.60, -0.08)], color, w, true)
			on.draw_circle(p.call(0.0, 0.82), s * 0.09, color)
			on.draw_circle(p.call(0.0, -0.78), s * 0.06, color)
		"sand":
			for i in 3:
				for k in i + 1:
					on.draw_circle(p.call((k - i / 2.0) * 0.55, -0.55 + i * 0.5), s * 0.075, color)
			on.draw_line(p.call(-0.9, 0.86), p.call(0.9, 0.86), color, w, true)
		"doors-open", "doors-close":
			var out := name == "doors-open"
			on.draw_rect(Rect2(p.call(-0.95, -0.85), Vector2(s * 0.95, s * 0.85)), color, false, w)
			for side: float in [-1.0, 1.0]:
				var from: Vector2 = p.call(side * (0.12 if out else 0.72), 0.0)
				var to: Vector2 = p.call(side * (0.72 if out else 0.12), 0.0)
				on.draw_line(from, to, color, w, true)
				var way := (to - from).normalized()
				on.draw_polyline([to - way.rotated(0.7) * s * 0.18, to, to - way.rotated(-0.7) * s * 0.18], color, w, true)
		"emergency":
			on.draw_circle(c, s * 0.50, color, false, w, true)
			on.draw_line(p.call(0, -0.55), p.call(0, 0.18), color, w * 1.6, true)
			on.draw_circle(p.call(0, 0.52), s * 0.075, color)
		"parking":
			on.draw_circle(c, s * 0.42, color, false, w, true)
			on.draw_polyline([p.call(-0.20, 0.42), p.call(-0.20, -0.42), p.call(0.10, -0.42), p.call(0.28, -0.20), p.call(0.10, 0.04), p.call(-0.20, 0.04)], color, w, true)
		"pantograph":
			on.draw_line(p.call(-0.8, -0.75), p.call(0.8, -0.75), color, w, true)
			on.draw_polyline([p.call(0.0, -0.70), p.call(-0.62, -0.05), p.call(0.35, 0.72)], color, w, true)
			on.draw_line(p.call(-0.5, 0.80), p.call(0.8, 0.80), color, w, true)
		"light":
			on.draw_arc(p.call(0.10, 0), s * 0.34, -PI / 2.0, PI / 2.0, 16, color, w, true)
			on.draw_line(p.call(0.10, -0.68), p.call(0.10, 0.68), color, w, true)
			for y: float in [-0.5, 0.0, 0.5]:
				on.draw_line(p.call(-0.20, y), p.call(-0.90, y + 0.14), color, w, true)
		"left", "right":
			var d := -1.0 if name == "left" else 1.0
			on.draw_colored_polygon([p.call(0.85 * d, 0), p.call(0.05 * d, -0.70), p.call(0.05 * d, -0.30), p.call(-0.80 * d, -0.30), p.call(-0.80 * d, 0.30), p.call(0.05 * d, 0.30), p.call(0.05 * d, 0.70)], color)
		"hazard":
			on.draw_polyline([p.call(0, -0.80), p.call(0.88, 0.70), p.call(-0.88, 0.70), p.call(0, -0.80)], color, w, true)
			on.draw_polyline([p.call(0, -0.22), p.call(0.40, 0.44), p.call(-0.40, 0.44), p.call(0, -0.22)], color, w * 0.8, true)
		"wiper":
			on.draw_arc(p.call(0, 0.85), s * 0.80, -PI * 0.80, -PI * 0.20, 20, color, w, true)
			on.draw_line(p.call(0, 0.85), p.call(0.55, -0.50), color, w, true)
		"deadman":
			on.draw_circle(p.call(0.0, -0.62), s * 0.11, color)
			on.draw_polyline([p.call(-0.42, -0.10), p.call(0.0, -0.32), p.call(0.42, -0.10)], color, w, true)
			on.draw_line(p.call(0.0, -0.32), p.call(0.0, 0.26), color, w, true)
			on.draw_line(p.call(-0.75, 0.62), p.call(0.75, 0.62), color, w * 1.8, true)
			on.draw_polyline([p.call(-0.22, 0.30), p.call(0.0, 0.50), p.call(0.22, 0.30)], color, w, true)
		"battery":
			on.draw_rect(Rect2(p.call(-0.85, -0.42), Vector2(s * 0.85, s * 0.50)), color, false, w)
			for x: float in [-0.45, 0.45]:
				on.draw_line(p.call(x - 0.16, -0.62), p.call(x + 0.16, -0.62), color, w, true)
				on.draw_line(p.call(x - 0.16, 0.08), p.call(x + 0.16, 0.08), color, w * 0.8, true)
			on.draw_line(p.call(0.45, -0.08), p.call(0.45, 0.24), color, w * 0.8, true)
		"key":
			on.draw_circle(p.call(-0.45, 0.0), s * 0.17, color, false, w, true)
			on.draw_polyline([p.call(-0.10, 0.0), p.call(0.85, 0.0), p.call(0.85, 0.34)], color, w, true)
			on.draw_line(p.call(0.50, 0.0), p.call(0.50, 0.28), color, w, true)
		"door-front":
			on.draw_rect(Rect2(p.call(-0.42, -0.85), Vector2(s * 0.42, s * 0.85)), color, false, w)
			on.draw_circle(p.call(0.22, 0.05), s * 0.05, color)
			on.draw_line(p.call(-0.90, 0.85), p.call(0.90, 0.85), color, w * 0.7, true)
		"lamp":
			on.draw_arc(p.call(0, -0.20), s * 0.27, PI * 0.80, PI * 2.20, 20, color, w, true)
			on.draw_polyline([p.call(-0.30, 0.16), p.call(-0.22, 0.55), p.call(0.22, 0.55), p.call(0.30, 0.16)], color, w, true)
			on.draw_line(p.call(-0.16, 0.80), p.call(0.16, 0.80), color, w, true)
		"frost":
			for i in 3:
				var arm := Vector2.UP.rotated(i * PI / 3.0) * s * 0.42
				on.draw_line(c - arm, c + arm, color, w * 0.8, true)
				for end: float in [-1.0, 1.0]:
					for twig: float in [-0.6, 0.6]:
						on.draw_line(c + arm * end * 0.60, c + arm * end * 0.60 + (arm * end * 0.36).rotated(twig), color, w * 0.7, true)
		"mirror":
			on.draw_rect(Rect2(p.call(-0.55, -0.85), Vector2(s * 0.55, s * 0.85)), color, false, w)
			on.draw_line(p.call(-0.25, 0.30), p.call(0.25, -0.40), color, w * 0.8, true)
			on.draw_line(p.call(0.55, 0.0), p.call(0.90, 0.0), color, w, true)
		"wrench":
			on.draw_arc(p.call(-0.42, -0.42), s * 0.20, 0.1, PI * 1.45, 14, color, w * 1.2, true)
			on.draw_line(p.call(-0.22, -0.22), p.call(0.72, 0.72), color, w * 1.8, true)
		"pause":
			for x: float in [-0.35, 0.35]:
				on.draw_line(p.call(x, -0.65), p.call(x, 0.65), color, w * 2.0)
		"camera":
			on.draw_rect(Rect2(p.call(-0.90, -0.40), Vector2(s * 0.90, s * 0.60)), color, false, w)
			on.draw_circle(p.call(0.0, 0.20), s * 0.17, color, false, w, true)
			on.draw_polyline([p.call(-0.45, -0.40), p.call(-0.28, -0.70), p.call(0.28, -0.70), p.call(0.45, -0.40)], color, w, true)
		_:
			on.draw_circle(c, s * 0.20, color)
