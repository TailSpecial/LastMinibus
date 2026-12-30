class_name SignBoard
extends RefCounted
## Physically-shaded weathered signboard plate helper.
## Replaces unshaded glowing Label3D signs with real mipmapped anisotropic PNG textures
## mounted on thin metal/enamel plates with zero Z-fighting.

const SIGNS_DIR: String = "res://assets/textures/signs/"

static var _mat_cache: Dictionary[String, StandardMaterial3D] = {}


static func material(sign_id: String, emission: float = 0.0) -> StandardMaterial3D:
	var key: String = "%s/%.2f" % [sign_id, emission]
	if _mat_cache.has(key):
		return _mat_cache[key]
	var mat := StandardMaterial3D.new()
	var path: String = SIGNS_DIR + sign_id + ".png"
	if ResourceLoader.exists(path):
		var tex: Texture2D = load(path) as Texture2D
		if tex != null:
			mat.albedo_texture = tex
			mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mat.albedo_color = Color.WHITE
	mat.roughness = 0.82
	mat.metallic = 0.08
	if emission > 0.0 and mat.albedo_texture != null:
		mat.emission_enabled = true
		mat.emission_texture = mat.albedo_texture
		mat.emission = Color(1.0, 0.92, 0.76)
		mat.emission_energy_multiplier = emission
	_mat_cache[key] = mat
	return mat


static func plate(
	parent: Node3D,
	sign_id: String,
	size: Vector2,
	pos: Vector3,
	rot_deg: Vector3 = Vector3.ZERO,
	double_sided: bool = false,
	emission: float = 0.0
) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = "Sign_" + sign_id
	var quad := QuadMesh.new()
	quad.size = size
	mi.mesh = quad
	var mat: StandardMaterial3D = material(sign_id, emission)
	if double_sided:
		mat = mat.duplicate() as StandardMaterial3D
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


static func resolve_sign_id(text: String) -> String:
	var up: String = text.to_upper()
	if "ГАРАЖ №" in up:
		return "garage_title"
	if "ВЫЕЗД НА ТРАССУ" in up:
		return "garage_exit"
	if "НЕ КУРИТЬ" in up:
		return "garage_no_smoking"
	if "ПЛАН ДО" in up:
		return "garage_plan"
	if "ПОСЛЕДНИЙ ЛИТР" in up:
		return "azs_canopy"
	if "КАССА" in up:
		return "azs_kiosk"
	if "АЗС" in up and "24" in up:
		return "azs_totem_head"
	if "ЦИФРОВОЙ" in up and "₽" in up:
		return "azs_totem_prices"
	if "АИ–92" in up or "АИ-92" in up:
		return "azs_pump_92"
	if "∞" in up:
		return "azs_pump_inf"
	if "ВОЗДУХ" in up:
		return "azs_air"
	if "АЗС СПРАВА" in up:
		return "azs_approach"
	if "ОЗОН-БЕРИЗ" in up:
		return "pvz_banner"
	if "ВЫДАЧА" in up:
		return "pvz_pickup"
	if "ПВЗ И ОСТАНОВКА" in up:
		return "pvz_approach"
	if "ГАРАЖНЫЙ КООПЕРАТИВ" in up:
		return "gsk_approach"
	if up in ["01", "02", "03", "04", "05"]:
		return "gsk_" + up
	if "ПОДЪЕЗД К НОРМАЛЬСКУ" in up:
		return "kpp_arch"
	if "ПВЗ-2034" in up:
		return "busstop_pvz"
	if "СОЮЗ-2034" in up:
		return "busstop_gsk"
	if "ТУПИК" in up:
		return "busstop_tupik"
	if "РЕЙС 404" in up:
		return "busstop_schedule"
	if up == "А":
		return "busstop_a"
	if "ТП-2034" in up:
		return "tp_2034"
	if "⚡" in up:
		return "tp_hazard"
	if "ПЛАТНАЯ ДОРОГА" in up:
		return "toll_sign"
	if "НОРМАЛЬСК" in up and "5.0" in up or ("НОРМАЛЬСК" in up and "1000 КМ" in up):
		return "road_norm_5km"
	if "НОРМАЛЬСК" in up and ("4.0" in up or "4.5" in up):
		return "road_norm_4km"
	if "НОРМАЛЬСК" in up and ("3.0" in up or "3.5" in up):
		return "road_norm_3km"
	if "НОРМАЛЬСК" in up and ("2.0" in up or "2.5" in up):
		return "road_norm_2km"
	if "НОРМАЛЬСК" in up and ("1.0" in up or "1.5" in up or "0.5" in up):
		return "road_norm_1km"
	if "НОРМАЛЬСК —" in up:
		return "road_norm_far"
	if "АВОСЬ ДОЕДЕМ" in up:
		return "billboard_0"
	if "ЖДЁТ ТЕБЯ" in up:
		return "billboard_1"
	if "КАРАЕТСЯ РКН" in up:
		return "billboard_2"
	if "БУДУЩЕЕ РЯДОМ" in up:
		return "billboard_3"
	if "ОЖИДАНИЕ" in up:
		return "menu_stop"
	if "Р К Н" in up or "Р  К  Н" in up:
		return "menu_rkn"
	return "garage_title"
