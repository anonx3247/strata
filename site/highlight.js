// Strata highlighting for every <pre class="strata"> and <pre class="rust">: the keywords of SPEC.md 1.3 and of the prototype, types, holes, f-strings, doc comments.
const KEYWORDS = new Set(`fn type distinct contract impl test example prints law lemma extern pub use as mock derive with blocking pure ghost
let global mut cap move defer
if else match while for in loop return break continue assert dbg except or
true false is self Self it old
spawn scope await select race supervised
arena frozen
requires ensures holds invariant decreases where assumed by
assume calc simplify once unfold witness arithmetic nonlinear bits compute auto
trait model shared derivable derived comptime from capability terminates noalloc
struct enum mod crate super const static dyn ref`.split(/\s+/));
const BUILTIN_TYPES = /^(Int|Natural|Real|Bool|String|[su](?:[1-9]|[1-9]\d|1[01]\d|12[0-8])|usize|f16|f32|f64|bf16)$/;
const TOKEN = /(\/\/.*)|(f?"(?:[^"\\]|\\.)*")|(\?[a-z_]\w*)|\b(0x[\da-fA-F_]+|\d[\d_]*(?:\.\d+)?(?:e-?\d+)?)\b|\b([A-Za-z_]\w*)\b/g;
const escape = text => text.replace(/&/g, '&amp;').replace(/</g, '&lt;');
const span = (kind, text) => `<span class="${kind}">${text}</span>`;
function fString(text) {
  return text.split(/(\{[^{}]*\})/).map((part, i) =>
    i % 2 ? '{' + span('interpolation', highlight(part.slice(1, -1))) + '}' : span('string', escape(part))).join('');
}
function highlight(source) {
  let out = '', last = 0, match;
  const pattern = new RegExp(TOKEN.source, 'g');
  while ((match = pattern.exec(source))) {
    out += escape(source.slice(last, match.index)); last = pattern.lastIndex;
    const [text, comment, string, hole, number, word] = match;
    if (comment) out += span('comment', escape(text));
    else if (string) out += text.startsWith('f') ? fString(text) : span('string', escape(text));
    else if (hole) out += span('hole', text);
    else if (number) out += span('number', text);
    else if (KEYWORDS.has(word)) out += span('keyword', text);
    else if (/^[A-Z]/.test(word) || BUILTIN_TYPES.test(word)) out += span('type', text);
    else out += escape(text);
  }
  return out + escape(source.slice(last));
}
for (const pre of document.querySelectorAll('pre.strata, pre.rust')) pre.innerHTML = highlight(pre.textContent);
// Terminal sessions (<pre class="terminal">): the command after "$ " plain, verdicts and errors coloured, code in the output highlighted.
function terminalLine(line) {
  if (line.startsWith('$ ')) return span('prompt', '$ ') + span('command', escape(line.slice(2)));
  if (/^✓/.test(line)) return span('ok', '✓') + highlight(line.slice(1));
  if (/^(✗|error|rejected)/.test(line)) return span('bad', escape(line));
  if (/^warning/.test(line)) return span('warn', escape(line));
  if (/^(committed|checked|the text)/.test(line)) return escape(line);
  return highlight(line).replace(/#[0-9a-f]{16}/g, h => span('comment', h));
}
for (const pre of document.querySelectorAll('pre.terminal')) pre.innerHTML = pre.textContent.split('\n').map(terminalLine).join('\n');
