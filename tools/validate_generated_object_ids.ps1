# WorldTree 生成配置对象 ID 验证器。
# 只读取 staging JSON，验证对象 ID 段、ObjectKind 和跨表引用，不修改任何输入或正式生成物。

[CmdletBinding()]
param(
	# Luban 本次 staging JSON 输出目录。
	[Parameter(Mandatory = $true)]
	[string]$JsonDirectory
)

$ErrorActionPreference = "Stop"
$script:Errors = New-Object 'System.Collections.Generic.List[string]'
$script:SegmentKinds = @{}

# 记录一条结构化验证错误。
# message：需要返回给调用方的错误描述。
function Add-ValidationError {
	param(
		# 验证错误描述。
		[string]$Message
	)
	$null = $script:Errors.Add($Message)
}

# 读取一个 JSON 文件并返回结构化对象。
# fileName：staging 目录中的 JSON 文件名。
function Read-GeneratedJson {
	param(
		# JSON 文件名。
		[string]$FileName
	)

	$path = Join-Path $JsonDirectory $FileName
	if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
		Add-ValidationError "缺少 staging JSON：$FileName。"
		return $null
	}

	try {
		$parsed = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
		foreach ($entry in @($parsed)) {
			Write-Output $entry
		}
	}
	catch {
		Add-ValidationError "JSON 解析失败：$FileName；$($_.Exception.Message)"
		return $null
	}
}

# 计算一个对象 ID 所属的规范段首 ID。
# objectId：需要解析的正整数对象 ID。
function Get-CanonicalSegment {
	param(
		# 待解析的对象 ID。
		[long]$ObjectId
	)

	if ($ObjectId -le 0) {
		return 0
	}

	[long]$divisor = 1
	while ($ObjectId -ge ($divisor * 10)) {
		$divisor *= 10
	}
	return $ObjectId - ($ObjectId % $divisor)
}

# 从 ID 映射表查询对象领域枚举值。
# objectId：需要查询的对象 ID。
function Get-ObjectKind {
	param(
		# 待查询的对象 ID。
		[long]$ObjectId
	)

	$segment = [string](Get-CanonicalSegment $ObjectId)
	if (-not $script:SegmentKinds.ContainsKey($segment)) {
		return 0
	}
	return [int]$script:SegmentKinds[$segment]
}

# 验证一组业务表行的对象 ID 都属于指定领域。
# rows：待检查的结构化 JSON 行。
# tableName：错误信息中的表名。
# expectedKind：期望的 ObjectKind 数值。
# knownIds：可选的业务表 ID 索引，用于检查跨表存在性。
function Assert-ObjectRows {
	param(
		# 待检查的 JSON 行集合。
		[object[]]$Rows,
		# 当前业务表名称。
		[string]$TableName,
		# 期望的对象领域枚举值。
		[int]$ExpectedKind,
		# 可选的已知业务对象 ID 索引。
		[hashtable]$KnownIds = $null
	)

	foreach ($row in @($Rows)) {
		if ($null -eq $row -or $null -eq $row.id) {
			Add-ValidationError "$TableName 存在缺少 id 的行。"
			continue
		}

		try {
			$id = [long]$row.id
		}
		catch {
			Add-ValidationError "$TableName 的 id 不是整数：$($row.id)。"
			continue
		}

		$actualKind = Get-ObjectKind $id
		if ($actualKind -ne $ExpectedKind) {
			Add-ValidationError "$TableName/$id 的 ObjectKind=$actualKind，期望 $ExpectedKind。"
		}
		if ($null -ne $KnownIds -and -not $KnownIds.ContainsKey([string]$id)) {
			Add-ValidationError "$TableName/$id 未出现在对应业务目录中。"
		}
	}
}

# 从交互行中读取指定动作是否存在。
# row：一条 world_tbinteraction JSON 行。
# command：InteractCmd 数值。
# action：InteractAct 数值。
function Test-InteractionAction {
	param(
		# 待检查的交互配置行。
		[object]$Row,
		# 交互指令数值。
		[int]$Command,
		# 交互动作数值。
		[int]$Action
	)

	foreach ($binding in @($Row.bindings)) {
		$slotInfo = $binding[1]
		foreach ($slot in @($slotInfo.slots)) {
			if ([int]$slot[0] -eq $Command -and [int]$slot[1].action -eq $Action) {
				return $true
			}
		}
	}
	return $false
}

