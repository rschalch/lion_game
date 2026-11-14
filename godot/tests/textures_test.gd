extends RefCounted
## Generates every Tex texture, times it, and (windowed) saves PNGs to args[0] (a directory).
## Headless: checks signatures/placeholders only (the dummy renderer draws nothing).
func run(root: Node, args: Array):
	var out: String = args[0] if args.size() else ""
	if out != "": DirAccess.make_dir_recursive_absolute(out)
	var T := {}
	var t0 := Time.get_ticks_usec()
	var lap := func(name: String, f: Callable):
		var a := Time.get_ticks_usec()
		T[name] = f.call()
		print("  %-14s record %6.1f ms" % [name, (Time.get_ticks_usec() - a) / 1000.0])
	lap.call("floor", func(): return Tex.floorTexture())
	lap.call("floorTint", func(): return Tex.floorTexture([206, 212, 214]))
	lap.call("noise", func(): return Tex.plainNoiseTexture("#6a6762", 18))
	lap.call("roof", func(): return Tex.plainNoiseTexture("#3e3d3a", 26, 6000))
	lap.call("shutter", func(): return Tex.shutterTexture())
	lap.call("steps", func(): return Tex.stepsTexture())
	lap.call("sign", func(): return Tex.signTexture("OPERATIONS · SECURITY", {"fg": "#4aa8ff", "bg": "#0a0a0c", "glow": "#4aa8ff"}))
	lap.call("signPlain", func(): return Tex.signTexture("HALVORSEN GALLERIA", {"fg": "#cfc6b4", "bg": "#18181a"}))
	lap.call("glow", func(): return Tex.glowTexture())
	lap.call("window", func(): return Tex.windowTexture(true))
	lap.call("helipad", func(): return Tex.helipadTexture())
	lap.call("screen", func(): return Tex.screenTexture())
	lap.call("exit", func(): return Tex.exitTexture())
	lap.call("marble", func(): return Tex.marbleTexture())
	lap.call("water", func(): return Tex.waterTexture())
	var icons := ["cup", "glass", "cone", "star", "heart", "bolt", "note", "fork", "eye", "diamond"]
	var words := ["Brew Bros CAFE", "Velvet BAR", "Gelato ICE", "Starlight", "BELLA Beauty", "VOLT Gadgets", "Vinyl MUSIC", "Noodle GRILL", "Iris OPTICS", "Gemma JEWELS"]
	var cols := ["#ff3fa4", "#3fd8ff", "#ffd27a", "#9cff8a", "#ff5a2a", "#b06aff"]
	for i in icons.size():
		var k := i
		lap.call("neon_" + icons[k], func(): return Tex.neonSignTexture(words[k], cols[k % cols.size()], {"font": Tex.NEON_FONTS[k % Tex.NEON_FONTS.size()], "icon": icons[k]}))
	lap.call("neon_noframe", func(): return Tex.neonSignTexture("Since 1987", "#ffd27a", {"font": '"Yellowtail"', "frame": false}))
	lap.call("neon_monoton", func(): return Tex.neonSignTexture("HALVORSEN", "#ff3fa4", {"font": '"Monoton"', "frame": false}))
	for k in 3:
		var kk := k
		lap.call("facade%d" % k, func(): return Tex.facadeTextures(kk, 1 + kk * 7))
	lap.call("shop", func(): return Tex.shopfrontTextures(5))
	lap.call("shop2", func(): return Tex.shopfrontTextures(11))
	lap.call("asphalt", func(): return Tex.asphaltTexture())
	lap.call("paving", func(): return Tex.pavingTexture())
	lap.call("grass", func(): return Tex.grassTexture())
	var atlas := Tex.SignAtlas.new()
	var uv: Dictionary
	for n in ["PIXEL PALACE", "ROSA BLOOM", "THE BUTCHER", "QUANTUM COMPUTERS & PHONES EXTRA LONG NAME", "ONYX", "CAFÉ NERO"]: uv = atlas.add(n)
	T["atlas"] = atlas.tex
	print("record total %.1f ms, last atlas uv %s" % [(Time.get_ticks_usec() - t0) / 1000.0, uv])
	for k in T:
		var v = T[k]
		for t in ([v.map, v.emissiveMap] if v is Dictionary else [v]):
			assert(t is Texture2D)
	var t1 := Time.get_ticks_usec()
	await Tex.finalize()
	print("drawn in %.1f ms wall (%d rounds, render/readback %.1f ms), textures %d, VRAM %.1f MB" % [(Time.get_ticks_usec() - t1) / 1000.0, Tex.stats.rounds, Tex.stats.render_ms, Tex.stats.textures, Tex.stats.bytes / 1048576.0])
	if out != "" and DisplayServer.get_name() != "headless":
		for k in T:
			var v = T[k]
			var list: Array = [[k, v.map], [k + "_em", v.emissiveMap]] if v is Dictionary else [[k, v]]
			for e in list:
				var img: Image = e[1].get_image()
				if img.is_compressed(): img.decompress()
				img.clear_mipmaps(); img.flip_y()   # back to canvas orientation
				img.save_png(out.path_join(e[0] + ".png"))
		# contact sheets: wide ones stacked, square ones in a 4-wide grid at 256 px
		var wide := Image.create(1024, 1400, false, Image.FORMAT_RGBA8); wide.fill(Color(0.25, 0, 0.25))
		var y := 0
		for n in ["sign", "signPlain", "exit", "screen", "shop", "shop_em", "shop2", "shop2_em", "shutter", "neon_noframe", "neon_bolt"]:
			var im := Image.load_from_file(out.path_join(n + ".png"))
			if im.get_width() > 1024: im.resize(1024, im.get_height() * 1024 / im.get_width())
			im.convert(Image.FORMAT_RGBA8)
			wide.blit_rect(im, Rect2i(Vector2i.ZERO, im.get_size()), Vector2i(0, y)); y += im.get_height() + 8
		wide.save_png(out.path_join("_sheet1.png"))
		var sq := Image.create(4 * 264, 4 * 264, false, Image.FORMAT_RGBA8); sq.fill(Color(0.25, 0, 0.25))
		var i := 0
		for n in ["floor", "marble", "asphalt", "facade0", "facade0_em", "facade1", "facade1_em", "facade2", "facade2_em", "helipad", "window", "water", "grass", "paving", "noise", "glow"]:
			var im := Image.load_from_file(out.path_join(n + ".png"))
			im.convert(Image.FORMAT_RGBA8); im.resize(256, 256)
			sq.blit_rect(im, Rect2i(0, 0, 256, 256), Vector2i((i % 4) * 264, (i / 4) * 264)); i += 1
		sq.save_png(out.path_join("_sheet2.png"))
		print("saved to ", out)
	return 0
