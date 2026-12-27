extends RefCounted
## Selbst gezeichnete Bildzeichen als Vektorgrafik im Feld 24 × 24, damit keine fremden Symbole und keine Schriftart nötig sind.
## Sie werden in der Größe gerechnet, in der sie am Bildschirm stehen, und bleiben deshalb immer scharf.

const HEAD := '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" width="24" height="24" fill="none" stroke="#fff" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round">'
const DOORS := '<rect x="3.2" y="3.5" width="17.6" height="17" rx="1.8"/><path d="M12 3.5v17"/>'
const ARROW := '<path fill="#fff" stroke-width="1.2" d="M3.6 12l6.6-6v3.7h9.6a.6.6 0 0 1 .6.6v3.4a.6.6 0 0 1-.6.6h-9.6V18z"/>'
const TWIGS := '<path d="M12 3v9M9.8 4.7 12 6.9l2.2-2.2"/>'
const ART := {
	"bell": '<path d="M6 16.2v-5.1a6 6 0 0 1 12 0v5.1l1.7 2H4.3zM12 5V3.3M10.1 20.9a2 2 0 0 0 3.8 0"/>',
	"sand": '<path d="M5.5 3.8h13l-4.4 7v2.6H9.9v-2.6z"/><g fill="#fff" stroke="none"><circle cx="12" cy="16.4" r="1"/><circle cx="8.6" cy="18.2" r="1"/><circle cx="15.4" cy="18.2" r="1"/><circle cx="12" cy="20.2" r="1"/></g>',
	"doors-open": DOORS + '<path d="M9.4 12H6M7.6 10.2 5.8 12l1.8 1.8M14.6 12H18M16.4 10.2l1.8 1.8-1.8 1.8"/>',
	"doors-close": DOORS + '<path d="M5.8 12h3.4M7.6 10.2 9.4 12l-1.8 1.8M18.2 12h-3.4M16.4 10.2 14.6 12l1.8 1.8"/>',
	"emergency": '<circle cx="12" cy="12" r="9"/><path stroke-width="2" d="M12 7.2v5.6"/><circle cx="12" cy="16.4" r="1.2" fill="#fff" stroke="none"/>',
	"parking": '<circle cx="12" cy="12" r="6.9"/><path d="M10.2 15.6V8.4h2.5a2.2 2.2 0 0 1 0 4.4h-2.5M3.4 6.8a10.4 10.4 0 0 0 0 10.4M20.6 6.8a10.4 10.4 0 0 1 0 10.4"/>',
	"pantograph": '<path d="M4.5 4.4c1.4-.7 2-.7 3-.7h9c1 0 1.6 0 3 .7M12 3.8l-5.4 7 8.8 7.4M6 20.4h12.5"/><circle cx="6.8" cy="10.9" r=".9" fill="#fff" stroke="none"/>',
	"light": '<path d="M12.8 5.4c4.4 0 7.4 2.8 7.4 6.6s-3 6.6-7.4 6.6c-1-1.9-1.5-4.1-1.5-6.6s.5-4.7 1.5-6.6zM8.3 7.6 3.6 8.8M7.8 12H3M8.3 16.4l-4.7 1.2"/>',
	"left": ARROW,
	"right": '<g transform="matrix(-1 0 0 1 24 0)">' + ARROW + '</g>',
	"hazard": '<path d="M12 3.9 21.2 19.6H2.8z"/><path d="M12 9.8l4 6.9H8z"/>',
	"wiper": '<path d="M3 9.8c5.2-4.6 12.8-4.6 18 0l-3.3 5.6c-3.4-2.5-8-2.5-11.4 0zM12 19.4l4.4-9.6"/><circle cx="12" cy="19.6" r="1.2" fill="#fff" stroke="none"/>',
	"deadman": '<path d="M4.5 19.6h15M7 19.6v-2.4a1 1 0 0 1 1-1h8a1 1 0 0 1 1 1v2.4M12 3.8v8.4M8.8 9.2 12 12.4l3.2-3.2"/>',
	"battery": '<rect x="2.8" y="7.4" width="18.4" height="11.4" rx="1.6"/><path d="M6 7.4V5.2h3.2v2.2M14.8 7.4V5.2H18v2.2M6 13.1h3.4M14.6 13.1H18M16.3 11.4v3.4"/>',
	"key": '<circle cx="7.3" cy="12" r="3.8"/><path d="M11.1 12h9.7v3.4M17.2 12v2.6"/>',
	"door-front": '<path d="M6.8 20.4V4.8a1.2 1.2 0 0 1 1.2-1.2h8a1.2 1.2 0 0 1 1.2 1.2v15.6M3.8 20.4h16.4"/><rect x="9.4" y="6.2" width="5.2" height="6.6" rx=".6"/><path d="M14.4 15.4v1.8"/>',
	"lamp": '<path d="M9.2 16.6c-2-1.1-3.2-3-3.2-5.3a6 6 0 0 1 12 0c0 2.3-1.2 4.2-3.2 5.3v1.3H9.2zM10.2 20.6h3.6"/>',
	"frost": '<g stroke-width="1.4">' + TWIGS + '<g transform="rotate(60 12 12)">' + TWIGS + '</g><g transform="rotate(120 12 12)">' + TWIGS + '</g><g transform="rotate(180 12 12)">' + TWIGS
		+ '</g><g transform="rotate(240 12 12)">' + TWIGS + '</g><g transform="rotate(300 12 12)">' + TWIGS + '</g></g>',
	"mirror": '<rect x="4.6" y="3.4" width="11.4" height="17.2" rx="3.2"/><path d="M16 12h3.8M8 13.8l4.6-4.6"/>',
	"wrench": '<path d="M19.8 7.4a4.7 4.7 0 0 1-6.4 5.3l-6.3 6.2a1.9 1.9 0 0 1-2.7-2.7l6.2-6.3a4.7 4.7 0 0 1 5.3-6.4l-2.6 2.7.5 2.7 2.7.5z"/>',
	"pause": '<path stroke-width="2.4" d="M9 6.4v11.2M15 6.4v11.2"/>',
	"camera": '<path d="M4 8.3h3.4L9 5.7h6l1.6 2.6H20a1.2 1.2 0 0 1 1.2 1.2v8.1a1.2 1.2 0 0 1-1.2 1.2H4a1.2 1.2 0 0 1-1.2-1.2V9.5A1.2 1.2 0 0 1 4 8.3z"/><circle cx="12" cy="13.3" r="3.3"/>',
	"ibis": '<rect x="3" y="3.6" width="18" height="16.8" rx="2.2"/><rect x="6" y="6.6" width="12" height="4.4" rx=".6"/><g fill="#fff" stroke="none"><circle cx="7.4" cy="14.2" r="1"/><circle cx="12" cy="14.2" r="1"/><circle cx="16.6" cy="14.2" r="1"/><circle cx="7.4" cy="17.4" r="1"/><circle cx="12" cy="17.4" r="1"/><circle cx="16.6" cy="17.4" r="1"/></g>',
	"": '<circle cx="12" cy="12" r="5"/>'}
## Gerechnet wird in Stufen dieser Breite, damit nicht jede Bildschirmgröße neue Bilder braucht.
const STEP_PX := 12

static var _made := {}


static func paint(on: CanvasItem, name: String, box: Rect2, color: Color) -> void:
	var side := minf(box.size.x, box.size.y)
	var shown := side * on.get_global_transform_with_canvas().get_scale().x * on.get_viewport().get_final_transform().get_scale().x
	on.draw_texture_rect(picture(name, ceili(clampf(shown, 12.0, 384.0) / STEP_PX) * STEP_PX), Rect2(box.get_center() - Vector2.ONE * side / 2.0, Vector2.ONE * side), false, color)


## Weißes Zeichen auf durchsichtigem Grund, pixels breit.
static func picture(name: String, pixels: int) -> Texture2D:
	var key := "%s/%d" % [name, pixels]
	if not _made.has(key):
		var image := Image.new()
		image.load_svg_from_string(HEAD + ART.get(name, ART[""]) + "</svg>", pixels / 24.0)
		image.fix_alpha_edges()
		_made[key] = ImageTexture.create_from_image(image)
	return _made[key]
