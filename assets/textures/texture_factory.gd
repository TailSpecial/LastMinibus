extends RefCounted
## Repeating materials. One cached image per pattern, including UI paper.
static var _textures: Dictionary[StringName, ImageTexture] = {}


static func texture(pattern: StringName) -> ImageTexture:
	if _textures.has(pattern):
		return _textures[pattern]
	var rng := RandomNumberGenerator.new()
	rng.seed = 2034
	var noise := FastNoiseLite.new()
	noise.seed = 34
	noise.frequency = 0.045
	var image := Image.create_empty(128, 128, false, Image.FORMAT_RGB8)
	for y: int in 128:
		for x: int in 128:
			var grit: float = rng.randf_range(-1, 1)
			var n: float = noise.get_noise_2d(x, y)
			var color: Color
			match pattern:
				&"rust":
					var oxide: float = smoothstep(0.23, 0.48, n + grit * 0.13)
					color = Color("e6daae").lerp(Color("8e492c"), oxide) * (0.95 + grit * 0.07)
				&"asphalt":
					color = Color("52535a") * (0.88 + grit * 0.32 + n * 0.25)
					if grit > 0.95:
						color *= 1.45
				&"concrete":
					color = Color("acaa9e") * (0.94 + n * 0.19 + grit * 0.07)
					if x < 2 or y % 64 < 2:
						color *= 0.58
				&"birch":
					var bark: float = noise.get_noise_2d(x * 0.9, y * 9.0)
					color = Color("d7d4be").lerp(Color("312b29"), smoothstep(0.28, 0.42, bark))
				&"carpet":
					var d: int = absi(x % 64 - 32) + absi(y % 64 - 32)
					color = Color("8b2521")
					if d % 16 < 3 or d < 6:
						color = Color("d9a968")
					elif d % 16 < 6 or d > 44:
						color = Color("452633")
					color *= 0.85 + 0.12 * ((x + y) % 2) + grit * 0.08
				_: # paper
					color = Color("e6dac0") * (1.0 + n * 0.038 + grit * 0.028)
					if grit < -0.992:
						color *= 0.83
			image.set_pixel(x, y, color)
	image.generate_mipmaps()
	_textures[pattern] = ImageTexture.create_from_image(image)
	return _textures[pattern]
