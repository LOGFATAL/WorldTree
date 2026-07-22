[CmdletBinding()]
param(
    [ValidateSet("quick", "full")]
    [string]$Mode = "quick",
    [string]$ProjectRoot = "",
    [string]$ConfigPath = "",
    [string]$TestPattern = "*",
    [string]$GodotPath = "",
    [switch]$SelfTest
)

# WorldTree 确定性质量门。
# 默认只输出摘要，完整命令输出写入 tmp/quality-gate。

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$script:StepResults = [System.Collections.Generic.List[object]]::new()


# 使用允许共享读写的文件流计算 SHA-256，避免 Excel/WPS 打开文件时误判不可读。
function Get-SharedFileHash {
    param([Parameter(Mandatory = $true)][string]$Path)

    $share = [System.IO.FileShare]::ReadWrite -bor [System.IO.FileShare]::Delete
    $stream = [System.IO.File]::Open(
        $Path,
        [System.IO.FileMode]::Open,
        [System.IO.FileAccess]::Read,
        $share
    )
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        return ([System.BitConverter]::ToString($sha.ComputeHash($stream))).Replace("-", "")
    }
    finally {
        $stream.Dispose()
        $sha.Dispose()
    }
}


# 在指定仓库执行 Git 命令并返回退出码和完整输出。
function Invoke-GitCapture {
    param(
        [Parameter(Mandatory = $true)][string]$Root,
        [Parameter(Mandatory = $true)][string[]]$Arguments
    )

    $previousErrorAction = $ErrorActionPreference
    $global:LASTEXITCODE = 0
    try {
        $ErrorActionPreference = "Continue"
        $output = @(& git -C $Root @Arguments 2>&1)
        $exitCode = $LASTEXITCODE
    }
    finally {
        $ErrorActionPreference = $previousErrorAction
    }
    return [pscustomobject]@{
        ExitCode = $exitCode
        Output = @($output | ForEach-Object { $_.ToString() })
    }
}


# 记录一个质量门步骤，并立即输出单行摘要。
function Add-StepResult {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][ValidateSet("PASS", "FAIL", "ERROR", "SKIP")][string]$Status,
        [string]$Detail = "",
        [string]$LogPath = ""
    )

    $result = [pscustomobject]@{
        Name = $Name
        Status = $Status
        Detail = $Detail
        LogPath = $LogPath
    }
    $script:StepResults.Add($result)

    $line = "[{0}] {1}" -f $Status, $Name
    if (-not [string]::IsNullOrWhiteSpace($Detail)) {
        $line += " - $Detail"
    }
    Write-Host $line
}


# 将单个参数转换为 Windows 进程命令行可安全解析的形式。
function ConvertTo-ProcessArgument {
    param([Parameter(Mandatory = $true)][AllowEmptyString()][string]$Argument)

    if ($Argument.Length -gt 0 -and $Argument -notmatch '[\s"]') {
        return $Argument
    }

    $builder = [System.Text.StringBuilder]::new()
    [void]$builder.Append('"')
    $backslashCount = 0
    foreach ($character in $Argument.ToCharArray()) {
        if ($character -eq '\') {
            $backslashCount += 1
            continue
        }
        if ($character -eq '"') {
            [void]$builder.Append('\', $backslashCount * 2 + 1)
            [void]$builder.Append('"')
        }
        else {
            [void]$builder.Append('\', $backslashCount)
            [void]$builder.Append($character)
        }
        $backslashCount = 0
    }
    [void]$builder.Append('\', $backslashCount * 2)
    [void]$builder.Append('"')
    return $builder.ToString()
}


# 执行有超时保护的本地进程，把完整输出写入日志。
function Invoke-LoggedProcess {
    param(
        [Parameter(Mandatory = $true)][string]$FilePath,
        [Parameter(Mandatory = $true)][string[]]$Arguments,
        [Parameter(Mandatory = $true)][string]$LogPath,
        [Parameter(Mandatory = $true)][ValidateRange(1, 86400)][int]$TimeoutSeconds
    )

    $startedAt = [System.Diagnostics.Stopwatch]::StartNew()
    $process = $null
    $timedOut = $false
    $stdoutText = ""
    $stderrText = ""
    try {
        $quotedArguments = @($Arguments | ForEach-Object { ConvertTo-ProcessArgument -Argument $_ })
        $startInfo = [System.Diagnostics.ProcessStartInfo]::new()
        $startInfo.FileName = $FilePath
        $startInfo.Arguments = $quotedArguments -join " "
        $startInfo.UseShellExecute = $false
        $startInfo.CreateNoWindow = $true
        $startInfo.RedirectStandardOutput = $true
        $startInfo.RedirectStandardError = $true

        $process = [System.Diagnostics.Process]::new()
        $process.StartInfo = $startInfo
        [void]$process.Start()
        $stdoutTask = $process.StandardOutput.ReadToEndAsync()
        $stderrTask = $process.StandardError.ReadToEndAsync()
        if (-not $process.WaitForExit($TimeoutSeconds * 1000)) {
            $timedOut = $true
            $previousErrorAction = $ErrorActionPreference
            try {
                $ErrorActionPreference = "Continue"
                & taskkill /PID $process.Id /T /F 2>&1 | Out-Null
            }
            finally {
                $ErrorActionPreference = $previousErrorAction
            }
            if (-not $process.WaitForExit(5000)) {
                throw "超时进程树终止失败：$FilePath"
            }
        }
        $process.WaitForExit()
        $exitCode = if ($timedOut) { 124 } else { $process.ExitCode }
        $stdoutText = $stdoutTask.Result
        $stderrText = $stderrTask.Result
    }
    finally {
        $startedAt.Stop()
        if ($null -ne $process) {
            $process.Dispose()
        }
    }

    $lines = [System.Collections.Generic.List[string]]::new()
    foreach ($text in @($stdoutText, $stderrText)) {
        if (-not [string]::IsNullOrEmpty($text)) {
            foreach ($line in @($text -split "\r?\n")) {
                if ($line.Length -gt 0) {
                    $lines.Add($line)
                }
            }
        }
    }
    if ($timedOut) {
        $lines.Add("QUALITY_GATE_TIMEOUT_SECONDS=$TimeoutSeconds")
    }
    [System.IO.File]::WriteAllLines($LogPath, $lines, [System.Text.UTF8Encoding]::new($false))
    return [pscustomobject]@{
        ExitCode = $exitCode
        Output = @($lines)
        DurationMs = $startedAt.ElapsedMilliseconds
        TimedOut = $timedOut
    }
}


# 判断 Godot 输出中是否包含即使退出码为零也不能忽略的错误标记。
function Test-GodotFatalOutput {
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [AllowEmptyString()]
        [string[]]$Lines
    )

    foreach ($line in $Lines) {
        if (
            $line -match "SCRIPT ERROR:" -or
            $line -match "(^|\s)ERROR:" -or
            $line -match "\[ERROR\]"
        ) {
            return $true
        }
    }
    return $false
}


# 集成测试允许主动记录业务错误，但不允许 GDScript 运行或解析错误。
function Test-GodotScriptErrorOutput {
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [AllowEmptyString()]
        [string[]]$Lines
    )

    return @($Lines | Where-Object { $_ -match "SCRIPT ERROR:" }).Count -gt 0
}


# 集成测试允许业务失败日志，但物理查询刷新期间修改状态属于确定的引擎错误。
function Test-GodotUnsafePhysicsOutput {
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [AllowEmptyString()]
        [string[]]$Lines
    )

    foreach ($line in $Lines) {
        if (
            $line -match "flushing queries" -or
            $line -match "Function blocked during in/out signal"
        ) {
            return $true
        }
    }
    return $false
}


