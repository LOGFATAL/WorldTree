param(
    [string]$GodotPath = "D:\Godot\Godot_v4.7-stable_win64_console.exe",
    [int]$QuitAfterSeconds = 5
)

# WorldTree headless smoke check.
# It loads the boot scene with Godot 4.7 and exits after a short delay.
$ErrorActionPreference = "Stop"

$ProjectRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$BootScene = "res://scenes/app/boot.tscn"

if (-not (Test-Path -LiteralPath $GodotPath)) {
    Write-Error "Godot executable not found: $GodotPath"
    exit 1
}

Write-Host "[WorldTree] Godot headless smoke check"
Write-Host "[WorldTree] Project: $ProjectRoot"
Write-Host "[WorldTree] Scene:   $BootScene"

$global:LASTEXITCODE = $null
Push-Location $ProjectRoot
try {
    $GodotOutput = @(& $GodotPath --headless --path $ProjectRoot --scene $BootScene --quit-after $QuitAfterSeconds 2>&1)
    $ExitCode = $LASTEXITCODE
    $GodotOutput | ForEach-Object { Write-Host $_ }
}
finally {
    Pop-Location
}

if ($ExitCode -ne 0) {
    Write-Error "Godot smoke check failed. Exit code: $ExitCode"
    exit $ExitCode
}

$ReportedErrors = @($GodotOutput | Where-Object {
    $Line = $_.ToString()
    $Line -match "SCRIPT ERROR:" -or $Line -match "(^|\s)ERROR:" -or $Line -match "\[ERROR\]"
})
if ($ReportedErrors.Count -gt 0) {
    Write-Error "Godot smoke check found error output."
    exit 1
}

Write-Host "[WorldTree] Smoke check passed."
exit 0
