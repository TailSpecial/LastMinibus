class_name FlickerChecker
extends RefCounted
## Permanent geometry, material, texture, and camera anti-flicker auditor for LastMinibus.
## Detects:
##  1. Same-facing coplanar / near-coplanar overlapping mesh faces (Z-fighting)
##  2. Concentric overlapping CylinderMesh shells with insufficient radial separation
##  3. Label3D nodes placed flush (< 8 mm) against a parallel mesh face
##  4. Procedural ImageTextures missing mipmaps or anisotropic filtering (texture shimmer)
##  5. Camera3D near/far ratios that collapse depth-buffer precision

const NORMAL_DOT_THRESHOLD: float = 0.992
const OVERLAP_AXIS_MIN_M: float = 0.012
const OVERLAP_AREA_MIN_M2: float = 0.0008
const LABEL_MIN_GAP_M: float = 0.008
const CYLINDER_RADIAL_MIN_GAP_M: float = 0.018
const CAMERA_MIN_NEAR_M: float = 0.08
const CAMERA_MAX_FAR_NEAR_RATIO: float = 12000.0


static func audit_subtree(root: Node, options: Dictionary = {}) -> Array[String]:
	var issues: Array[String] = []
	if not is_instance_valid(root):
		return ["Invalid root node passed to FlickerChecker"]

	var min_face_gap: float = float(options.get("min_face_gap", 0.008))
	var world_horizontal_gap: float = float(options.get("world_horizontal_gap", 0.03))
	var max_issues: int = int(options.get("max_issues", 40))
	var check_cameras: bool = bool(options.get("check_cameras", true))

	var faces: Array[Dictionary] = []
	var cylinders: Array[Dictionary] = []
	var labels: Array[Dictionary] = []
	var checked_materials: Dictionary = {}

	_collect_nodes(root, root, faces, cylinders, labels, checked_materials, issues, check_cameras, max_issues)
	_check_face_pairs(faces, min_face_gap, world_horizontal_gap, issues, max_issues)
	_check_cylinder_pairs(cylinders, issues, max_issues)
	_check_labels_against_faces(labels, faces, issues, max_issues)

	return issues


static func _collect_nodes(
	node: Node,
	root: Node,
	faces: Array[Dictionary],
	cylinders: Array[Dictionary],
	labels: Array[Dictionary],
	checked_materials: Dictionary,
	issues: Array[String],
	check_cameras: bool,
	max_issues: int
) -> void:
	if issues.size() >= max_issues:
		return
	if node is Node3D and not (node as Node3D).is_visible_in_tree():
		return

	if check_cameras and node is Camera3D:
		var cam: Camera3D = node as Camera3D
		var ratio: float = cam.far / maxf(0.0001, cam.near)
		if cam.near < CAMERA_MIN_NEAR_M:
			issues.append("CAMERA near=%.3f < %.2f at %s" % [cam.near, CAMERA_MIN_NEAR_M, _rel_path(root, cam)])
		if ratio > CAMERA_MAX_FAR_NEAR_RATIO:
			issues.append("CAMERA far/near=%.0f > %.0f (near=%.3f far=%.1f) at %s" % [
				ratio, CAMERA_MAX_FAR_NEAR_RATIO, cam.near, cam.far, _rel_path(root, cam)
			])

	if node is MeshInstance3D:
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi.mesh != null:
			_audit_mesh_materials(mi, root, checked_materials, issues, max_issues)
			_extract_mesh_geometry(mi, root, faces, cylinders, issues, max_issues)
	elif node is MultiMeshInstance3D:
		var mmi: MultiMeshInstance3D = node as MultiMeshInstance3D
		if mmi.multimesh != null and mmi.multimesh.mesh != null:
			_audit_material(mmi.material_override, root, mmi, checked_materials, issues, max_issues)
			_extract_multimesh_geometry(mmi, root, faces)
	elif node is Label3D:
		var lbl: Label3D = node as Label3D
		if lbl.billboard == BaseMaterial3D.BILLBOARD_DISABLED and not lbl.text.is_empty():
			if not lbl.shaded:
				issues.append("GLOWING unshaded Label3D sign at %s ('%s')" % [_rel_path(root, lbl), lbl.text.left(24)])
			var xform: Transform3D = lbl.global_transform
			var n: Vector3 = xform.basis.z.normalized()
			var u: Vector3 = xform.basis.x.normalized()
			var v: Vector3 = xform.basis.y.normalized()
			var approx_w: float = maxf(0.15, float(lbl.text.length()) * lbl.font_size * lbl.pixel_size * 0.25)
			var approx_h: float = maxf(0.08, lbl.font_size * lbl.pixel_size * 0.45)
			labels.append({
				"node": lbl,
				"path": _rel_path(root, lbl),
				"center": xform.origin,
				"normal": n,
				"u": u,
				"v": v,
				"hu": approx_w * 0.5,
				"hv": approx_h * 0.5,
			})

	for child: Node in node.get_children():
		_collect_nodes(child, root, faces, cylinders, labels, checked_materials, issues, check_cameras, max_issues)


