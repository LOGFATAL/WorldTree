@echo off
setlocal

set "PROJECT_ROOT=%~dp0.."
set "LUBAN_EXE=%PROJECT_ROOT%\tools\luban\Luban.exe"
set "CONF=%~dp0luban\luban.conf"
set "GEN_ROOT=%~dp0gen"
set "OUTPUT_CODE_DIR=%GEN_ROOT%\code"
set "OUTPUT_DATA_DIR=%GEN_ROOT%\json"
set "FINAL_CODE_DIR=%PROJECT_ROOT%\scripts\config"
set "FINAL_JSON_DIR=%PROJECT_ROOT%\data\json"
set "GENERATED_GDSCRIPT_FILE=config.gd"
set "ERROR_CODE=0"

if exist "%GEN_ROOT%" rmdir /s /q "%GEN_ROOT%"
mkdir "%OUTPUT_CODE_DIR%" >nul 2>nul
mkdir "%OUTPUT_DATA_DIR%" >nul 2>nul
mkdir "%FINAL_CODE_DIR%" >nul 2>nul
mkdir "%FINAL_JSON_DIR%" >nul 2>nul

"%LUBAN_EXE%" ^
  -t all ^
  -c gdscript-json ^
  -d json ^
  --conf "%CONF%" ^
  -x outputCodeDir="%OUTPUT_CODE_DIR%" ^
  -x outputDataDir="%OUTPUT_DATA_DIR%"

if errorlevel 1 (
  set "ERROR_CODE=%ERRORLEVEL%"
  goto :fail
)

echo.
echo Validate generated object IDs and cross-table references...
powershell -NoProfile -ExecutionPolicy Bypass ^
  -File "%PROJECT_ROOT%\tools\validate_generated_object_ids.ps1" ^
  -JsonDirectory "%OUTPUT_DATA_DIR%"
if errorlevel 1 (
  set "ERROR_CODE=%ERRORLEVEL%"
  goto :fail
)

if exist "%FINAL_CODE_DIR%\json" rmdir /s /q "%FINAL_CODE_DIR%\json"
if exist "%FINAL_CODE_DIR%\%GENERATED_GDSCRIPT_FILE%" del /q "%FINAL_CODE_DIR%\%GENERATED_GDSCRIPT_FILE%"
if exist "%FINAL_JSON_DIR%\*.json" del /q "%FINAL_JSON_DIR%\*.json"

if exist "%OUTPUT_CODE_DIR%\schema.gd" move /Y "%OUTPUT_CODE_DIR%\schema.gd" "%FINAL_CODE_DIR%\%GENERATED_GDSCRIPT_FILE%" >nul
for %%F in ("%OUTPUT_DATA_DIR%\*.json") do move /Y "%%~fF" "%FINAL_JSON_DIR%\" >nul

if not exist "%FINAL_CODE_DIR%\%GENERATED_GDSCRIPT_FILE%" (
  set "ERROR_CODE=1"
  echo.
  echo [Error] Missing generated GDScript file: "%FINAL_CODE_DIR%\%GENERATED_GDSCRIPT_FILE%"
  goto :fail
)

echo.
echo Generate config finished.
pause
exit /b 0

:fail
echo.
echo Generate config failed. Error code: %ERROR_CODE%
pause
exit /b %ERROR_CODE%
