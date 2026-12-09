// The docs' page list: the sidebar, the previous/next links and "on this page" are filled from it and from each page's h2s.
const PAGES = [
  ['index', 'Introduction'],
  ['install', 'Install'],
  ['hello', 'Hello, world'],
  ['types', 'Types'],
  ['functions', 'Functions'],
  ['errors', 'Results and options'],
  ['contracts', 'Contracts and laws'],
  ['specifying', 'Requires, ensures, invariants'],
  ['concurrency', 'Tasks and channels'],
  ['memory', 'Memory'],
  ['proofs', 'Proofs'],
];
const here = location.pathname.split('/').pop().replace(/\.html$/, '') || 'index';
const at = PAGES.findIndex(([slug]) => slug === here);
const link = ([slug, title], cls = '') => `<a href="/next/docs/${slug}.html"${cls ? ` class="${cls}"` : ''}>${title}</a>`;
document.querySelector('.sidebar').innerHTML = PAGES.map((page, i) => link(page, i === at ? 'current' : '')).join('');
document.querySelector('.pager').innerHTML =
  (at > 0 ? link(PAGES[at - 1]).replace('">', '">← ') : '<span></span>') +
  (at < PAGES.length - 1 ? link(PAGES[at + 1]).replace(/<\/a>$/, ' →</a>') : '<span></span>');
const headings = [...document.querySelectorAll('article h2')];
headings.forEach(h => h.id ||= h.textContent.toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, ''));
document.querySelector('.on-this-page').innerHTML = headings.length
  ? '<div class="muted">On this page</div>' + headings.map(h => `<a href="#${h.id}">${h.textContent}</a>`).join('') : '';