static func _audit_mesh_materials(
	mi: MeshInstance3D,
	root: Node,
	checked_materials: Dictionary,
	issues: Array[String],
	max_issues: int
) -> void:
	if mi.material_override != null:
		_audit_material(mi.material_override, root, mi, checked_materials, issues, max_issues)
	for s: int in range(mi.mesh.get_surface_count()):
		var mat: Material = mi.get_surface_override_material(s)
		if mat == null:
			mat = mi.mesh.surface_get_material(s)
		if mat != null:
			_audit_material(mat, root, mi, checked_materials, issues, max_issues)


static func _audit_material(
	mat: Material,
	root: Node,
	owner_node: Node,
	checked_materials: Dictionary,
	issues: Array[String],
	max_issues: int
) -> void:
	if mat == null or issues.size() >= max_issues:
		return
	var mid: int = mat.get_instance_id()
	if checked_materials.has(mid):
		return
	checked_materials[mid] = true
	if mat is BaseMaterial3D:
		var bmat: BaseMaterial3D = mat as BaseMaterial3D
		if bmat.albedo_texture != null:
			if bmat.albedo_texture is ImageTexture:
				var img: Image = (bmat.albedo_texture as ImageTexture).get_image()
				if img != null and not img.has_mipmaps():
					issues.append("TEXTURE missing mipmaps on %s" % _rel_path(root, owner_node))
			if bmat.texture_filter != BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC:
				issues.append("MATERIAL non-anisotropic filter (%d) on %s" % [bmat.texture_filter, _rel_path(root, owner_node)])


