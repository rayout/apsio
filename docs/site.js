const views = [...document.querySelectorAll('.views a')];
const shot = document.querySelector('#shot');
const caption = document.querySelector('#caption');
const zoom = document.querySelector('#zoom');
const viewer = document.querySelector('#viewer');
const full = document.querySelector('#full');

function plainClick(event) {
  return !event.metaKey && !event.ctrlKey && !event.shiftKey && !event.altKey;
}

function selectView(link) {
  for (const item of views) item.removeAttribute('aria-current');
  link.setAttribute('aria-current', 'true');
  shot.src = zoom.href = link.href;
  shot.alt = link.dataset.alt;
  caption.textContent = link.dataset.caption;
}

for (const [index, link] of views.entries()) {
  link.addEventListener('click', event => {
    if (!plainClick(event)) return;
    event.preventDefault();
    selectView(link);
  });
  link.addEventListener('keydown', event => {
    if (event.key !== 'ArrowLeft' && event.key !== 'ArrowRight') return;
    event.preventDefault();
    const offset = event.key === 'ArrowLeft' ? -1 : 1;
    const next = views[(index + offset + views.length) % views.length];
    next.focus();
    selectView(next);
  });
}

zoom.addEventListener('click', event => {
  if (!plainClick(event) || !viewer.showModal) return;
  event.preventDefault();
  full.src = shot.src;
  full.alt = shot.alt;
  viewer.showModal();
});
viewer.addEventListener('click', event => {
  if (event.target === viewer) viewer.close();
});
