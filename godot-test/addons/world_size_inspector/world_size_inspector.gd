@tool
extends EditorPlugin

var _overlay: Control = null
var _label: Label = null
var _selected: Node3D = null
var _last_size: Vector3 = Vector3.ZERO


func _enter_tree() -> void:
	_build_overlay()
	get_editor_interface().get_selection().selection_changed.connect(_on_selection_changed)


func _exit_tree() -> void:
	var sel_obj = get_editor_interface().get_selection()
	if sel_obj.selection_changed.is_connected(_on_selection_changed):
		sel_obj.selection_changed.disconnect(_on_selection_changed)
	_remove_overlay()


# ── Overlay ──────────────────────────────────────────────────────────────────

func _build_overlay() -> void:
	_overlay = Control.new()
	_overlay.name = "WorldSizeInspectorOverlay"
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.08, 0.10, 0.88)
	style.border_color = Color(0.3, 0.7, 1.0, 0.7)
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(8)
	panel.add_theme_stylebox_override("panel", style)
	panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	panel.position = Vector2(8, 8)

	_label = Label.new()
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.add_theme_color_override("font_color", Color(0.85, 0.95, 1.0))
	_label.add_theme_font_size_override("font_size", 13)
	_label.text = ""

	panel.add_child(_label)
	_overlay.add_child(panel)
	_reattach_overlay()


func _reattach_overlay() -> void:
	if _overlay.get_parent():
		_overlay.get_parent().remove_child(_overlay)
	var vp := _get_3d_viewport_container()
	if vp:
		vp.add_child(_overlay)
	else:
		get_editor_interface().get_base_control().add_child(_overlay)


func _remove_overlay() -> void:
	if _overlay and is_instance_valid(_overlay):
		if _overlay.get_parent():
			_overlay.get_parent().remove_child(_overlay)
		_overlay.queue_free()
	_overlay = null
	_label = null


# ── Selection ────────────────────────────────────────────────────────────────

func _on_selection_changed() -> void:
	_selected = null
	_last_size = Vector3.ZERO
	var sel := get_editor_interface().get_selection().get_selected_nodes()
	if sel.size() == 1 and sel[0] is Node3D:
		_selected = sel[0] as Node3D
		_refresh_label()
	else:
		_set_label_visible(false)


func _process(_delta: float) -> void:
	if not _selected or not is_instance_valid(_selected):
		_selected = null
		_set_label_visible(false)
		return
	var size := _get_world_size(_selected)
	if size.is_equal_approx(_last_size):
		return
	_last_size = size
	_refresh_label()


# ── Measurement ───────────────────────────────────────────────────────────────
#
# Priority:
#   1. VisualInstance3D  -> get_aabb() * global_transform
#   2. CollisionShape3D  -> derive from shape extents
#   3. CollisionPolygon3D -> derive from polygon + depth
#   4. Anything else     -> recurse into Node3D children and union

static func _get_world_aabb(node: Node3D) -> AABB:
	if node is VisualInstance3D:
		var local_aabb: AABB = (node as VisualInstance3D).get_aabb()
		if local_aabb.size != Vector3.ZERO:
			return node.global_transform * local_aabb

	if node is CollisionShape3D:
		var cs := node as CollisionShape3D
		if cs.shape != null:
			var local_aabb := _aabb_from_shape(cs.shape)
			if local_aabb.size != Vector3.ZERO:
				return node.global_transform * local_aabb

	if node is CollisionPolygon3D:
		var local_aabb := _aabb_from_polygon3d(node as CollisionPolygon3D)
		if local_aabb.size != Vector3.ZERO:
			return node.global_transform * local_aabb

	# Recurse into children and union their world AABBs
	var result := AABB()
	var found := false
	for child in node.get_children():
		if not (child is Node3D):
			continue
		var child_aabb := _get_world_aabb(child as Node3D)
		if child_aabb.size == Vector3.ZERO:
			continue
		if found:
			result = result.merge(child_aabb)
		else:
			result = child_aabb
			found = true
	return result


static func _get_world_size(node: Node3D) -> Vector3:
	return _get_world_aabb(node).size


# ── Shape helpers ─────────────────────────────────────────────────────────────