static func _extract_mesh_geometry(
	mi: MeshInstance3D,
	root: Node,
	faces: Array[Dictionary],
	cylinders: Array[Dictionary],
	issues: Array[String],
	max_issues: int
) -> void:
	var xform: Transform3D = mi.global_transform
	var path: String = _rel_path(root, mi)
	var is_transparent: bool = _is_transparent_mesh(mi)
	var mesh: Mesh = mi.mesh

	if mesh is BoxMesh:
		var b: BoxMesh = mesh as BoxMesh
		_append_box_faces(faces, mi, path, xform, b.size, is_transparent, false)
	elif mesh is QuadMesh:
		var q: QuadMesh = mesh as QuadMesh
		_append_quad_face(faces, mi, path, xform, q.size, is_transparent, false)
	elif mesh is PlaneMesh:
		var p: PlaneMesh = mesh as PlaneMesh
		var basis: Basis = xform.basis
		var sx: Vector3 = basis.x
		var sz: Vector3 = basis.z
		var ny: Vector3 = basis.y.normalized()
		faces.append({
			"node": mi,
			"path": path,
			"center": xform.origin,
			"normal": ny,
			"u": sx.normalized(),
			"v": sz.normalized(),
			"hu": p.size.x * 0.5 * sx.length(),
			"hv": p.size.y * 0.5 * sz.length(),
			"transparent": is_transparent,
			"large_world": maxf(p.size.x * sx.length(), p.size.y * sz.length()) >= 6.0,
		})
	elif mesh is CylinderMesh:
		var c: CylinderMesh = mesh as CylinderMesh
		var axis_vec: Vector3 = xform.basis.y
		var axis_len: float = axis_vec.length()
		var rad_scale: float = maxf(xform.basis.x.length(), xform.basis.z.length())
		cylinders.append({
			"node": mi,
			"path": path,
			"center": xform.origin,
			"axis": axis_vec.normalized(),
			"half_h": c.height * 0.5 * axis_len,
			"r_top": c.top_radius * rad_scale,
			"r_bot": c.bottom_radius * rad_scale,
		})
	elif mesh is ArrayMesh:
		# Sample actual triangle surfaces of ArrayMesh so split/curved road & shoulder strips
		# never produce false positives from hollow combined AABBs, while catching both
		# cross-node overlap AND internal baked-primitive Z-fighting inside a single ArrayMesh.
		var am: ArrayMesh = mesh as ArrayMesh
		var internal_tris: Array[Dictionary] = []
		var aabb_size: Vector3 = am.get_aabb().size
		var is_small_prop: bool = maxf(aabb_size.x, maxf(aabb_size.y, aabb_size.z)) <= 2.2
		for surf_idx: int in range(am.get_surface_count()):
			var arrays: Array = am.surface_get_arrays(surf_idx)
			if arrays.is_empty():
				continue
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array
			if verts.size() < 3:
				continue
			var idx_var: Variant = arrays[Mesh.ARRAY_INDEX]
			var idx_arr: PackedInt32Array = idx_var as PackedInt32Array if idx_var is PackedInt32Array else PackedInt32Array()
			var col_var: Variant = arrays[Mesh.ARRAY_COLOR]
			var col_arr: PackedColorArray = col_var as PackedColorArray if col_var is PackedColorArray else PackedColorArray()
			var tri_count: int = (idx_arr.size() / 3) if not idx_arr.is_empty() else (verts.size() / 3)
			var step: int = 1 if (is_small_prop and tri_count <= 900) else maxi(1, tri_count / 64)
			var ti: int = 0
			while ti < tri_count:
				var i0: int = idx_arr[ti * 3] if not idx_arr.is_empty() else ti * 3
				var i1: int = idx_arr[ti * 3 + 1] if not idx_arr.is_empty() else ti * 3 + 1
				var i2: int = idx_arr[ti * 3 + 2] if not idx_arr.is_empty() else ti * 3 + 2
				var p0: Vector3 = xform * verts[i0]
				var p1: Vector3 = xform * verts[i1]
				var p2: Vector3 = xform * verts[i2]
				var e1: Vector3 = p1 - p0
				var e2: Vector3 = p2 - p0
				var cross: Vector3 = e1.cross(e2)
				var area2: float = cross.length()
				if area2 > 0.00004:
					var n: Vector3 = cross / area2
					var col: Color = col_arr[i0] if i0 < col_arr.size() else Color.WHITE
					if is_small_prop and area2 > 0.0001:
						internal_tris.append({
							"p0": p0, "p1": p1, "p2": p2,
							"c": (p0 + p1 + p2) / 3.0,
							"n": n,
							"col": col,
						})
				if area2 > 0.01:
					var n2: Vector3 = cross / area2
					var u: Vector3 = Vector3.RIGHT if absf(n2.y) > 0.95 else e1.normalized()
					var v: Vector3 = n2.cross(u).normalized()
					u = v.cross(n2).normalized()
					var c: Vector3 = (p0 + p1 + p2) / 3.0
					var q0: Vector3 = c.lerp(p0, 0.45)
					var q1: Vector3 = c.lerp(p1, 0.45)
					var q2: Vector3 = c.lerp(p2, 0.45)
					var min_u: float = minf((q0 - c).dot(u), minf((q1 - c).dot(u), (q2 - c).dot(u)))
					var max_u: float = maxf((q0 - c).dot(u), maxf((q1 - c).dot(u), (q2 - c).dot(u)))
					var min_v: float = minf((q0 - c).dot(v), minf((q1 - c).dot(v), (q2 - c).dot(v)))
					var max_v: float = maxf((q0 - c).dot(v), maxf((q1 - c).dot(v), (q2 - c).dot(v)))
					var hu: float = (max_u - min_u) * 0.5
					var hv: float = (max_v - min_v) * 0.5
					var mid: Vector3 = c + u * ((min_u + max_u) * 0.5) + v * ((min_v + max_v) * 0.5)
					faces.append({
						"node": mi,
						"path": path,
						"center": mid,
						"normal": n2,
						"u": u,
						"v": v,
						"hu": hu,
						"hv": hv,
						"transparent": is_transparent,
						"large_world": maxf(hu, hv) >= 1.5,
					})
				ti += step
		if is_small_prop and internal_tris.size() >= 2:
			_check_internal_arraymesh_tris(internal_tris, path, issues, max_issues)


