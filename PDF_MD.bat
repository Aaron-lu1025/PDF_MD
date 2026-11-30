@echo off
setlocal EnableExtensions DisableDelayedExpansion

rem Drop one or more PDF files onto this BAT, or pass their paths in CMD.
rem The virtual environment lives next to this BAT regardless of the working directory.
set "MD_VENV=%~dp0.venv"
set "MD_VENV_PY=%MD_VENV%\Scripts\python.exe"
set "MD_VERSIONS=3.14 3.13 3.12 3.11 3.10"
set "MD_PY_ARGS="
set "MD_STATUS=1"
set "PYTHON_MANAGER_AUTOMATIC_INSTALL=false"
set "PYLAUNCHER_ALLOW_INSTALL="
set "MD_CHECK=import sys; assert (3, 10) <= sys.version_info[:2] <= (3, 14)"
set "MD_VENV_CHECK=%MD_CHECK%; assert sys.prefix != sys.base_prefix"

call :environment_ready
if not errorlevel 1 goto convert

if not exist "%MD_VENV%\" mkdir "%MD_VENV%"
if not exist "%MD_VENV%\" goto setup_unavailable
set "MD_SETUP_STATUS="
(
    call :ensure_environment
) 9>>"%MD_VENV%\.pdf-md-install.lock"
if not defined MD_SETUP_STATUS goto setup_unavailable
if not "%MD_SETUP_STATUS%"=="0" goto finish

:convert
rem The source paths are interpreted in the original CMD working directory.
"%MD_VENV_PY%" -I -X utf8 -c "import sys; from pathlib import Path; script = Path(sys.argv.pop(1)); source = script.read_text(encoding='ascii').split('\n# --- EMBEDDED PYTHON ---\n', 1)[1]; exec(compile(source, str(script), 'exec'))" "%~f0" %*
set "MD_STATUS=%errorlevel%"
goto finish

:setup_unavailable
>&2 echo [ERROR] Could not start setup. Check folder permissions or wait for another setup to finish.
goto finish

:environment_ready
if not exist "%MD_VENV_PY%" exit /b 1
"%MD_VENV_PY%" -I -c "%MD_VENV_CHECK%; import markitdown.__main__, pdfminer.high_level, pdfplumber; sys.exit(73)" >nul 2>&1
if "%errorlevel%"=="73" exit /b 0
exit /b 1

:ensure_environment
set "MD_SETUP_STATUS=1"
call :environment_ready
if not errorlevel 1 goto setup_done
echo [SETUP] Preparing MarkItDown in "%MD_VENV%"...
if not exist "%MD_VENV_PY%" goto find_default
"%MD_VENV_PY%" -I -c "%MD_VENV_CHECK%; sys.exit(73)" >nul 2>&1
if not "%errorlevel%"=="73" goto incompatible_venv
goto install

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
"%MD_VENV_PY%" -I -m pip --version >nul 2>&1
if not "%errorlevel%"=="0" (
    "%MD_VENV_PY%" -I -m ensurepip --upgrade || goto install_failed
)
echo Installing MarkItDown with all optional Python dependencies...
"%MD_VENV_PY%" -I -m pip install --disable-pip-version-check --no-input "markitdown[all]"
if not "%errorlevel%"=="0" goto install_failed
"%MD_VENV_PY%" -I -m pip check
if not "%errorlevel%"=="0" goto install_failed
call :environment_ready
if errorlevel 1 goto startup_failed
"%MD_VENV_PY%" -I -m markitdown --version
if not "%errorlevel%"=="0" goto startup_failed

:setup_done
set "MD_SETUP_STATUS=0"
exit /b 0

:no_python
>&2 echo [ERROR] A matching Python 3.10-3.14 with venv and ensurepip was not found.
>&2 echo Checked CMD defaults, Windows registrations, PATH, and common install folders.
exit /b 1

:incompatible_venv
>&2 echo [ERROR] The existing .venv cannot run a supported Python.
>&2 echo Move or rename it before retrying setup.
exit /b 1

:install_failed
>&2 echo [ERROR] Installation failed. See the messages above.
exit /b 1

:startup_failed
>&2 echo [ERROR] MarkItDown or its PDF dependencies could not start.
>&2 echo If Python is from Anaconda, try a current standalone CPython.
exit /b 1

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

# --- EMBEDDED PYTHON ---
from itertools import count
from pathlib import Path
import subprocess
import sys
from time import monotonic


def elapsed(started_at):
    minutes, seconds = divmod(int(monotonic() - started_at), 60)
    return f"{minutes:02d}:{seconds:02d}"


def run_with_progress(command, label, started_at):
    with subprocess.Popen(command) as process:
        try:
            while True:
                try:
                    status = process.wait(timeout=1)
                    break
                except subprocess.TimeoutExpired:
                    print(f"{label} Still processing ({elapsed(started_at)} elapsed)", flush=True)
        except BaseException:
            process.kill()
            raise

    if status:
        raise subprocess.CalledProcessError(status, command)


def convert_to_markdown(source, label, started_at):
    for number in count(1):
        name = source.stem if number == 1 else f"{source.stem} ({number})"
        output = script.with_name(f"{name}.md")
        try:
            with output.open("xb"):
                pass
        except FileExistsError:
            continue

        command = [
            sys.executable, "-I", "-X", "utf8", "-m", "markitdown",
            str(source), "-o", str(output),
        ]
        try:
            run_with_progress(command, label, started_at)
        except BaseException:
            output.unlink(missing_ok=True)
            raise
        return output


def main():
    inputs = sys.argv[1:]
    if not inputs:
        try:
            response = input("Paste or drop a file path here, then press Enter: ")
        except (EOFError, KeyboardInterrupt):
            return 1
        path = response.strip().strip('"')
        if not path:
            print("[ERROR] No input file was given.", file=sys.stderr)
            return 1
        inputs = [path]

    batch_start = monotonic()
    total = len(inputs)
    failed = 0
    for index, path in enumerate(inputs, start=1):
        file_start = monotonic()
        label = f"[{index}/{total}]"
        print(f"{label} Processing: {path}", flush=True)
        try:
            source = Path(path).absolute()
            if not source.is_file():
                raise FileNotFoundError("Expected a local file")
            output = convert_to_markdown(source, label, file_start)
            print(f"{label} [OK] {output} ({elapsed(file_start)} elapsed)", flush=True)
        except Exception as error:
            print(f"{label} [ERROR] {path}: {error}", file=sys.stderr, flush=True)
            failed += 1

    print(
        f"[DONE] {total - failed}/{total} converted, {failed} failed "
        f"({elapsed(batch_start)} elapsed)",
        flush=True,
    )
    return int(failed > 0)


sys.exit(main())
