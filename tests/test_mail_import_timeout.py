"""Regression guard for the bounded Apple Mail scripting subprocess."""

from pathlib import Path


SOURCE = Path(__file__).parents[1] / "frontend/Sources/Integrations/MailImport.swift"


def test_mail_import_process_is_bounded_and_pipe_is_drained_concurrently():
    source = SOURCE.read_text()
    assert "withThrowingTaskGroup(of: ProcessEvent.self)" in source
    assert "process.waitUntilExit()" in source
    assert "while data == nil || status == nil" in source
    assert "Task.sleep(for: timeout)" in source
    assert "Darwin.kill(process.processIdentifier, SIGKILL)" in source
    assert "guard process.isRunning else { return }" in source
    assert "data.count + chunk.count > 16_000_000" in source


if __name__ == "__main__":
    test_mail_import_process_is_bounded_and_pipe_is_drained_concurrently()
