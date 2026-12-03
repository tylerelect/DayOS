"""Static asset checks; rendering requires optional Python CairoSVG."""
from pathlib import Path
import re
import tomllib
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
assets = ROOT / 'assets'
source = (ROOT / 'src/main.rs').read_text()
manifest = tomllib.loads((ROOT / 'Cargo.toml').read_text())
assert manifest['dependencies']['gtk']['package'] == 'gtk4'
refs = set(re.findall(r'include_bytes!\("../assets/([^"\n]+)"\)', source))
assert refs == {p.name for p in assets.glob('*.svg')}, refs
for ref in sorted(refs):
    element = ET.parse(assets / ref).getroot()
    assert element.tag.endswith('svg') and element.attrib['viewBox'] == '0 0 32 32'
    assert not any('href' in key for node in element.iter() for key in node.attrib), ref
    try:
        import cairosvg
    except ImportError:
        continue
    png = cairosvg.svg2png(url=str(assets / ref))
    assert png.startswith(b'\x89PNG'), ref
css = (assets / 'luna.css').read_text()
try:
    import tinycss2
except ImportError:
    pass
else:
    rules = tinycss2.parse_stylesheet(css, skip_comments=True, skip_whitespace=True)
    for rule in rules:
        assert rule.type == 'qualified-rule', rule
        selector = tinycss2.serialize(rule.prelude).strip()
        assert all(x.strip().startswith('.dayos') for x in selector.split(',')), selector
        for declaration in tinycss2.parse_declaration_list(rule.content, skip_comments=True, skip_whitespace=True):
            assert declaration.type == 'declaration', declaration
assert 'set_titlebar(' not in source and 'set_cursor(' not in source
api = (ROOT / 'src/api.rs').read_text()
assert 'Policy::none()' in api and '.no_proxy()' in api and 'DayOS-History' in api
assert '.post(' in api and 'danger_accept_invalid' not in api
assert 'save_journal(&j)?' in api and 'api/sync/mutations' in api
print(f'Validated {len(refs)} SVG icons, frontend-only theme scope and API guardrail source checks.')