# 只输出失败日志末尾，避免把完整 Godot 输出写入对话上下文。
function Write-LogTail {
    param(
        [Parameter(Mandatory = $true)][string]$LogPath,
        [int]$LineCount = 20
    )

    if (-not (Test-Path -LiteralPath $LogPath)) {
        return
    }
    Write-Host "--- failure log tail ---"
    Get-Content -LiteralPath $LogPath -Encoding UTF8 -Tail $LineCount | ForEach-Object { Write-Host $_ }
    Write-Host "--- end failure log tail ---"
}


# 获取受保护路径的 Git 状态、存在性和共享读取哈希快照。
function Get-ProtectedSnapshot {
    param(
        [Parameter(Mandatory = $true)][string]$Root,
        [Parameter(Mandatory = $true)][string[]]$ProtectedPaths
    )

    $statusArgs = @("status", "--porcelain=v1", "--") + $ProtectedPaths
    $statusResult = Invoke-GitCapture -Root $Root -Arguments $statusArgs
    if ($statusResult.ExitCode -ne 0) {
        throw "读取受保护路径 Git 状态失败。"
    }

    $files = [System.Collections.Generic.List[object]]::new()
    foreach ($relativePath in $ProtectedPaths) {
        $absolutePath = Join-Path $Root $relativePath
        $exists = Test-Path -LiteralPath $absolutePath -PathType Leaf
        $hash = "<missing>"
        if ($exists) {
            $hash = Get-SharedFileHash -Path $absolutePath
        }
        $files.Add([pscustomobject]@{
            Path = $relativePath.Replace("\", "/")
            Exists = $exists
            Hash = $hash
        })
    }

    return [pscustomobject]@{
        GitStatus = @($statusResult.Output | Sort-Object)
        Files = @($files)
    }
}


# 比较两次保护快照是否完全一致。
function Test-ProtectedSnapshotsEqual {
    param(
        [Parameter(Mandatory = $true)]$Before,
        [Parameter(Mandatory = $true)]$After
    )

    $beforeJson = ConvertTo-Json $Before -Depth 8 -Compress
    $afterJson = ConvertTo-Json $After -Depth 8 -Compress
    return $beforeJson -ceq $afterJson
}


# 返回已经进入 Git 暂存区的受保护路径。
function Get-StagedProtectedPaths {
    param(
        [Parameter(Mandatory = $true)][string]$Root,
        [Parameter(Mandatory = $true)][string[]]$ProtectedPaths
    )

    $args = @("diff", "--cached", "--name-only", "--") + $ProtectedPaths
    $result = Invoke-GitCapture -Root $Root -Arguments $args
    if ($result.ExitCode -ne 0) {
        throw "读取受保护路径暂存状态失败。"
    }
    return @($result.Output | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
}


# 创建不读取用户 .godot/editor 状态的 Godot 项目视图。
function New-IsolatedGodotProject {
    param(
        [Parameter(Mandatory = $true)][string]$Root,
        [Parameter(Mandatory = $true)][string]$ViewRoot
    )

    if (Test-Path -LiteralPath $ViewRoot) {
        throw "隔离 Godot 项目目录已存在：$ViewRoot"
    }

    [System.IO.Directory]::CreateDirectory($ViewRoot) | Out-Null
    $isolatedGodotRoot = Join-Path $ViewRoot ".godot"
    [System.IO.Directory]::CreateDirectory($isolatedGodotRoot) | Out-Null
    [System.IO.File]::WriteAllText(
        (Join-Path $isolatedGodotRoot ".gdignore"),
        "",
        [System.Text.UTF8Encoding]::new($false)
    )
    Copy-Item -LiteralPath (Join-Path $Root "project.godot") -Destination $ViewRoot

    $resourceDirectories = @("assets", "autoload", "config", "data", "scenes", "scripts", "tests", "tools")
    foreach ($relativePath in $resourceDirectories) {
        $sourcePath = Join-Path $Root $relativePath
        if (-not (Test-Path -LiteralPath $sourcePath -PathType Container)) {
            throw "隔离 Godot 项目缺少资源目录：$sourcePath"
        }
        New-Item -ItemType Junction -Path (Join-Path $ViewRoot $relativePath) -Target $sourcePath | Out-Null
    }

    $sourceImported = Join-Path $Root ".godot\imported"
    if (Test-Path -LiteralPath $sourceImported -PathType Container) {
        $isolatedImported = Join-Path $isolatedGodotRoot "imported"
        New-Item -ItemType Junction -Path $isolatedImported -Target $sourceImported | Out-Null
    }

    $sourceUidCache = Join-Path $Root ".godot\uid_cache.bin"
    if (Test-Path -LiteralPath $sourceUidCache -PathType Leaf) {
        Copy-Item -LiteralPath $sourceUidCache -Destination $isolatedGodotRoot
    }

    $sourceClassCache = Join-Path $Root ".godot\global_script_class_cache.cfg"
    if (Test-Path -LiteralPath $sourceClassCache -PathType Leaf) {
        Copy-Item -LiteralPath $sourceClassCache -Destination $isolatedGodotRoot
    }
}


# 仅拆除质量门日志目录中的隔离项目及其 Junction，不递归触碰正式项目目录。
function Remove-IsolatedGodotProject {
    param(
        [Parameter(Mandatory = $true)][string]$ViewRoot,
        [Parameter(Mandatory = $true)][string]$RequiredParent
    )

    if (-not (Test-Path -LiteralPath $ViewRoot)) {
        return
    }

    $fullViewRoot = [System.IO.Path]::GetFullPath($ViewRoot)
    $fullRequiredParent = [System.IO.Path]::GetFullPath($RequiredParent).TrimEnd("\") + "\"
    $isExpectedChild = $fullViewRoot.StartsWith(
        $fullRequiredParent,
        [System.StringComparison]::OrdinalIgnoreCase
    )
    if (-not $isExpectedChild -or [System.IO.Path]::GetFileName($fullViewRoot) -ne "godot-project") {
        throw "拒绝清理非质量门隔离目录：$fullViewRoot"
    }

    $junctions = @(
        (Join-Path $fullViewRoot ".godot\imported"),
        (Join-Path $fullViewRoot "assets"),
        (Join-Path $fullViewRoot "autoload"),
        (Join-Path $fullViewRoot "config"),
        (Join-Path $fullViewRoot "data"),
        (Join-Path $fullViewRoot "scenes"),
        (Join-Path $fullViewRoot "scripts"),
        (Join-Path $fullViewRoot "tests"),
        (Join-Path $fullViewRoot "tools")
    )
    foreach ($junction in $junctions) {
        if (-not (Test-Path -LiteralPath $junction)) {
            continue
        }
        $item = Get-Item -LiteralPath $junction -Force
        if (($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -eq 0) {
            throw "拒绝把普通目录当作 Junction 清理：$junction"
        }
        [System.IO.Directory]::Delete($junction)
    }

    Remove-Item -LiteralPath $fullViewRoot -Recurse -Force
}


# 执行工作区和暂存区的 Git 空白及冲突标记检查。
function Invoke-GitDiffCheck {
    param(
        [Parameter(Mandatory = $true)][string]$Root,
        [Parameter(Mandatory = $true)][string]$LogPath,
        [Parameter(Mandatory = $true)][string[]]$ExcludedPaths
    )

    $pathspec = @("--", ".")
    foreach ($excludedPath in $ExcludedPaths) {
        $pathspec += ":(exclude)$excludedPath"
    }

    $worktreeArgs = @("diff", "--check") + $pathspec
    $cachedArgs = @("diff", "--cached", "--check") + $pathspec
    $worktree = Invoke-GitCapture -Root $Root -Arguments $worktreeArgs
    $cached = Invoke-GitCapture -Root $Root -Arguments $cachedArgs
    $lines = @("[worktree exit=$($worktree.ExitCode)]") + $worktree.Output
    $lines += @("[cached exit=$($cached.ExitCode)]") + $cached.Output
    [System.IO.File]::WriteAllLines($LogPath, $lines, [System.Text.UTF8Encoding]::new($false))

    return [pscustomobject]@{
        Passed = $worktree.ExitCode -eq 0 -and $cached.ExitCode -eq 0
        Detail = if ($worktree.ExitCode -eq 0 -and $cached.ExitCode -eq 0) { "worktree + cached" } else { "发现空白或冲突标记问题" }
    }
}


# 自动发现并串行执行 integration 测试，首个失败后立即停止。
function Invoke-IntegrationTests {
    param(
        [Parameter(Mandatory = $true)][string]$Root,
        [Parameter(Mandatory = $true)][string]$GodotExecutable,
        [Parameter(Mandatory = $true)][string]$Glob,
        [Parameter(Mandatory = $true)][string]$Pattern,
        [Parameter(Mandatory = $true)][string]$LogDirectory,
        [Parameter(Mandatory = $true)][int]$TimeoutSeconds
    )

    $globPath = Join-Path $Root $Glob
    $tests = @(Get-ChildItem -Path $globPath -File | Sort-Object Name)
    if ($Pattern -ne "*") {
        $tests = @($tests | Where-Object { $_.Name -like $Pattern })
    }
    if ($tests.Count -eq 0) {
        throw "没有发现匹配的 integration 测试：$Pattern"
    }

    $passed = 0
    foreach ($test in $tests) {
        $relativePath = $test.FullName.Substring($Root.Length).TrimStart("\", "/").Replace("\", "/")
        $scenePath = "res://$relativePath"
        $logPath = Join-Path $LogDirectory ("test-{0}.log" -f $test.BaseName)
        $result = Invoke-LoggedProcess -FilePath $GodotExecutable -Arguments @(
            "--headless",
            "--path", $Root,
            "--scene", $scenePath
        ) -LogPath $logPath -TimeoutSeconds $TimeoutSeconds

        $scriptError = Test-GodotScriptErrorOutput -Lines $result.Output
        $unsafePhysicsError = Test-GodotUnsafePhysicsOutput -Lines $result.Output
        if ($result.ExitCode -ne 0 -or $scriptError -or $unsafePhysicsError) {
            $failureDetail = if ($result.TimedOut) {
                "timeout=${TimeoutSeconds}s"
            }
            elseif ($result.ExitCode -ne 0) {
                "exit=$($result.ExitCode)"
            }
            elseif ($unsafePhysicsError) {
                "unsafe Godot physics callback output"
            }
            else {
                "GDScript error output"
            }
            return [pscustomobject]@{
                Passed = $false
                PassedCount = $passed
                TotalCount = $tests.Count
                FailedTest = $test.Name
                FailedLog = $logPath
                FailureDetail = $failureDetail
            }
        }
        $passed += 1
    }

    return [pscustomobject]@{
        Passed = $true
        PassedCount = $passed
        TotalCount = $tests.Count
        FailedTest = ""
        FailedLog = ""
        FailureDetail = ""
    }
}


# 将质量门结果写入稳定的文本摘要。
function Write-TextSummary {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$ModeName,
        [Parameter(Mandatory = $true)][string]$Result,
        [Parameter(Mandatory = $true)][int]$ExitCode,
        [Parameter(Mandatory = $true)][long]$DurationMs,
        [Parameter(Mandatory = $true)][string]$LogDirectory
    )

    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add("MODE=$ModeName")
    foreach ($step in $script:StepResults) {
        $lines.Add("STEP=$($step.Status)|$($step.Name)|$($step.Detail)|$($step.LogPath)")
    }
    $lines.Add("RESULT=$Result")
    $lines.Add("EXIT_CODE=$ExitCode")
    $lines.Add("DURATION_MS=$DurationMs")
    $lines.Add("LOG_DIR=$LogDirectory")
    [System.IO.File]::WriteAllLines($Path, $lines, [System.Text.UTF8Encoding]::new($false))
}


# 将质量门结果写入稳定的机器可读 JSON 摘要。
function Write-JsonSummary {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$ModeName,
        [Parameter(Mandatory = $true)][string]$Pattern,
        [Parameter(Mandatory = $true)][string]$Result,
        [Parameter(Mandatory = $true)][int]$ExitCode,
        [Parameter(Mandatory = $true)][long]$DurationMs,
        [Parameter(Mandatory = $true)][string]$LogDirectory
    )

    $steps = @($script:StepResults | ForEach-Object {
        [ordered]@{
            name = $_.Name
            status = $_.Status
            detail = $_.Detail
            logPath = $_.LogPath
        }
    })
    $payload = [ordered]@{
        schemaVersion = 1
        mode = $ModeName
        partial = $ModeName -eq "quick" -and $Pattern -ne "*"
        testPattern = $Pattern
        result = $Result
        exitCode = $ExitCode
        durationMs = $DurationMs
        logDir = $LogDirectory
        steps = $steps
    }
    $json = ConvertTo-Json $payload -Depth 8
    [System.IO.File]::WriteAllText($Path, $json + [Environment]::NewLine, [System.Text.UTF8Encoding]::new($false))
}


# 查找项目现有 Python 3 入口，不安装任何依赖。
function Get-PythonCommand {
    $python = Get-Command python -ErrorAction SilentlyContinue
    if ($null -ne $python) {
        return [pscustomobject]@{
            FilePath = $python.Source
            PrefixArguments = @()
        }
    }

    $py = Get-Command py -ErrorAction SilentlyContinue
    if ($null -ne $py) {
        return [pscustomobject]@{
            FilePath = $py.Source
            PrefixArguments = @("-3")
        }
    }
    throw "Python 3 was not found."
}


# 让 Luban 只向本次日志目录生成，并比较临时生成物与正式运行时文件。
function Invoke-LubanValidation {
    param(
        [Parameter(Mandatory = $true)][string]$Root,
        [Parameter(Mandatory = $true)]$Config,
        [Parameter(Mandatory = $true)][string]$LogDirectory
    )

    $luban = $Config.luban
    $lubanExecutable = Join-Path $Root ([string]$luban.executable)
    $lubanConf = Join-Path $Root ([string]$luban.conf)
    $expectedCode = Join-Path $Root ([string]$luban.expectedCode)
    $expectedJsonDir = Join-Path $Root ([string]$luban.expectedJsonDir)
    $comparisonScript = Join-Path $Root "tools\quality\compare_generated_config.py"

    foreach ($requiredPath in @($lubanExecutable, $lubanConf, $expectedCode, $expectedJsonDir, $comparisonScript)) {
        if (-not (Test-Path -LiteralPath $requiredPath)) {
            throw "Missing Luban quality-gate input: $requiredPath"
        }
    }

    $generatedRoot = Join-Path $LogDirectory "luban-generated"
    $generatedCodeDir = Join-Path $generatedRoot "code"
    $generatedJsonDir = Join-Path $generatedRoot "json"
    [System.IO.Directory]::CreateDirectory($generatedCodeDir) | Out-Null
    [System.IO.Directory]::CreateDirectory($generatedJsonDir) | Out-Null

    $generationLog = Join-Path $LogDirectory "luban-generate.log"
    $processTimeoutSeconds = [int]$Config.processTimeoutSeconds
    $generationResult = Invoke-LoggedProcess -FilePath $lubanExecutable -Arguments @(
        "-t", "all",
        "-c", "gdscript-json",
        "-d", "json",
        "--conf", $lubanConf,
        "-x", "outputCodeDir=$generatedCodeDir",
        "-x", "outputDataDir=$generatedJsonDir"
    ) -LogPath $generationLog -TimeoutSeconds $processTimeoutSeconds

    if ($generationResult.ExitCode -ne 0) {
        return [pscustomobject]@{
            Passed = $false
            Detail = "generation exit=$($generationResult.ExitCode)"
            LogPath = $generationLog
        }
    }

    $generatedCode = Join-Path $generatedCodeDir "schema.gd"
    $comparisonReport = Join-Path $LogDirectory "luban-comparison.json"
    $comparisonLog = Join-Path $LogDirectory "luban-compare.log"
    $python = Get-PythonCommand
    $comparisonArguments = @($python.PrefixArguments) + @(
        $comparisonScript,
        "--generated-code", $generatedCode,
        "--expected-code", $expectedCode,
        "--generated-json-dir", $generatedJsonDir,
        "--expected-json-dir", $expectedJsonDir,
        "--report", $comparisonReport
    )
    $comparisonResult = Invoke-LoggedProcess -FilePath $python.FilePath -Arguments $comparisonArguments -LogPath $comparisonLog -TimeoutSeconds $processTimeoutSeconds

    if ($comparisonResult.ExitCode -eq 0) {
        return [pscustomobject]@{
            Passed = $true
            Detail = "generated output matches"
            LogPath = $comparisonReport
        }
    }
    if ($comparisonResult.ExitCode -eq 1) {
        return [pscustomobject]@{
            Passed = $false
            Detail = "generated output differs"
            LogPath = $comparisonReport
        }
    }
    throw "Luban comparison infrastructure failed. See: $comparisonLog"
}


# 执行不依赖项目文件的最小自测和故障注入。
function Invoke-QualityGateSelfTest {
    $tempBase = [System.IO.Path]::GetTempPath()
    $tempRoot = Join-Path $tempBase ("WorldTreeQualityGateSelfTest_{0}" -f [System.Guid]::NewGuid().ToString("N"))
    $passed = 0
    try {
        [System.IO.Directory]::CreateDirectory($tempRoot) | Out-Null
        $samplePath = Join-Path $tempRoot "protected.xlsx"
        [System.IO.File]::WriteAllText($samplePath, "baseline", [System.Text.UTF8Encoding]::new($false))

        $holder = [System.IO.File]::Open(
            $samplePath,
            [System.IO.FileMode]::Open,
            [System.IO.FileAccess]::ReadWrite,
            [System.IO.FileShare]::ReadWrite
        )
        try {
            $hash = Get-SharedFileHash -Path $samplePath
            if ([string]::IsNullOrWhiteSpace($hash)) {
                throw "共享读取哈希自测失败。"
            }
            $passed += 1
            Write-Host "[PASS] SelfTest shared-read hash"
        }
        finally {
            $holder.Dispose()
        }

        $before = [pscustomobject]@{ GitStatus = @(" M protected.xlsx"); Files = @([pscustomobject]@{ Path = "protected.xlsx"; Exists = $true; Hash = $hash }) }
        [System.IO.File]::AppendAllText($samplePath, "changed")
        $changedHash = Get-SharedFileHash -Path $samplePath
        $after = [pscustomobject]@{ GitStatus = @(" M protected.xlsx"); Files = @([pscustomobject]@{ Path = "protected.xlsx"; Exists = $true; Hash = $changedHash }) }
        if (Test-ProtectedSnapshotsEqual -Before $before -After $after) {
            throw "保护路径变化注入未被识别。"
        }
        $passed += 1
        Write-Host "[PASS] SelfTest protected mutation detection"

        $gitInit = Invoke-GitCapture -Root $tempRoot -Arguments @("init", "--quiet")
        if ($gitInit.ExitCode -ne 0) {
            throw "临时 Git 仓库初始化失败。"
        }
        $gitAdd = Invoke-GitCapture -Root $tempRoot -Arguments @("add", "--", "protected.xlsx")
        if ($gitAdd.ExitCode -ne 0) {
            throw "临时受保护文件暂存失败。"
        }
        $stagedProtected = @(Get-StagedProtectedPaths -Root $tempRoot -ProtectedPaths @("protected.xlsx"))
        if ($stagedProtected.Count -ne 1 -or $stagedProtected[0] -ne "protected.xlsx") {
            throw "受保护路径暂存检测自测失败。"
        }
        $passed += 1
        Write-Host "[PASS] SelfTest staged protected path"

        if (-not (Test-GodotFatalOutput -Lines @("SCRIPT ERROR: injected failure"))) {
            throw "Godot 错误标记自测失败。"
        }
        $passed += 1
        Write-Host "[PASS] SelfTest Godot fatal marker"

        $unsafePhysicsLine = "ERROR: Can't change this state while flushing queries."
        if (-not (Test-GodotUnsafePhysicsOutput -Lines @($unsafePhysicsLine))) {
            throw "Godot 不安全物理回调检测自测失败。"
        }
        if (Test-GodotUnsafePhysicsOutput -Lines @("[ERROR] expected business failure")) {
            throw "Godot 不安全物理回调检测误报业务错误。"
        }
        $passed += 1
        Write-Host "[PASS] SelfTest Godot unsafe physics marker"

        $timeoutLog = Join-Path $tempRoot "timeout.log"
        $timeoutResult = Invoke-LoggedProcess -FilePath (Join-Path $PSHOME "powershell.exe") -Arguments @(
            "-NoProfile",
            "-Command",
            "Start-Sleep -Seconds 5"
        ) -LogPath $timeoutLog -TimeoutSeconds 1
        if (-not $timeoutResult.TimedOut -or $timeoutResult.ExitCode -ne 124) {
            throw "进程超时自测失败。"
        }
        $passed += 1
        Write-Host "[PASS] SelfTest process timeout"

        Write-Host "RESULT=PASS SELF_TESTS=$passed/6"
        return 0
    }
    catch {
        Write-Host "[FAIL] SelfTest - $($_.Exception.Message)"
        Write-Host "RESULT=FAIL SELF_TESTS=$passed/5"
        return 1
    }
    finally {
        $fullTempRoot = [System.IO.Path]::GetFullPath($tempRoot)
        $fullTempBase = [System.IO.Path]::GetFullPath($tempBase)
        if ($fullTempRoot.StartsWith($fullTempBase, [System.StringComparison]::OrdinalIgnoreCase) -and $fullTempRoot -like "*WorldTreeQualityGateSelfTest_*") {
            Remove-Item -LiteralPath $fullTempRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}


if ($SelfTest) {
    exit (Invoke-QualityGateSelfTest)
}

$runWatch = [System.Diagnostics.Stopwatch]::StartNew()
$exitCode = 0
$resultName = "PASS"
$baselineSnapshot = $null
$resolvedRoot = ""
$logDirectory = ""
$isolatedGodotProjectRoot = ""
$godotExecutionRoot = ""

try {
    if ([string]::IsNullOrWhiteSpace($ProjectRoot)) {
        $ProjectRoot = Join-Path $PSScriptRoot "..\.."
    }
    $resolvedRoot = (Resolve-Path -LiteralPath $ProjectRoot).Path

    if ([string]::IsNullOrWhiteSpace($ConfigPath)) {
        $ConfigPath = Join-Path $PSScriptRoot "quality-gate.config.json"
    }
    $resolvedConfigPath = (Resolve-Path -LiteralPath $ConfigPath).Path
    $config = Get-Content -LiteralPath $resolvedConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json

    if ([string]::IsNullOrWhiteSpace($GodotPath)) {
        $GodotPath = [string]$config.godotPath
    }
    if (-not (Test-Path -LiteralPath $GodotPath -PathType Leaf)) {
        throw "Godot executable not found: $GodotPath"
    }
    if (-not (Test-Path -LiteralPath (Join-Path $resolvedRoot ".git"))) {
        throw "ProjectRoot 不是 Git 工作区：$resolvedRoot"
    }
    if ($Mode -eq "full" -and $TestPattern -ne "*") {
        throw "full 模式禁止 TestPattern，必须运行全部 integration 测试。"
    }

    $protectedPaths = @($config.protectedPaths | ForEach-Object { [string]$_ })
    if ($protectedPaths.Count -eq 0) {
        throw "protectedPaths 不能为空。"
    }
    $processTimeoutSeconds = [int]$config.processTimeoutSeconds
    $integrationTestTimeoutSeconds = [int]$config.integrationTestTimeoutSeconds
    if ($processTimeoutSeconds -le 0 -or $integrationTestTimeoutSeconds -le 0) {
        throw "进程超时配置必须大于零。"
    }

    $runId = "{0}-{1}" -f [DateTime]::UtcNow.ToString("yyyyMMdd-HHmmss"), $PID
    $logRoot = Join-Path $resolvedRoot ([string]$config.logRoot)
    $logDirectory = Join-Path $logRoot $runId
    [System.IO.Directory]::CreateDirectory($logDirectory) | Out-Null
    $godotIgnorePath = Join-Path $logRoot ".gdignore"
    if (-not (Test-Path -LiteralPath $godotIgnorePath)) {
        [System.IO.File]::WriteAllText($godotIgnorePath, "", [System.Text.UTF8Encoding]::new($false))
    }

    $baselineSnapshot = Get-ProtectedSnapshot -Root $resolvedRoot -ProtectedPaths $protectedPaths
    $baselineSnapshot | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $logDirectory "protected-before.json") -Encoding UTF8

    $stagedProtected = @(Get-StagedProtectedPaths -Root $resolvedRoot -ProtectedPaths $protectedPaths)
    if ($stagedProtected.Count -gt 0) {
        Add-StepResult -Name "Protected paths" -Status "FAIL" -Detail ("staged: " + ($stagedProtected -join ", "))
        $exitCode = 1
        $resultName = "FAIL"
    }
    else {
        Add-StepResult -Name "Protected paths" -Status "PASS" -Detail ("baseline dirty entries: {0}" -f $baselineSnapshot.GitStatus.Count)
    }

    if ($exitCode -eq 0) {
        $diffLog = Join-Path $logDirectory "git-diff-check.log"
        $diffResult = Invoke-GitDiffCheck `
            -Root $resolvedRoot `
            -LogPath $diffLog `
            -ExcludedPaths @($config.diffCheckExcludedPaths)
        if ($diffResult.Passed) {
            Add-StepResult -Name "Git diff check" -Status "PASS" -Detail $diffResult.Detail -LogPath $diffLog
        }
        else {
            Add-StepResult -Name "Git diff check" -Status "FAIL" -Detail $diffResult.Detail -LogPath $diffLog
            Write-LogTail -LogPath $diffLog
            $exitCode = 1
            $resultName = "FAIL"
        }
    }

    if ($exitCode -eq 0) {
        $isolatedGodotProjectRoot = Join-Path $logDirectory "godot-project"
        New-IsolatedGodotProject -Root $resolvedRoot -ViewRoot $isolatedGodotProjectRoot
        $godotExecutionRoot = $isolatedGodotProjectRoot
        $testLogDirectory = Join-Path $logDirectory "tests"
        [System.IO.Directory]::CreateDirectory($testLogDirectory) | Out-Null
        $testResult = Invoke-IntegrationTests `
            -Root $godotExecutionRoot `
            -GodotExecutable $GodotPath `
            -Glob ([string]$config.testGlob) `
            -Pattern $TestPattern `
            -LogDirectory $testLogDirectory `
            -TimeoutSeconds $integrationTestTimeoutSeconds
        if ($testResult.Passed) {
            $detail = "{0}/{1}" -f $testResult.PassedCount, $testResult.TotalCount
            if ($TestPattern -ne "*") {
                $detail += " partial pattern=$TestPattern"
            }
            Add-StepResult -Name "Integration tests" -Status "PASS" -Detail $detail -LogPath $testLogDirectory
        }
        else {
            Add-StepResult -Name "Integration tests" -Status "FAIL" -Detail ("{0}/{1}, failed={2}, {3}" -f $testResult.PassedCount, $testResult.TotalCount, $testResult.FailedTest, $testResult.FailureDetail) -LogPath $testResult.FailedLog
            Write-LogTail -LogPath $testResult.FailedLog
            $exitCode = 1
            $resultName = "FAIL"
        }
    }

    if ($Mode -eq "full" -and $exitCode -eq 0) {
        $editorLog = Join-Path $logDirectory "godot-editor-parse.log"
        $editorResult = Invoke-LoggedProcess -FilePath $GodotPath -Arguments @(
            "--headless",
            "--editor",
            "--path", $godotExecutionRoot,
            "--quit"
        ) -LogPath $editorLog -TimeoutSeconds $processTimeoutSeconds
        $editorFailed = $editorResult.ExitCode -ne 0 -or (Test-GodotFatalOutput -Lines $editorResult.Output)
        if ($editorFailed) {
            $editorDetail = if ($editorResult.TimedOut) { "timeout=${processTimeoutSeconds}s" } else { "exit=$($editorResult.ExitCode)" }
            Add-StepResult -Name "Godot editor parse" -Status "FAIL" -Detail $editorDetail -LogPath $editorLog
            Write-LogTail -LogPath $editorLog
            $exitCode = 1
            $resultName = "FAIL"
        }
        else {
            Add-StepResult -Name "Godot editor parse" -Status "PASS" -Detail ("{0} ms" -f $editorResult.DurationMs) -LogPath $editorLog
        }
    }
    elseif ($Mode -eq "quick") {
        Add-StepResult -Name "Godot editor parse" -Status "SKIP" -Detail "quick mode"
    }

    if ($Mode -eq "full" -and $exitCode -eq 0) {
        $smokeLog = Join-Path $logDirectory "boot-smoke.log"
        $smokeResult = Invoke-LoggedProcess -FilePath $GodotPath -Arguments @(
            "--headless",
            "--path", $godotExecutionRoot,
            "--scene", ([string]$config.bootScene),
            "--quit-after", ([string]$config.bootQuitAfterSeconds)
        ) -LogPath $smokeLog -TimeoutSeconds $processTimeoutSeconds
        $smokeFailed = $smokeResult.ExitCode -ne 0 -or (Test-GodotFatalOutput -Lines $smokeResult.Output)
        if ($smokeFailed) {
            $smokeDetail = if ($smokeResult.TimedOut) { "timeout=${processTimeoutSeconds}s" } else { "exit=$($smokeResult.ExitCode)" }
            Add-StepResult -Name "Boot smoke" -Status "FAIL" -Detail $smokeDetail -LogPath $smokeLog
            Write-LogTail -LogPath $smokeLog
            $exitCode = 1
            $resultName = "FAIL"
        }
        else {
            Add-StepResult -Name "Boot smoke" -Status "PASS" -Detail ("{0} ms" -f $smokeResult.DurationMs) -LogPath $smokeLog
        }
    }
    elseif ($Mode -eq "quick") {
        Add-StepResult -Name "Boot smoke" -Status "SKIP" -Detail "quick mode"
    }

    if ($Mode -eq "full" -and $exitCode -eq 0) {
        $lubanResult = Invoke-LubanValidation -Root $resolvedRoot -Config $config -LogDirectory $logDirectory
        if ($lubanResult.Passed) {
            Add-StepResult -Name "Luban validation" -Status "PASS" -Detail $lubanResult.Detail -LogPath $lubanResult.LogPath
        }
        else {
            Add-StepResult -Name "Luban validation" -Status "FAIL" -Detail $lubanResult.Detail -LogPath $lubanResult.LogPath
            Write-LogTail -LogPath $lubanResult.LogPath
            $exitCode = 1
            $resultName = "FAIL"
        }
    }
    elseif ($Mode -eq "quick") {
        Add-StepResult -Name "Luban validation" -Status "SKIP" -Detail "quick mode"
    }
}
catch {
    Add-StepResult -Name "Infrastructure" -Status "ERROR" -Detail $_.Exception.Message
    $exitCode = 2
    $resultName = "ERROR"
}
finally {
    if (-not [string]::IsNullOrWhiteSpace($isolatedGodotProjectRoot)) {
        try {
            Remove-IsolatedGodotProject -ViewRoot $isolatedGodotProjectRoot -RequiredParent $logDirectory
        }
        catch {
            Add-StepResult -Name "Isolated Godot project cleanup" -Status "ERROR" -Detail $_.Exception.Message
            $exitCode = 2
            $resultName = "ERROR"
        }
    }

    if ($null -ne $baselineSnapshot -and -not [string]::IsNullOrWhiteSpace($resolvedRoot)) {
        try {
            $protectedPaths = @($config.protectedPaths | ForEach-Object { [string]$_ })
            $finalSnapshot = Get-ProtectedSnapshot -Root $resolvedRoot -ProtectedPaths $protectedPaths
            if (-not [string]::IsNullOrWhiteSpace($logDirectory)) {
                $finalSnapshot | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $logDirectory "protected-after.json") -Encoding UTF8
            }
            if (Test-ProtectedSnapshotsEqual -Before $baselineSnapshot -After $finalSnapshot) {
                Add-StepResult -Name "Protected paths unchanged" -Status "PASS"
            }
            else {
                Add-StepResult -Name "Protected paths unchanged" -Status "FAIL" -Detail "运行期间发生变化；未执行自动恢复"
                if ($exitCode -ne 2) {
                    $exitCode = 1
                    $resultName = "FAIL"
                }
            }
        }
        catch {
            Add-StepResult -Name "Protected paths unchanged" -Status "ERROR" -Detail $_.Exception.Message
            $exitCode = 2
            $resultName = "ERROR"
        }
    }

    $runWatch.Stop()
    if (-not [string]::IsNullOrWhiteSpace($logDirectory)) {
        $summaryPath = Join-Path $logDirectory "summary.txt"
        Write-TextSummary -Path $summaryPath -ModeName $Mode -Result $resultName -ExitCode $exitCode -DurationMs $runWatch.ElapsedMilliseconds -LogDirectory $logDirectory
        $jsonSummaryPath = Join-Path $logDirectory "summary.json"
        Write-JsonSummary -Path $jsonSummaryPath -ModeName $Mode -Pattern $TestPattern -Result $resultName -ExitCode $exitCode -DurationMs $runWatch.ElapsedMilliseconds -LogDirectory $logDirectory
    }
    Write-Host "RESULT=$resultName"
    Write-Host "DURATION_MS=$($runWatch.ElapsedMilliseconds)"
    if (-not [string]::IsNullOrWhiteSpace($logDirectory)) {
        Write-Host "LOG_DIR=$logDirectory"
    }
}

exit $exitCode
