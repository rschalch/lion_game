extends RefCounted
## Helpers for visual tests: save a screenshot of the main viewport.
static func save(node: Node, path: String) -> void:
	await RenderingServer.frame_post_draw
	var img := node.get_viewport().get_texture().get_image()
	img.save_png(path)
	print("SHOT ", path)
