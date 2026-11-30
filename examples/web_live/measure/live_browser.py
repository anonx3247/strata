"""Opens the live app in headless Chrome and records what the server pushes: the
uptime it ticks and the verdicts as each `strata verify` ends.

Usage: python3 -I live_browser.py DEBUG_PORT APP_URL SECONDS
"""
import json, sys, time
sys.path.insert(0, __import__("os").path.dirname(__file__))
from cdp import Page

debug_port, url, seconds = sys.argv[1], sys.argv[2], float(sys.argv[3])
page = Page(debug_port, "about:blank")
page.call("Page.enable")
page.call("Page.navigate", url=url)
assert page.wait_for("document.querySelector('#uptime') !== null && document.readyState === 'complete'")
page.js("""window.__seen = []; const t0 = performance.now();
new MutationObserver(() => {
  const u = document.querySelector('#uptime'), r = document.querySelector('#round');
  window.__seen.push([Math.round(performance.now() - t0), u && u.textContent, r && r.textContent,
    [...document.querySelectorAll('.verdicts li')].map(li => li.textContent)]);
}).observe(document.body, {subtree: true, childList: true, characterData: true});
document.querySelector('#toggle').__mark = 1; true""")
end = time.time() + seconds
while time.time() < end:
    time.sleep(1)
seen = page.js("window.__seen")
changes = []
for at, uptime, round_text, verdicts in seen:
    entry = (uptime, round_text, tuple(verdicts))
    if not changes or changes[-1][1:] != entry:
        changes.append((at,) + entry)
print(json.dumps({
    "patches observed": len(seen),
    "toggle button kept across pushes": page.js("document.querySelector('#toggle').__mark === 1"),
    "changes": [{"ms": c[0], "uptime": c[1], "round": c[2], "verdicts": list(c[3])} for c in changes if c[3] or c[0] < 0 or True][-60:],
}, indent=1))
