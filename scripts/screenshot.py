"""Take a screenshot of a page. Usage: python scripts/screenshot.py URL OUT.png"""

import sys

from playwright.sync_api import sync_playwright

url, out = sys.argv[1], sys.argv[2]
with sync_playwright() as p:
    browser = p.chromium.launch()
    page = browser.new_page(viewport={"width": 900, "height": 900})
    page.goto(url)
    page.wait_for_selector("#average")
    page.screenshot(path=out, full_page=True)
    browser.close()