static func _aabb_from_shape(shape: Shape3D) -> AABB:
	if shape is BoxShape3D:
		var s: Vector3 = (shape as BoxShape3D).size
		return AABB(-s * 0.5, s)

	if shape is SphereShape3D:
		var r: float = (shape as SphereShape3D).radius
		var d := Vector3(r * 2.0, r * 2.0, r * 2.0)
		return AABB(Vector3(-r, -r, -r), d)

	if shape is CapsuleShape3D:
		var cap := shape as CapsuleShape3D
		var r: float = cap.radius
		var h: float = cap.height
		return AABB(Vector3(-r, -h * 0.5, -r), Vector3(r * 2.0, h, r * 2.0))

	if shape is CylinderShape3D:
		var cyl := shape as CylinderShape3D
		var r: float = cyl.radius
		var h: float = cyl.height
		return AABB(Vector3(-r, -h * 0.5, -r), Vector3(r * 2.0, h, r * 2.0))

	if shape is ConvexPolygonShape3D:
		return _aabb_from_points((shape as ConvexPolygonShape3D).points)

	if shape is ConcavePolygonShape3D:
		return _aabb_from_points((shape as ConcavePolygonShape3D).get_faces())

	if shape is HeightMapShape3D:
		var hm := shape as HeightMapShape3D
		var half_x: float = hm.map_width * 0.5
		var half_z: float = hm.map_depth * 0.5
		return AABB(
			Vector3(-half_x, 0.0, -half_z),
			Vector3(hm.map_width, 1.0, hm.map_depth)
		)

	return AABB()


static func _aabb_from_points(pts: PackedVector3Array) -> AABB:
	if pts.is_empty():
		return AABB()
	var mn: Vector3 = pts[0]
	var mx: Vector3 = pts[0]
	for p in pts:
		mn = mn.min(p)
		mx = mx.max(p)
	return AABB(mn, mx - mn)


static func _aabb_from_polygon3d(cp: CollisionPolygon3D) -> AABB:
	var polygon := cp.polygon
	if polygon.is_empty():
		return AABB()
	var depth: float = cp.depth if cp.depth > 0.0 else 0.001
	var pts := PackedVector3Array()
	for p in polygon:
		pts.append(Vector3(p.x, 0.0, p.y))
		pts.append(Vector3(p.x, depth, p.y))
	return _aabb_from_points(pts)


# ── Label ─────────────────────────────────────────────────────────────────────

func _refresh_label() -> void:
	if not _label or not is_instance_valid(_label):
		return
	if not _selected or not is_instance_valid(_selected):
		return
	var size := _get_world_size(_selected)
	if size == Vector3.ZERO:
		_set_label_visible(false)
		return
	var hint := _node_type_hint(_selected)
	_label.text = (
		"📐  %s  [%s]\n" % [_selected.name, hint]
		+ "  W  %.4f m\n" % size.x
		+ "  H  %.4f m\n" % size.y
		+ "  D  %.4f m"   % size.z
	)
	_set_label_visible(true)


static func _node_type_hint(node: Node3D) -> String:
	if node is MeshInstance3D:      return "Mesh"
	if node is CSGShape3D:          return "CSG"
	if node is CollisionShape3D:    return "CollisionShape"
	if node is CollisionPolygon3D:  return "CollisionPolygon"
	if node is MultiMeshInstance3D: return "MultiMesh"
	if node is GPUParticles3D:      return "Particles"
	if node is Sprite3D:            return "Sprite3D"
	if node is Decal:               return "Decal"
	if node is Area3D:              return "Area3D"
	if node is StaticBody3D:        return "StaticBody"
	if node is RigidBody3D:         return "RigidBody"
	if node is CharacterBody3D:     return "CharacterBody"
	if node is AnimatableBody3D:    return "AnimatableBody"
	if node is VehicleBody3D:       return "VehicleBody"
	if node is VisualInstance3D:    return "Visual"
	return node.get_class()


func _set_label_visible(v: bool) -> void:
	if _overlay and is_instance_valid(_overlay):
		_overlay.visible = v


# ── Viewport helper ───────────────────────────────────────────────────────────

func _get_3d_viewport_container() -> Control:
	return _find_by_class(
		get_editor_interface().get_base_control(),
		"Node3DEditorViewportContainer"
	)


func _find_by_class(node: Node, target: String) -> Control:
	if node.get_class() == target:
		return node as Control
	for child in node.get_children():
		var result := _find_by_class(child, target)
		if result:
			return result
	return null
