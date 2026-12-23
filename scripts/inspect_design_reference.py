"""Capture the public design reference for visual review in CI.

Only the user-supplied public design URL is visited. Nothing from the repository is
sent to the site. The generated image remains a CI artifact/annotation.
"""
import base64
import io
import json
from PIL import Image
from playwright.sync_api import sync_playwright

URL = 'https://lemonaide-mcp.lemonys.workers.dev/lemony/flexdrive'
with sync_playwright() as p:
    browser = p.chromium.launch()
    page = browser.new_page(viewport={'width': 1440, 'height': 900}, device_scale_factor=1)
    page.goto(URL, wait_until='networkidle', timeout=60000)
    page.screenshot(path='/tmp/flexdrive-reference.png', full_page=True)
    styles = page.evaluate('''() => {
      const describe = el => { if (!el) return null; const s = getComputedStyle(el);
        return {tag: el.tagName, text: el.innerText?.trim().slice(0,80),
          color:s.color, background:s.backgroundColor, font:s.fontFamily,
          size:s.fontSize, weight:s.fontWeight, radius:s.borderRadius,
          border:s.borderColor, shadow:s.boxShadow}; };
      return {body:describe(document.body), header:describe(document.querySelector('header')),
        heading:describe(document.querySelector('h1')), subheading:describe(document.querySelector('h2')),
        links:[...document.querySelectorAll('a')].slice(0,8).map(describe)};
    }''')
    print('::notice title=Reference computed styles::' + json.dumps(styles, separators=(',', ':')))
    browser.close()
image = Image.open('/tmp/flexdrive-reference.png').convert('RGB')
# Keep each part within GitHub's annotation size limits. Separate images preserve
# readable detail; the viewer can examine them independently.
for index, top in enumerate(range(0, image.height, 900)):
    part = image.crop((0, top, image.width, min(top+900, image.height)))
    part.thumbnail((1000, 625))
    buf = io.BytesIO()
    part.save(buf, format='JPEG', quality=60, optimize=True)
    encoded = base64.b64encode(buf.getvalue()).decode()
    pieces = [encoded[i:i+30000] for i in range(0, len(encoded), 30000)]
    for segment, payload in enumerate(pieces):
        print(f'::notice title=Reference image {index:02d} part {segment:02d}::{payload}')
