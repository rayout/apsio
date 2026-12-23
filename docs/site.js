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

const watch = document.querySelector('#watch');
const cinema = document.querySelector('#cinema');
const film = document.querySelector('#film');
const playbackError = document.querySelector('#playback-error');

watch.addEventListener('click', event => {
  if (!plainClick(event) || !cinema.showModal || !film.canPlayType('video/mp4')) return;
  event.preventDefault();
  playbackError.hidden = true;
  cinema.showModal();
  // Keep the entire movie off the initial page load, even on a fast connection.
  if (!film.hasAttribute('src')) film.src = watch.href;
  film.play().catch(error => {
    if (cinema.open && error.name !== 'AbortError') playbackError.hidden = false;
  });
});

film.addEventListener('error', () => {
  if (cinema.open) playbackError.hidden = false;
});
cinema.addEventListener('click', event => {
  if (event.target === cinema) cinema.close();
});
cinema.addEventListener('close', () => {
  film.pause();
  film.removeAttribute('src');
  film.load();
  watch.focus({ preventScroll: true });
});
