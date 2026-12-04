"""Browser selection regressions; no browser or Playwright installation required."""
import os
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch
from browser_driver import browser_path


class BrowserSelectionTests(unittest.TestCase):
    def test_managed_and_explicit_paths(self):
        with tempfile.TemporaryDirectory() as tmp:
            managed = Path(tmp) / 'managed'
            explicit = Path(tmp) / 'explicit'
            for path in (managed, explicit):
                path.touch()
                path.chmod(0o700)
            chromium = SimpleNamespace(executable_path=str(managed))
            with patch.dict(os.environ, {'CHROMIUM': '', 'DAYOS_ALLOW_MAC_BROWSER_TESTS': '1'}):
                self.assertEqual(browser_path(chromium), str(managed))
            with patch.dict(os.environ, {'CHROMIUM': str(explicit), 'DAYOS_ALLOW_MAC_BROWSER_TESTS': '1'}):
                self.assertEqual(browser_path(chromium), str(explicit))
            with patch.dict(os.environ, {'CHROMIUM': str(explicit) + '-missing', 'DAYOS_ALLOW_MAC_BROWSER_TESTS': '1'}):
                with self.assertRaises(RuntimeError):
                    browser_path(chromium)

    def test_absent_browser(self):
        with patch.dict(os.environ, {'CHROMIUM': ''}), patch('browser_driver.Path.is_file', return_value=False):
            self.assertIsNone(browser_path(SimpleNamespace(executable_path='/missing/managed')))

    def test_managed_browser_requires_opt_in_on_macos(self):
        with tempfile.TemporaryDirectory() as tmp:
            managed = Path(tmp) / 'chromium'
            managed.touch()
            managed.chmod(0o700)
            chromium = SimpleNamespace(executable_path=str(managed))
            with patch('browser_driver.sys.platform', 'darwin'), patch.dict(os.environ, {'CHROMIUM': '', 'DAYOS_ALLOW_MAC_BROWSER_TESTS': ''}):
                self.assertIsNone(browser_path(chromium))
            with patch('browser_driver.sys.platform', 'darwin'), patch.dict(os.environ, {'CHROMIUM': str(managed), 'DAYOS_ALLOW_MAC_BROWSER_TESTS': ''}):
                self.assertIsNone(browser_path(chromium))
            with patch('browser_driver.sys.platform', 'darwin'), patch.dict(os.environ, {'CHROMIUM': '', 'DAYOS_ALLOW_MAC_BROWSER_TESTS': '1'}):
                self.assertEqual(browser_path(chromium), str(managed))


if __name__ == '__main__':
    unittest.main()