static func _extract_multimesh_geometry(
	mmi: MultiMeshInstance3D,
	root: Node,
	faces: Array[Dictionary]
) -> void:
	var mm: MultiMesh = mmi.multimesh
	if mm == null or not (mm.mesh is BoxMesh or mm.mesh is QuadMesh or mm.mesh is PlaneMesh):
		return
	var count: int = mini(mm.instance_count, 24)
	var path: String = _rel_path(root, mmi)
	var is_transparent: bool = mmi.material_override is BaseMaterial3D and (mmi.material_override as BaseMaterial3D).transparency != BaseMaterial3D.TRANSPARENCY_DISABLED
	# Note: Godot's headless Dummy renderer does not store MultiMesh instance transforms in RenderingServer
	# (get_instance_transform returns IDENTITY for every instance). Detect that and avoid false-positive
	# self/sibling overlap when running headless; live/Vulkan runs get full instance checking.
	if count >= 2 and mm.get_instance_transform(0) == Transform3D.IDENTITY and mm.get_instance_transform(1) == Transform3D.IDENTITY:
		return
	for i: int in range(count):
		var inst_xf: Transform3D = mmi.global_transform * mm.get_instance_transform(i)
		if mm.mesh is BoxMesh:
			var b: BoxMesh = mm.mesh as BoxMesh
			# Check top (+Y) face of multimesh road markings/slabs against road deck
			var sy: Vector3 = inst_xf.basis.y
			var sx: Vector3 = inst_xf.basis.x
			var sz: Vector3 = inst_xf.basis.z
			var ny: Vector3 = sy.normalized()
			var hy: float = b.size.y * 0.5 * sy.length()
			faces.append({
				"node": mmi,
				"path": "%s[%d]" % [path, i],
				"center": inst_xf.origin + ny * hy,
				"normal": ny,
				"u": sx.normalized(),
				"v": sz.normalized(),
				"hu": b.size.x * 0.5 * sx.length(),
				"hv": b.size.z * 0.5 * sz.length(),
				"transparent": is_transparent,
				"large_world": true,
			})


static func _append_box_faces(
	faces: Array[Dictionary],
	node: Node,
	path: String,
	xform: Transform3D,
	size: Vector3,
	is_transparent: bool,
	force_large: bool
) -> void:
	var bx: Vector3 = xform.basis.x
	var by: Vector3 = xform.basis.y
	var bz: Vector3 = xform.basis.z
	var hx: float = size.x * 0.5 * bx.length()
	var hy: float = size.y * 0.5 * by.length()
	var hz: float = size.z * 0.5 * bz.length()
	var ux: Vector3 = bx.normalized()
	var uy: Vector3 = by.normalized()
	var uz: Vector3 = bz.normalized()
	var is_large: bool = force_large or maxf(hx, maxf(hy, hz)) >= 3.0

	var specs: Array[Array] = [
		[ux, hx, uy, hy, uz, hz],
		[-ux, hx, uy, hy, uz, hz],
		[uy, hy, ux, hx, uz, hz],
		[-uy, hy, ux, hx, uz, hz],
		[uz, hz, ux, hx, uy, hy],
		[-uz, hz, ux, hx, uy, hy],
	]
	for sp: Array in specs:
		var n: Vector3 = sp[0] as Vector3
		var dn: float = float(sp[1])
		faces.append({
			"node": node,
			"path": path,
			"center": xform.origin + n * dn,
			"normal": n,
			"u": sp[2] as Vector3,
			"v": sp[4] as Vector3,
			"hu": float(sp[3]),
			"hv": float(sp[5]),
			"transparent": is_transparent,
			"large_world": is_large,
		})


