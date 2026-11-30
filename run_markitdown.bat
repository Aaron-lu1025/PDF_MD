@echo off
setlocal EnableExtensions DisableDelayedExpansion

rem Usage: run_markitdown.bat [file1 file2 ...]
rem Use the project environment first, with fallbacks for Explorer drag-and-drop.
for %%D in (".venv" "%~dp0.venv" "%~dp0..\.venv") do (
    if exist "%%~fD\Scripts\python.exe" if exist "%%~fD\Scripts\markitdown.exe" (
        set "MD_VENV_PY=%%~fD\Scripts\python.exe"
        goto convert
    )
)
goto missing_venv

:convert

rem Run the embedded Python using the environment created by the installer.
"%MD_VENV_PY%" -I -X utf8 -c "import sys; from pathlib import Path; script = Path(sys.argv.pop(1)); source = script.read_text(encoding='ascii').split('\n# --- EMBEDDED PYTHON ---\n', 1)[1]; exec(compile(source, str(script), 'exec'))" "%~f0" %*
set "MD_STATUS=%errorlevel%"
goto finish

:missing_venv
>&2 echo [ERROR] Run install_markitdown.bat from the project folder first.
set "MD_STATUS=1"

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
        output = source.with_name(f"{name}.md")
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
