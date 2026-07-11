@echo off
setlocal

set "SCRIPT_DIR=%~dp0"
set "ERROR_CODE=0"

where python >nul 2>nul
if not errorlevel 1 (
  python "%SCRIPT_DIR%sync.py"
  set "ERROR_CODE=%ERRORLEVEL%"
  goto :done
)

where py >nul 2>nul
if not errorlevel 1 (
  py -3 "%SCRIPT_DIR%sync.py"
  set "ERROR_CODE=%ERRORLEVEL%"
  goto :done
)

echo [Error] Python was not found. Please install Python 3 or add it to PATH.
set "ERROR_CODE=1"

:done
echo.
if "%ERROR_CODE%"=="0" (
  echo Sync dropdowns finished.
) else (
  echo Sync dropdowns failed. Error code: %ERROR_CODE%
)
pause
exit /b %ERROR_CODE%
