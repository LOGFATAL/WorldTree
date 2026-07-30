extends Resource
class_name NpcSceneCatalog

# 动态 NPC 专用场景目录：显式维护 npc_id 到 PackedScene 的映射并验证装配合同。

@export var entries: Array[Resource] = []


func get_scene(npc_id: int) -> PackedScene:
	for entry: Resource in entries:
		if entry != null and int(entry.get("npc_id")) == npc_id:
			return entry.get("scene") as PackedScene
	return null


func get_npc_ids() -> Array[int]:
	var result: Array[int] = []
	for entry: Resource in entries:
		if entry != null:
			result.append(int(entry.get("npc_id")))
	result.sort()
	return result


func validate_catalog(npc_repo: NpcConfigRepo) -> SystemResult:
	if npc_repo == null:
		return SystemResult.failure("NPC 场景目录缺少配置仓库。")
	var seen: Dictionary[int, bool] = {}
	for entry: Resource in entries:
		var npc_id := int(entry.get("npc_id")) if entry != null else 0
		var scene := entry.get("scene") as PackedScene if entry != null else null
		if entry == null or npc_id <= 0 or scene == null:
			return SystemResult.failure("NPC 场景目录包含无效条目。")
		if seen.has(npc_id):
			return SystemResult.failure("NPC 场景目录包含重复 ID：%d。" % npc_id)
		if npc_repo.get_unlock(npc_id) == null:
			return SystemResult.failure("NPC 场景目录包含没有 unlock 的孤儿 ID：%d。" % npc_id)
		var scene_validation := _validate_scene_contract(npc_id, scene)
		if not scene_validation.succeeded:
			return scene_validation
		seen[npc_id] = true

	for npc_id: int in npc_repo.get_unlock_ids():
		if not seen.has(npc_id):
			return SystemResult.failure("动态 NPC %d 缺少 PackedScene 映射。" % npc_id)
	return SystemResult.success("NPC 场景目录有效。")


func _validate_scene_contract(npc_id: int, scene: PackedScene) -> SystemResult:
	var instance := scene.instantiate()
	var actor := instance as RegionActorCtrl
	var error := ""
	if actor == null:
		error = "动态 NPC %d 的场景根节点没有继承 RegionActorCtrl。" % npc_id
	else:
		var expected_instance_id := StringName("npc_%d_0001" % npc_id)
		var sources := actor.find_children("*", "NpcInteractionSourceComp", true, false)
		var talks := actor.find_children("*", "TalkComp", true, false)
		var interactables := actor.find_children("*", "InteractableComp", true, false)
		if actor.actor_instance_id != expected_instance_id:
			error = "动态 NPC %d 的稳定实例 ID 无效。" % npc_id
		elif not is_instance_valid(actor.body_collision):
			error = "动态 NPC %d 缺少身体碰撞。" % npc_id
		elif sources.size() != 1:
			error = "动态 NPC %d 必须恰有一个交互身份组件。" % npc_id
		elif talks.size() != 1:
			error = "动态 NPC %d 必须恰有一个 TALK 组件。" % npc_id
		else:
			var source := sources[0] as NpcInteractionSourceComp
			var talk := talks[0] as TalkComp
			if source.npc_id != npc_id or source.actor_ctrl != actor:
				error = "动态 NPC %d 的交互身份与场景目录不一致。" % npc_id
			elif talk.npc_source != source or talk.talk_target != actor or talk.talk_view_scene == null:
				error = "动态 NPC %d 的 TALK 装配无效。" % npc_id
			elif not _has_matching_interactable(interactables, source, talk):
				error = "动态 NPC %d 缺少可用 TALK 交互区域。" % npc_id
			else:
				var view_instance := talk.talk_view_scene.instantiate()
				if not view_instance is TalkView:
					error = "动态 NPC %d 的普通 TALK View 合同无效。" % npc_id
				view_instance.free()
	instance.free()
	return SystemResult.success() if error.is_empty() else SystemResult.failure(error)


func _has_matching_interactable(
	interactables: Array[Node],
	source: NpcInteractionSourceComp,
	talk: TalkComp
) -> bool:
	for node: Node in interactables:
		var interactable := node as InteractableComp
		if interactable != null and interactable.source_comp == source and interactable.action_target == talk:
			return true
	return false
