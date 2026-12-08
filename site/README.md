# site: strata-lang.dev

Plain HTML, one stylesheet, no build step.

- `index.html`: the front page. `about.html`: how the prototype was built.
- `next/`: the front page and docs for the new language, being written; not linked from the current site. `[YOU: …]` on yellow marks text still to write, "draft example" code from `next/examples`.
- `docs/*.html`, `docs/std/*.html`: the prototype's docs, converted once from `docs/*.md` with pandoc. Edit the HTML: the pages are no longer generated.
- `highlight.js`: Strata highlighting for `<pre class="strata">` (and `rust`), with the keywords of SPEC.md 1.3 and of the prototype.
- `nav.js`: a docs page's "on this page", from its `h2`s.
- `style.css`, `fonts/`: Noto Sans Mono for text, Fira Code (ligatures) for code, served from here.
- `install.sh`: the installer, `curl -fsSL https://strata-lang.dev/install.sh | sh`.

```sh
cd site && python3 -m http.server 8000    # http://127.0.0.1:8000
```

Paths are absolute (`/style.css`), so open it through a server, not from disk.

## Hosting

On Vercel, set **Root Directory** to `site`. `vercel.json` serves the folder as is and redirects `/download/…` to the GitHub releases.
