#!/usr/bin/env python3
"""Run one test command detached, retaining its log and exit status in /tmp."""
import os
from pathlib import Path
import shutil
import signal
import subprocess
import sys
import tempfile


def worker(root: str, directory: str, command: list[str]) -> int:
    work = Path(directory)
    try:
        child = subprocess.Popen(command, cwd=root, stdin=subprocess.DEVNULL)
    except OSError as error:
        print(f"Could not start test: {error}", file=sys.stderr)
        (work / "exit-status").write_text("127\n")
        Path(__file__).unlink(missing_ok=True)
        return 127

    def interrupt(_signum, _frame):
        if child.poll() is None:
            child.send_signal(signal.SIGINT)

    signal.signal(signal.SIGTERM, interrupt)
    signal.signal(signal.SIGINT, interrupt)
    try:
        result = child.wait()
        result = result if result >= 0 else 128 - result
        (work / "exit-status").write_text(str(result) + "\n")
        return result
    finally:
        Path(__file__).unlink(missing_ok=True)


def main() -> int:
    if len(sys.argv) >= 5 and sys.argv[1] == "--worker":
        return worker(sys.argv[2], sys.argv[3], sys.argv[4:])
    if len(sys.argv) < 2:
        print("Usage: python3 tests/run_background.py COMMAND [ARG ...]", file=sys.stderr)
        return 2
    root = Path(__file__).resolve().parent.parent
    work = Path(tempfile.mkdtemp(prefix="dayos-test-"))
    script = work / "runner.py"
    shutil.copyfile(__file__, script)
    with (work / "output.log").open("wb") as log:
        process = subprocess.Popen(
            [sys.executable, str(script), "--worker", str(root), str(work), *sys.argv[1:]],
            cwd=root, stdin=subprocess.DEVNULL, stdout=log, stderr=subprocess.STDOUT,
            start_new_session=True,
        )
    print(f"PID: {process.pid}\nLog: {work / 'output.log'}\nExit status: {work / 'exit-status'}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
