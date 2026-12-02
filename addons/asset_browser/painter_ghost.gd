@tool
extends RefCounted

# Renders a translucent, editor-only copy of an asset through RenderingServer.
# Nothing is added to the scene tree, so the ghost is never saved, selected or hit by raycasts.

const GHOST_TRANSPARENCY := 0.45

var _path := ""
var _scenario := RID()
var _parts: Array[Dictionary] = []
var _visible := false

func show_asset(path: String, scene_cache: Dictionary, scenario: RID, root_transform: Transform3D) -> void:
	if path != _path or scenario != _scenario:
		_rebuild(path, scene_cache, scenario)
	for part in _parts:
		RenderingServer.instance_set_transform(part["rid"] as RID, root_transform * (part["relative"] as Transform3D))
	_set_visible(not _parts.is_empty())

func hide() -> void:
	_set_visible(false)

func clear() -> void:
	for part in _parts:
		RenderingServer.free_rid(part["rid"] as RID)
	_parts.clear()
	_path = ""
	_scenario = RID()
	_visible = false

func _set_visible(value: bool) -> void:
	if _visible == value:
		return
	_visible = value
	for part in _parts:
		RenderingServer.instance_set_visible(part["rid"] as RID, value)

func _rebuild(path: String, scene_cache: Dictionary, scenario: RID) -> void:
	clear()
	_path = path
	_scenario = scenario
	if path.is_empty() or not scenario.is_valid():
		return
	var packed: PackedScene = scene_cache.get(path) as PackedScene
	if packed == null:
		packed = load(path) as PackedScene
		if packed != null:
			scene_cache[path] = packed
	if packed == null:
		return
	var root: Node = packed.instantiate()
	if not root is Node3D:
		root.free()
		return
	var mesh_nodes: Array[Node] = []
	if root is MeshInstance3D:
		mesh_nodes.append(root)
	mesh_nodes.append_array(root.find_children("*", "MeshInstance3D", true, false))
	for node in mesh_nodes:
		var mesh_node := node as MeshInstance3D
		if mesh_node == null or mesh_node.mesh == null or not mesh_node.visible:
			continue
		var rid: RID = RenderingServer.instance_create2(mesh_node.mesh.get_rid(), scenario)
		var materials: Array[Material] = []
		if mesh_node.material_override != null:
			materials.append(mesh_node.material_override)
			RenderingServer.instance_geometry_set_material_override(rid, mesh_node.material_override.get_rid())
		for surface in mesh_node.mesh.get_surface_count():
			var surface_material: Material = mesh_node.get_surface_override_material(surface)
			if surface_material != null:
				materials.append(surface_material)
				RenderingServer.instance_set_surface_override_material(rid, surface, surface_material.get_rid())
		RenderingServer.instance_geometry_set_cast_shadows_setting(rid, RenderingServer.SHADOW_CASTING_SETTING_OFF)
		RenderingServer.instance_geometry_set_transparency(rid, GHOST_TRANSPARENCY)
		RenderingServer.instance_set_visible(rid, false)
		_parts.append({
			"rid": rid,
			"relative": _transform_relative_to_root(mesh_node, root as Node3D),
			# Hold references so the resources outlive the freed template instance.
			"mesh": mesh_node.mesh,
			"materials": materials
		})
	root.free()

func _transform_relative_to_root(node: Node3D, root: Node3D) -> Transform3D:
	if node == root:
		return Transform3D.IDENTITY
	var result := node.transform
	var current := node.get_parent()
	while current != null and current != root:
		if current is Node3D:
			result = (current as Node3D).transform * result
		current = current.get_parent()
	return result
