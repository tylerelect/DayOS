#!/usr/bin/env python3
"""Exercise detached-run completion and interruption with synthetic child processes."""
import os
from pathlib import Path
import signal
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[1]
RUNNER = ROOT / "tests/run_background.py"


def start(code: str) -> tuple[int, Path]:
    result = subprocess.run([sys.executable, str(RUNNER), sys.executable, "-u", "-c", code],
                            cwd=ROOT, text=True, capture_output=True, check=True)
    lines = result.stdout.splitlines()
    return int(lines[0].split(": ", 1)[1]), Path(lines[1].split(": ", 1)[1]).parent


def wait_for(path: Path) -> None:
    deadline = time.monotonic() + 15
    while not path.exists():
        if time.monotonic() >= deadline:
            raise AssertionError(f"Timed out waiting for {path}")
        time.sleep(0.05)


_, work = start("print('finished')")
wait_for(work / "exit-status")
assert (work / "exit-status").read_text().strip() == "0"
assert "finished" in (work / "output.log").read_text()

result = subprocess.run([sys.executable, str(RUNNER), "/nonexistent/dayos-test-command"],
                        cwd=ROOT, text=True, capture_output=True, check=True)
work = Path(result.stdout.splitlines()[1].split(": ", 1)[1]).parent
wait_for(work / "exit-status")
assert (work / "exit-status").read_text().strip() == "127"

pid, work = start("import time\ntry:\n print('ready', flush=True)\n time.sleep(60)\nfinally:\n print('cleaned', flush=True)")
deadline = time.monotonic() + 15
while "ready" not in (work / "output.log").read_text():
    if time.monotonic() >= deadline:
        raise AssertionError("Child did not start")
    time.sleep(0.05)
os.kill(pid, signal.SIGTERM)
wait_for(work / "exit-status")
assert (work / "exit-status").read_text().strip() == "130"
assert "cleaned" in (work / "output.log").read_text()
print("PASS: background completion and graceful interruption")
