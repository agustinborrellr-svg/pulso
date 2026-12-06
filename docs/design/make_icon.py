"""Pulse app icon: renders pulse_icon.svg to the app icon (1024, opaque) and the in-app logo (512).

usage: python docs/design/make_icon.py   (needs: pip install playwright pillow; playwright install chromium)
"""
import io, pathlib
from PIL import Image
from playwright.sync_api import sync_playwright

root = pathlib.Path(__file__).resolve().parents[2]
svg = (root / "docs/design/pulse_icon.svg").read_text(encoding="utf-8")
assets = root / "App/Resources/Assets.xcassets"

with sync_playwright() as p:
    b = p.chromium.launch()
    pg = b.new_page(viewport={"width": 1024, "height": 1024})
    pg.set_content(f'<html><body style="margin:0">{svg.replace("<svg ", "<svg width=\"1024\" height=\"1024\" ", 1)}</body></html>')
    png = pg.screenshot(clip={"x": 0, "y": 0, "width": 1024, "height": 1024})
    b.close()

icon = Image.open(io.BytesIO(png)).convert("RGB")   # App Store icons must have no alpha
icon.save(assets / "AppIcon.appiconset/icon-1024.png")
icon.resize((512, 512), Image.LANCZOS).save(assets / "Logo.imageset/logo.png")
print("ok")
