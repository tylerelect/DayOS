#!/usr/bin/env python3
"""Serve static assets through a synthetic HTTPS origin with the real CSP.
Verify custom color persistence without requiring a token or live server.
"""
import contextlib
import pathlib
import os
import re
from playwright.sync_api import sync_playwright, expect

ROOT = pathlib.Path(__file__).resolve().parents[1]
WEB = ROOT / 'backend' / 'web'
policy = re.search(r'"(default-src \'none\'; script-src \'self\'; worker-src [^\"]+)"', (ROOT / 'backend/main.go').read_text()).group(1)
with sync_playwright() as p, contextlib.ExitStack() as cleanup:
    browser = p.chromium.launch(executable_path=os.environ.get('CHROMIUM', '/usr/bin/chromium'), headless=True, args=['--no-sandbox'])
    cleanup.callback(browser.close)
    page = browser.new_page()
    errors = []
    page.on('pageerror', lambda error: errors.append(str(error)))
    page.add_init_script("document.addEventListener('securitypolicyviolation', e => window.themeViolations = [...(window.themeViolations || []), e.violatedDirective]);")
    def serve(route):
        name = route.request.url.split('/')[-1] or 'index.html'
        mime = {'html': 'text/html', 'js': 'application/javascript', 'css': 'text/css'}
        if name not in ['index.html', 'app.js', 'recurrence.js', 'ocr.js', 'style.css']:
            route.fulfill(status=404, body='Not found'); return
        route.fulfill(status=200, content_type=mime[name.rsplit('.', 1)[-1]], headers={'Content-Security-Policy': policy}, body=(WEB / name).read_text())
    page.route('https://localhost:8443/**', serve)
    page.goto('https://localhost:8443/')
    for color, bg, fg in [('#ffffff', 'rgb(255, 255, 255)', 'rgb(0, 0, 0)'), ('#000000', 'rgb(0, 0, 0)', 'rgb(255, 255, 255)'), ('#a855f7', 'rgb(168, 85, 247)', 'rgb(0, 0, 0)')]:
        page.evaluate('(color) => saveButtonTheme(color)', color)
        page.reload()
        expect(page.locator('html')).to_have_attribute('data-button-theme', color)
        expect(page.locator('#connect')).to_have_css('background-color', bg)
        expect(page.locator('#connect')).to_have_css('color', fg)
        assert page.evaluate('window.themeViolations || []') == []
    assert not errors, errors
print('PASS: custom color reload and computed styles with server CSP')
