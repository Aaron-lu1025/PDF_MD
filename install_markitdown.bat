@echo off
setlocal EnableExtensions DisableDelayedExpansion

rem Usage: install_markitdown.bat [3.10 ... 3.14 or path to python.exe]
for %%D in (".venv") do set "MD_VENV=%%~fD"
set "MD_VENV_PY=%MD_VENV%\Scripts\python.exe"
set "MD_VERSION="
set "MD_VERSIONS=3.14 3.13 3.12 3.11 3.10"
set "MD_EXPLICIT="
set "MD_PY_ARGS="
set "MD_STATUS=1"
set "PYTHON_MANAGER_AUTOMATIC_INSTALL=false"
set "PYLAUNCHER_ALLOW_INSTALL="
set "MD_CHECK=import os, sys; version = sys.version_info[:2]; requested = os.getenv('MD_VERSION'); assert (3, 10) <= version <= (3, 14); assert not requested or requested == '{}.{}'.format(*version)"

if not "%~2"=="" goto usage
if "%~1"=="" goto check_venv
for %%V in (%MD_VERSIONS%) do if "%~1"=="%%V" set "MD_VERSION=%%V"
if defined MD_VERSION (
    set "MD_VERSIONS=%MD_VERSION%"
) else (
    set "MD_EXPLICIT=%~f1"
)

:check_venv
if not exist "%MD_VENV_PY%" goto find_python
"%MD_VENV_PY%" -I -c "%MD_CHECK%; assert sys.prefix != sys.base_prefix; target = os.getenv('MD_EXPLICIT'); assert not target or os.path.samefile(sys._base_executable, target)" >nul 2>&1
if not "%errorlevel%"=="0" goto incompatible_venv
goto install

:find_python
if not defined MD_EXPLICIT goto find_default
set "MD_PY=%MD_EXPLICIT%"
if not exist "%MD_PY%" goto no_python
call :probe_python
if errorlevel 1 goto no_python
goto create_venv

:find_default
rem Prefer the Python that CMD and the Python launcher use by default.
for %%C in (python.exe py.exe) do (
    set "MD_PY=%%C"
    call :probe_python
    if not errorlevel 1 goto create_venv
)

for %%V in (%MD_VERSIONS%) do (
    set "MD_PY=py.exe"
    set "MD_PY_ARGS=-%%V"
    call :probe_python
    if not errorlevel 1 goto create_venv
)
set "MD_PY_ARGS="

rem Read PythonCore registrations even when neither command is configured.
for %%V in (%MD_VERSIONS%) do (
    for %%R in (HKCU HKLM) do (
        set "MD_REG_KEY=%%R\Software\Python\PythonCore\%%V\InstallPath"
        for %%W in (64 32) do (
            set "MD_REG_VIEW=/reg:%%W"
            call :probe_registered
            if not errorlevel 1 goto create_venv
        )
    )
)

rem Other registered distributions may use a different company or version tag.
for %%R in (HKCU HKLM) do (
    for %%W in (64 32) do (
        for /f "tokens=1,2,*" %%A in ('reg.exe query %%R\Software\Python /s /v ExecutablePath /reg:%%W 2^>nul') do (
            if /i "%%A"=="ExecutablePath" (
                set "MD_PY=%%C"
                call :probe_existing_file
                if not errorlevel 1 goto create_venv
            )
        )
    )
)

rem Check executable paths hidden by aliases and installations without a registration.
for /f "delims=" %%P in ('where.exe python.exe python3.exe 2^>nul') do (
    set "MD_PY=%%P"
    call :probe_existing_file
    if not errorlevel 1 goto create_venv
)
for /d %%D in (
    "%LOCALAPPDATA%\Programs\Python\Python*"
    "%LOCALAPPDATA%\Python\pythoncore-*"
    "%ProgramFiles%\Python*"
    "%ProgramFiles(x86)%\Python*"
    "%SystemDrive%\Python*"
    "%USERPROFILE%\anaconda3"
    "%USERPROFILE%\miniconda3"
    "%USERPROFILE%\miniforge3"
) do (
    set "MD_PY=%%~fD\python.exe"
    call :probe_existing_file
    if not errorlevel 1 goto create_venv
)
for %%R in (".python" "%~dp0.python" "%~dp0..\.python" "%APPDATA%\uv\python") do (
    for /d %%D in ("%%~fR\cpython-3.*-windows-*") do (
        set "MD_PY=%%~fD\python.exe"
        call :probe_existing_file
        if not errorlevel 1 goto create_venv
    )
)
goto no_python

:create_venv
echo Creating "%MD_VENV%"...
"%MD_PY%" %MD_PY_ARGS% -I -m venv "%MD_VENV%"
if not "%errorlevel%"=="0" goto install_failed

:install
"%MD_VENV_PY%" -I -X utf8 -c "import sys; print('Python ' + sys.version.split()[0]); print('Base Python: ' + sys._base_executable); print('Environment: ' + sys.prefix)"
if not "%errorlevel%"=="0" goto install_failed
echo Installing MarkItDown with all optional Python dependencies...
"%MD_VENV_PY%" -I -m pip install --disable-pip-version-check --no-input "markitdown[all]"
if not "%errorlevel%"=="0" goto install_failed
"%MD_VENV_PY%" -I -m pip check
if not "%errorlevel%"=="0" goto install_failed
"%MD_VENV_PY%" -I -m markitdown --version
if not "%errorlevel%"=="0" goto startup_failed

echo [OK] Drop files onto run_markitdown.bat to convert them.
set "MD_STATUS=0"
goto finish

:usage
>&2 echo Usage: %~nx0 [3.10, 3.11, 3.12, 3.13, 3.14, or path to python.exe]
goto finish

:no_python
>&2 echo [ERROR] A matching Python 3.10-3.14 with venv and ensurepip was not found.
>&2 echo Checked CMD defaults, Windows registrations, PATH, and common install folders.
>&2 echo You can also pass the full path to a supported python.exe.
goto finish

:incompatible_venv
>&2 echo [ERROR] The existing .venv is unavailable or uses a different Python.
>&2 echo Move or rename .venv before running this installer with a different Python.
goto finish

:install_failed
>&2 echo [ERROR] Installation failed. See the messages above.
goto finish

:startup_failed
>&2 echo [ERROR] MarkItDown was installed but could not start.
>&2 echo If Python is from Anaconda, try a current standalone CPython.
goto finish

:probe_registered
for /f "tokens=2,*" %%A in ('reg.exe query "%MD_REG_KEY%" /v ExecutablePath %MD_REG_VIEW% 2^>nul') do (
    if not "%%B"=="" (
        set "MD_PY=%%B"
        call :probe_existing_file
        if not errorlevel 1 exit /b 0
    )
)
for /f "tokens=2,*" %%A in ('reg.exe query "%MD_REG_KEY%" /ve %MD_REG_VIEW% 2^>nul') do (
    if /i "%%A"=="REG_SZ" (
        set "MD_PY=%%B\python.exe"
        call :probe_existing_file
        if not errorlevel 1 exit /b 0
    )
)
exit /b 1

:probe_existing_file
if not exist "%MD_PY%" exit /b 1
goto probe_python

:probe_python
rem The nonzero handshake confirms Python actually ran, even when an alias exits silently.
"%MD_PY%" %MD_PY_ARGS% -I -c "%MD_CHECK%; import ensurepip, venv; sys.exit(73)" >nul 2>&1
if "%errorlevel%"=="73" exit /b 0
exit /b 1

:finish
if not "%MARKITDOWN_NO_PAUSE%"=="1" pause
exit /b %MD_STATUS%