static func _append_quad_face(
	faces: Array[Dictionary],
	node: Node,
	path: String,
	xform: Transform3D,
	size: Vector2,
	is_transparent: bool,
	force_large: bool
) -> void:
	var bx: Vector3 = xform.basis.x
	var by: Vector3 = xform.basis.y
	var bz: Vector3 = xform.basis.z
	var hx: float = size.x * 0.5 * bx.length()
	var hy: float = size.y * 0.5 * by.length()
	faces.append({
		"node": node,
		"path": path,
		"center": xform.origin,
		"normal": bz.normalized(),
		"u": bx.normalized(),
		"v": by.normalized(),
		"hu": hx,
		"hv": hy,
		"transparent": is_transparent,
		"large_world": force_large or maxf(hx, hy) >= 3.0,
	})


static func _check_face_pairs(
	faces: Array[Dictionary],
	min_face_gap: float,
	world_horizontal_gap: float,
	issues: Array[String],
	max_issues: int
) -> void:
	var count: int = faces.size()
	var reported_pairs: Dictionary = {}
	for i: int in range(count):
		if issues.size() >= max_issues:
			return
		var a: Dictionary = faces[i]
		var an: Vector3 = a["normal"] as Vector3
		var ac: Vector3 = a["center"] as Vector3
		var au: Vector3 = a["u"] as Vector3
		var av: Vector3 = a["v"] as Vector3
		var ahu: float = float(a["hu"])
		var ahv: float = float(a["hv"])
		var a_rad: float = sqrt(ahu * ahu + ahv * ahv)
		for j: int in range(i + 1, count):
			var b: Dictionary = faces[j]
			if a["node"] == b["node"]:
				continue
			var bn: Vector3 = b["normal"] as Vector3
			# Only same-facing parallel faces visibly Z-fight from the exterior
			if an.dot(bn) < NORMAL_DOT_THRESHOLD:
				continue
			var bc: Vector3 = b["center"] as Vector3
			var diff: Vector3 = bc - ac
			var plane_gap: float = absf(diff.dot(an))
			var is_world_horiz: bool = (bool(a["large_world"]) or bool(b["large_world"])) and absf(an.y) > 0.95
			var threshold: float = world_horizontal_gap if is_world_horiz else min_face_gap
			if plane_gap >= threshold:
				continue
			var bhu: float = float(b["hu"])
			var bhv: float = float(b["hv"])
			var b_rad: float = sqrt(bhu * bhu + bhv * bhv)
			if diff.length_squared() > (a_rad + b_rad + 0.05) * (a_rad + b_rad + 0.05):
				continue

			# Project B's rectangle extents onto A's (u, v) axes and vice versa (SAT overlap check)
			var bu: Vector3 = b["u"] as Vector3
			var bv: Vector3 = b["v"] as Vector3
			var b_proj_au: float = absf(bu.dot(au)) * bhu + absf(bv.dot(au)) * bhv
			var b_proj_av: float = absf(bu.dot(av)) * bhu + absf(bv.dot(av)) * bhv
			var ov_au: float = (ahu + b_proj_au) - absf(diff.dot(au))
			var ov_av: float = (ahv + b_proj_av) - absf(diff.dot(av))
			if ov_au <= OVERLAP_AXIS_MIN_M or ov_av <= OVERLAP_AXIS_MIN_M:
				continue

			var a_proj_bu: float = absf(au.dot(bu)) * ahu + absf(av.dot(bu)) * ahv
			var a_proj_bv: float = absf(au.dot(bv)) * ahu + absf(av.dot(bv)) * ahv
			var ov_bu: float = (bhu + a_proj_bu) - absf(diff.dot(bu))
			var ov_bv: float = (bhv + a_proj_bv) - absf(diff.dot(bv))
			if ov_bu <= OVERLAP_AXIS_MIN_M or ov_bv <= OVERLAP_AXIS_MIN_M:
				continue

			var area_est: float = minf(ov_au * ov_av, ov_bu * ov_bv)
			if area_est < OVERLAP_AREA_MIN_M2:
				continue

			var key: String = "%s|%s" % [str(a["path"]), str(b["path"])]
			if reported_pairs.has(key):
				continue
			reported_pairs[key] = true
			issues.append("Z-FIGHTING faces gap=%.4fm (<%.3fm) overlap=%.3fx%.3fm between %s and %s" % [
				plane_gap, threshold, minf(ov_au, ov_bu), minf(ov_av, ov_bv), str(a["path"]), str(b["path"])
			])
			if issues.size() >= max_issues:
				return