# 从完整配置表中验证世界解锁的建筑等级条件。
# rows：world_tbunlock JSON 行。
# facilityIds：已验证的设施目录 ID 索引。
function Assert-WorldUnlockRows {
	param(
		# 世界解锁配置行集合。
		[object[]]$Rows,
		# 有效设施 ID 索引。
		[hashtable]$FacilityIds
	)

	foreach ($row in @($Rows)) {
		foreach ($condition in @($row.conds)) {
			if ([int]$condition.type -ne 4) {
				continue
			}
			$id = [long]$condition.target_id
			if ((Get-ObjectKind $id) -ne 1 -or -not $FacilityIds.ContainsKey([string]$id)) {
				Add-ValidationError "世界解锁 $($row.id) 的 BUILDING_LEVEL target_id=$id 不是有效设施。"
			}
		}
	}
}

$resolvedJsonDirectory = Resolve-Path -LiteralPath $JsonDirectory -ErrorAction SilentlyContinue
if ($null -eq $resolvedJsonDirectory) {
	Add-ValidationError "staging JSON 目录不存在：$JsonDirectory。"
}

if ($script:Errors.Count -eq 0) {
	$idsRows = @(Read-GeneratedJson "common_tbids.json")
	foreach ($row in $idsRows) {
		try {
			$id = [long]$row.id
			$kind = [int]$row.object_kind
		}
		catch {
			Add-ValidationError "common_tbids.json 存在无效 ID 行。"
			continue
		}

		$key = [string]$id
		if ($script:SegmentKinds.ContainsKey($key)) {
			Add-ValidationError "规范 ID 段重复：$id。"
			continue
		}
		if ($id -le 0 -or (Get-CanonicalSegment $id) -ne $id) {
			Add-ValidationError "ID $id 不是规范段首 ID。"
		}
		if ($kind -lt 1 -or $kind -gt 5) {
			Add-ValidationError "ID $id 的 ObjectKind 无效：$kind。"
		}
		$script:SegmentKinds[$key] = $kind
	}

	$expectedSegments = @{
		"10000" = 1
		"20000" = 2
		"30000" = 3
		"40000" = 4
		"100000" = 5
	}
	foreach ($key in $expectedSegments.Keys) {
		if (-not $script:SegmentKinds.ContainsKey($key)) {
			Add-ValidationError "缺少正式 ID 段：$key。"
		}
		elseif ($script:SegmentKinds[$key] -ne $expectedSegments[$key]) {
			Add-ValidationError "ID 段 $key 的 ObjectKind 不符合正式映射。"
		}
	}
}

$facilityRows = @(Read-GeneratedJson "building_tbcatalog.json")
$facilityIds = @{}
foreach ($row in $facilityRows) {
	if ($null -ne $row -and $null -ne $row.id) {
		$facilityIds[[string][long]$row.id] = $true
	}
}
Assert-ObjectRows $facilityRows "building_tbcatalog" 1
Assert-ObjectRows @(Read-GeneratedJson "building_tbcomp.json") "building_tbcomp" 1 $facilityIds
Assert-ObjectRows @(Read-GeneratedJson "building_tbupgrade.json") "building_tbupgrade" 1 $facilityIds
Assert-ObjectRows @(Read-GeneratedJson "building_tbstorage.json") "building_tbstorage" 1 $facilityIds
Assert-ObjectRows @(Read-GeneratedJson "building_tbprocessing.json") "building_tbprocessing" 1 $facilityIds

$resourceRows = @(Read-GeneratedJson "resource_tbpoint.json")
$resourceIds = @{}
foreach ($row in $resourceRows) {
	if ($null -ne $row -and $null -ne $row.id) {
		$resourceIds[[string][long]$row.id] = $true
	}
}
Assert-ObjectRows $resourceRows "resource_tbpoint" 4

