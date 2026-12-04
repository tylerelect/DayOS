"""Use an explicit browser, a Playwright-managed Chromium, or a system browser."""
import os
from pathlib import Path
import sys


def browser_path(chromium):
    explicit = os.environ.get('CHROMIUM')
    if sys.platform == 'darwin' and os.environ.get('DAYOS_ALLOW_MAC_BROWSER_TESTS') != '1':
        return None
    if explicit:
        if not Path(explicit).is_file() or not os.access(explicit, os.X_OK):
            raise RuntimeError(f'CHROMIUM is not an executable: {explicit}')
        return explicit
    # Prefer the browser version installed for this Playwright release.
    if Path(chromium.executable_path).is_file():
        return chromium.executable_path
    for path in ('/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
                 '/usr/bin/chromium', '/usr/bin/google-chrome'):
        if Path(path).is_file() and os.access(path, os.X_OK):
            return path
    return None


def launch_browser(playwright):
    path = browser_path(playwright.chromium)
    if path is None:
        raise RuntimeError('Browser unavailable or macOS launch not opted in. Set DAYOS_ALLOW_MAC_BROWSER_TESTS=1 on macOS only when ready to run browser tests.')
    return playwright.chromium.launch(executable_path=path, headless=True, args=['--no-sandbox'])


if __name__ == '__main__':
    from playwright.sync_api import sync_playwright
    with sync_playwright() as p:
        path = browser_path(p.chromium)
        if path is None:
            raise SystemExit(1)
        print(path)