static func _check_cylinder_pairs(
	cylinders: Array[Dictionary],
	issues: Array[String],
	max_issues: int
) -> void:
	var count: int = cylinders.size()
	for i: int in range(count):
		if issues.size() >= max_issues:
			return
		var a: Dictionary = cylinders[i]
		var a_ax: Vector3 = a["axis"] as Vector3
		var a_c: Vector3 = a["center"] as Vector3
		var a_hh: float = float(a["half_h"])
		for j: int in range(i + 1, count):
			var b: Dictionary = cylinders[j]
			if a["node"] == b["node"]:
				continue
			var b_ax: Vector3 = b["axis"] as Vector3
			if absf(a_ax.dot(b_ax)) < 0.99:
				continue
			var diff: Vector3 = (b["center"] as Vector3) - a_c
			var axial: float = diff.dot(a_ax)
			var lateral: float = (diff - a_ax * axial).length()
			if lateral > 0.03:
				continue
			var ov_h: float = (a_hh + float(b["half_h"])) - absf(axial)
			if ov_h <= 0.02:
				continue
			# Estimate cylinder A's radius at cylinder B's center height
			var t_a: float = clampf((axial + a_hh) / maxf(0.001, 2.0 * a_hh), 0.0, 1.0)
			var r_a: float = lerpf(float(a["r_bot"]), float(a["r_top"]), t_a)
			var r_b: float = (float(b["r_bot"]) + float(b["r_top"])) * 0.5
			var dr: float = absf(r_a - r_b)
			if dr < CYLINDER_RADIAL_MIN_GAP_M:
				issues.append("Z-FIGHTING concentric cylinders dr=%.4fm (<%.3fm) between %s and %s" % [
					dr, CYLINDER_RADIAL_MIN_GAP_M, str(a["path"]), str(b["path"])
				])
				if issues.size() >= max_issues:
					return


static func _check_labels_against_faces(
	labels: Array[Dictionary],
	faces: Array[Dictionary],
	issues: Array[String],
	max_issues: int
) -> void:
	for lbl: Dictionary in labels:
		if issues.size() >= max_issues:
			return
		var ln: Vector3 = lbl["normal"] as Vector3
		var lc: Vector3 = lbl["center"] as Vector3
		var lu: Vector3 = lbl["u"] as Vector3
		var lv: Vector3 = lbl["v"] as Vector3
		var lhu: float = float(lbl["hu"])
		var lhv: float = float(lbl["hv"])
		for f: Dictionary in faces:
			var fn: Vector3 = f["normal"] as Vector3
			if absf(ln.dot(fn)) < NORMAL_DOT_THRESHOLD:
				continue
			var diff: Vector3 = lc - (f["center"] as Vector3)
			var plane_gap: float = absf(diff.dot(fn))
			if plane_gap >= LABEL_MIN_GAP_M:
				continue
			var fu: Vector3 = f["u"] as Vector3
			var fv: Vector3 = f["v"] as Vector3
			var fhu: float = float(f["hu"])
			var fhv: float = float(f["hv"])
			var ov_u: float = (fhu + absf(lu.dot(fu)) * lhu + absf(lv.dot(fu)) * lhv) - absf(diff.dot(fu))
			var ov_v: float = (fhv + absf(lu.dot(fv)) * lhu + absf(lv.dot(fv)) * lhv) - absf(diff.dot(fv))
			if ov_u > 0.02 and ov_v > 0.02:
				issues.append("Z-FIGHTING Label3D gap=%.4fm (<%.3fm) %s against %s" % [
					plane_gap, LABEL_MIN_GAP_M, str(lbl["path"]), str(f["path"])
				])
				break


