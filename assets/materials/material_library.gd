extends RefCounted

const Textures = preload("res://assets/textures/texture_factory.gd")
const OCHRE := Color("e2ad3b")
const STEEL := Color("48545a")
const RUBBER := Color("191d22")
const BLUE := Color("22639d")
static var _cache: Dictionary[String, StandardMaterial3D] = {}


static func surface(
	tint: Color,
	pattern: StringName = &"",
	emission: float = 0.0,
	uv_scale: Vector3 = Vector3.ONE,
	triplanar: bool = false,
	metallic: float = 0.0,
	roughness_override: float = -1.0
) -> StandardMaterial3D:
	var key: String = "%s/%s/%.3f/%s/%s/%.2f/%.2f" % [
		tint.to_html(),
		pattern,
		emission,
		str(uv_scale),
		str(triplanar),
		metallic,
		roughness_override,
	]
	if not _cache.has(key):
		var mat := StandardMaterial3D.new()
		mat.albedo_color = tint
		mat.metallic = metallic
		mat.roughness = roughness_override if roughness_override >= 0.0 else (0.88 if pattern != &"" else 0.68)
		if pattern != &"":
			mat.albedo_texture = Textures.texture(pattern)
			mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			mat.uv1_scale = uv_scale
			mat.uv1_triplanar = triplanar
		if emission > 0.0:
			mat.emission_enabled = true
			mat.emission = tint
			mat.emission_energy_multiplier = emission
		_cache[key] = mat
	return _cache[key]


static func accent(tint: Color = Color("ffbf30")) -> StandardMaterial3D:
	return surface(tint, &"", 1.35)
