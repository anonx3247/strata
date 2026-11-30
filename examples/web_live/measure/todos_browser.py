"""Drives the todos app in headless Chrome: what survives a patch, and the latency of an event.

Usage: python3 -I todos_browser.py DEBUG_PORT APP_URL
"""
import json, statistics, sys, time
sys.path.insert(0, __import__("os").path.dirname(__file__))
from cdp import Page

debug_port, url = sys.argv[1], sys.argv[2]
page = Page(debug_port, "about:blank")
page.call("Page.enable")
page.call("Runtime.enable")
page.call("Emulation.setDeviceMetricsOverride", width=800, height=400, deviceScaleFactor=1, mobile=False)
page.call("Page.navigate", url=url)
assert page.wait_for("document.querySelector('#title') !== null && window.__ready === undefined && document.readyState === 'complete'")
page.js("""
window.__finished = 0; window.__started = 0; window.__errors = [];
document.addEventListener('datastar-fetch', e => {
  if (e.detail.type === 'started') window.__started++;
  if (e.detail.type === 'finished') window.__finished++;
  if (e.detail.type === 'error') window.__errors.push(JSON.stringify(e.detail.argsRaw));
});
true""")
time.sleep(1.0)
results = {}

def settle(timeout=20):
    page.wait_for("window.__started === window.__finished", timeout)
    time.sleep(0.3)
    page.wait_for("window.__started === window.__finished", timeout)

# 1. typing: focus, the text typed and the caret survive the patches each key sends
page.js("document.querySelector('#title').focus(); true")
typed = "Water the plants"
for ch in typed:
    page.call("Input.insertText", text=ch)
settle()
results["typing: focus kept"] = page.js("document.activeElement && document.activeElement.id") == "title"
results["typing: text kept"] = page.js("document.querySelector('#title').value") == typed
results["typing: caret at the end"] = page.js("document.querySelector('#title').selectionStart") == len(typed)
results["typing: counter updated"] = page.js("document.querySelector('.counter').textContent")
# typing in the middle: the caret stays where it was
page.js("const t = document.querySelector('#title'); t.setSelectionRange(5, 5); true")
page.call("Input.insertText", text="X")
settle()
results["middle: text"] = page.js("document.querySelector('#title').value")
results["middle: caret"] = page.js("document.querySelector('#title').selectionStart")

# 2. submitting: the field is cleared by the server (patch-signals), the item added
page.js("document.querySelector('#title').value = ''; document.querySelector('#title').dispatchEvent(new Event('input', {bubbles: true})); true")
settle()
for title, priority in [("Low thing", "low"), ("High thing", "high"), ("Normal thing", "normal")]:
    page.js("document.querySelector('#title').focus(); true")
    for ch in title:
        page.call("Input.insertText", text=ch)
    settle()
    page.js(f"document.querySelector('select[name=priority]').value = {json.dumps(priority)}; true")
    page.js("document.querySelector('button[type=submit]').click(); true")
    settle()
results["submit: field cleared"] = page.js("document.querySelector('#title').value") == ""
results["submit: items"] = page.js("[...document.querySelectorAll('.item .title')].map(e => e.textContent)")
results["submit: focus after"] = page.js("document.activeElement && (document.activeElement.id || document.activeElement.tagName)")

# 3. keyed list: sorting by priority moves the same elements
page.js("[...document.querySelectorAll('li.item')].forEach(li => { li.__mark = li.id; }); true")
before = page.js("[...document.querySelectorAll('li.item')].map(li => li.id)")
page.js("document.querySelector('button.sort').click(); true")
settle()
after = page.js("[...document.querySelectorAll('li.item')].map(li => li.id)")
kept = page.js("[...document.querySelectorAll('li.item')].map(li => li.__mark === li.id)")
results["keyed: order before"] = before
results["keyed: order after"] = after
results["keyed: every element kept"] = all(kept)
results["keyed: elements kept"] = f"{sum(kept)} of {len(kept)}"

# 4. scroll: a toggle doesn't move the page
page.js("window.scrollTo(0, 120); true")
time.sleep(0.2)
y_before = page.js("window.scrollY")
page.js("document.querySelector('li.item input[type=checkbox]').click(); true")
settle()
results["scroll: before"] = y_before
results["scroll: after"] = page.js("window.scrollY")
results["checkbox: checked follows the model"] = page.js("[...document.querySelectorAll('li.item')].map(li => li.className + ':' + li.querySelector('input').checked)")

# 5. latency: a click on a filter, to the end of its patch, measured in the page
page.js("""window.__latency = async (n) => {
  const times = [];
  for (let i = 0; i < n; i++) {
    const buttons = document.querySelectorAll('button.filter');
    const b = buttons[i % 2 === 0 ? 1 : 0];
    const done = new Promise(r => {
      const f = e => { if (e.detail.type === 'finished') { document.removeEventListener('datastar-fetch', f); r(); } };
      document.addEventListener('datastar-fetch', f);
    });
    const t0 = performance.now();
    b.click();
    await done;
    times.push(performance.now() - t0);
  }
  return times;
}; true""")
times = page.js("window.__latency(100)")
results["latency ms (click to patched, 100 clicks): median"] = round(statistics.median(times), 2)
results["latency ms: p90"] = round(sorted(times)[89], 2)
results["latency ms: min"] = round(min(times), 2)
results["errors"] = page.js("window.__errors")
print(json.dumps(results, indent=1))