static func _is_transparent_mesh(mi: MeshInstance3D) -> bool:
	var mat: Material = mi.material_override
	if mat == null and mi.mesh != null and mi.mesh.get_surface_count() > 0:
		mat = mi.mesh.surface_get_material(0)
	if mat is BaseMaterial3D:
		return (mat as BaseMaterial3D).transparency != BaseMaterial3D.TRANSPARENCY_DISABLED
	return false


static func _rel_path(root: Node, node: Node) -> String:
	if root == node:
		return root.name
	if root.is_ancestor_of(node):
		return str(root.get_path_to(node))
	return node.name


static func _check_internal_arraymesh_tris(
	tris: Array[Dictionary],
	path: String,
	issues: Array[String],
	max_issues: int
) -> void:
	## Detects same-facing coplanar overlapping triangles inside a single baked ArrayMesh
	## (such as overlapping primitives in ItemMeshFactory).
	var count: int = tris.size()
	for i: int in range(count):
		if issues.size() >= max_issues:
			return
		var a: Dictionary = tris[i]
		var an: Vector3 = a["n"] as Vector3
		var ac: Vector3 = a["c"] as Vector3
		var ap0: Vector3 = a["p0"] as Vector3
		var ap1: Vector3 = a["p1"] as Vector3
		var ap2: Vector3 = a["p2"] as Vector3
		for j: int in range(i + 1, count):
			var b: Dictionary = tris[j]
			var bn: Vector3 = b["n"] as Vector3
			if an.dot(bn) < NORMAL_DOT_THRESHOLD:
				continue
			var bc: Vector3 = b["c"] as Vector3
			var gap: float = absf((bc - ac).dot(an))
			if gap >= 0.004:
				continue
			var bp0: Vector3 = b["p0"] as Vector3
			var bp1: Vector3 = b["p1"] as Vector3
			var bp2: Vector3 = b["p2"] as Vector3
			# Skip sibling triangles of the same quad/mesh cap sharing 2 vertices
			if _shared_vertex_count(ap0, ap1, ap2, bp0, bp1, bp2) >= 2:
				continue
			# Project centroid & interior sample points of B onto A's plane and test strict interior containment
			var b_proj: Vector3 = bc - an * (bc - ac).dot(an)
			var a_proj: Vector3 = ac - bn * (ac - bc).dot(bn)
			if _point_strictly_in_tri(b_proj, ap0, ap1, ap2, an) or _point_strictly_in_tri(a_proj, bp0, bp1, bp2, bn):
				issues.append("INTERNAL Z-FIGHTING inside baked ArrayMesh gap=%.4fm (<0.004m) at %s" % [gap, path])
				return


static func _shared_vertex_count(
	a0: Vector3, a1: Vector3, a2: Vector3,
	b0: Vector3, b1: Vector3, b2: Vector3
) -> int:
	var shared: int = 0
	for va: Vector3 in [a0, a1, a2]:
		for vb: Vector3 in [b0, b1, b2]:
			if va.distance_squared_to(vb) < 0.000004:
				shared += 1
				break
	return shared


static func _point_strictly_in_tri(p: Vector3, a: Vector3, b: Vector3, c: Vector3, n: Vector3) -> bool:
	var c0: float = (b - a).cross(p - a).dot(n)
	var c1: float = (c - b).cross(p - b).dot(n)
	var c2: float = (a - c).cross(p - c).dot(n)
	var eps: float = 0.00002
	return c0 > eps and c1 > eps and c2 > eps
