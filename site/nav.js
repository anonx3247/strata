// "On this page": a link to each h2 of the docs page.
const headings = [...document.querySelectorAll('article h2')];
headings.forEach(h => h.id ||= h.textContent.toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, ''));
document.querySelector('.on-this-page').innerHTML = headings.length > 1
  ? '<div class="muted">On this page</div>' + headings.map(h => `<a href="#${h.id}">${h.textContent}</a>`).join('') : '';