$placementRows = @(Read-GeneratedJson "resource_tbplacement.json")
foreach ($row in $placementRows) {
	$id = [long]$row.resource_point_id
	if ((Get-ObjectKind $id) -ne 4 -or -not $resourceIds.ContainsKey([string]$id)) {
		Add-ValidationError "resource_tbplacement/$($row.id) 引用了无效资源点：$id。"
	}
}

$twiglingRows = @(Read-GeneratedJson "twigling_tbtype.json")
$twiglingIds = @{}
foreach ($row in $twiglingRows) {
	if ($null -ne $row -and $null -ne $row.id) {
		$twiglingIds[[string][long]$row.id] = $true
	}
}
Assert-ObjectRows $twiglingRows "twigling_tbtype" 3

foreach ($row in @(Read-GeneratedJson "twigling_tbnest.json")) {
	foreach ($idValue in @($row.twigling_ids)) {
		$id = [long]$idValue
		if ((Get-ObjectKind $id) -ne 3 -or -not $twiglingIds.ContainsKey([string]$id)) {
			Add-ValidationError "twigling_tbnest/Lv$($row.level) 引用了无效小人类型：$id。"
		}
	}
}

foreach ($row in @(Read-GeneratedJson "twigling_tbbreeding.json")) {
	$id = [long]$row.id
	if ((Get-ObjectKind $id) -ne 3 -or -not $twiglingIds.ContainsKey([string]$id)) {
		Add-ValidationError "twigling_tbbreeding/$id 引用了无效小人类型。"
	}
}

$interactionRows = @(Read-GeneratedJson "world_tbinteraction.json")
foreach ($row in $interactionRows) {
	$id = [long]$row.id
	$kind = Get-ObjectKind $id
	if ($kind -eq 0) {
		Add-ValidationError "world_tbinteraction/$id 没有 ObjectKind 映射。"
		continue
	}
	if ($kind -eq 1 -and -not $facilityIds.ContainsKey([string]$id)) {
		Add-ValidationError "world_tbinteraction/$id 声明为 FACILITY 但不在设施目录中。"
	}
	if ($kind -eq 4 -and -not $resourceIds.ContainsKey([string]$id)) {
		Add-ValidationError "world_tbinteraction/$id 声明为 RESOURCE_POINT 但不在资源目录中。"
	}
	if ((Test-InteractionAction -Row $row -Command 1 -Action 6) -and $kind -ne 2) {
		Add-ValidationError "world_tbinteraction/$id 的 TALK 动作必须属于 NPC。"
	}
	if ((Test-InteractionAction -Row $row -Command 1 -Action 2) -and $kind -ne 4) {
		Add-ValidationError "world_tbinteraction/$id 的 COLLECT 动作必须属于 RESOURCE_POINT。"
	}
}

$travelRow = $interactionRows | Where-Object { [long]$_.id -eq 100000 }
if ($null -eq $travelRow) {
	Add-ValidationError "缺少 SPECIAL 旅行点交互 ID：100000。"
}
else {
	if ((Get-ObjectKind 100000) -ne 5) {
		Add-ValidationError "旅行点 100000 的 ObjectKind 不是 SPECIAL。"
	}
	if (-not (Test-InteractionAction $travelRow 1 5) -or -not (Test-InteractionAction $travelRow 3 5)) {
		Add-ValidationError "旅行点 100000 必须同时配置 PRIMARY/AUTO -> TRAVEL。"
	}
}

$npcRow = $interactionRows | Where-Object { [long]$_.id -eq 20000 }
if ($null -eq $npcRow -or (Get-ObjectKind 20000) -ne 2) {
	Add-ValidationError "NPC 交互 ID 20000 缺失或 ObjectKind 不正确。"
}

Assert-WorldUnlockRows @(Read-GeneratedJson "world_tbunlock.json") $facilityIds

if ($script:Errors.Count -gt 0) {
	Write-Error ("Object ID validation failed:`n - " + ($script:Errors -join "`n - "))
	exit 1
}

Write-Output "[PASS] Generated object IDs and cross-table references are valid."
exit 0
