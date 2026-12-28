const views = [...document.querySelectorAll('.views a')];
const shot = document.querySelector('#shot');
const caption = document.querySelector('#caption');
const zoom = document.querySelector('#zoom');
const viewer = document.querySelector('#viewer');
const full = document.querySelector('#full');

const pinDemo = document.querySelector('.pin-demo');
if (pinDemo && 'IntersectionObserver' in window && matchMedia('(prefers-reduced-motion: no-preference)').matches) {
  const observer = new IntersectionObserver(([entry]) => {
    if (!entry.isIntersecting) return;
    pinDemo.classList.add('play');
    observer.disconnect();
  }, { threshold: .8 });
  observer.observe(pinDemo);
}

function plainClick(event) {
  return !event.metaKey && !event.ctrlKey && !event.shiftKey && !event.altKey;
}

function selectView(link) {
  if (link.hasAttribute('aria-current')) return;
  shot.onload = () => {
    if (shot.animate && matchMedia('(prefers-reduced-motion: no-preference)').matches) {
      shot.animate([{ opacity: .6, transform: 'translateY(4px)' }, { opacity: 1, transform: 'none' }],
        { duration: 250, easing: 'ease-out' });
    }
  };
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

const chapters = [...cinema.querySelectorAll('[data-at]')];

function playFilm() {
  film.play().catch(error => {
    if (cinema.open && error.name !== 'AbortError') playbackError.hidden = false;
  });
}

// Keep the chapter indicator in sync with native scrubbing and replay.
function updateChapter() {
  const time = film.currentTime;
  const active = chapters.find((chapter, i) => {
    const end = chapters[i + 1]?.dataset.at ?? chapter.dataset.until;
    return time >= Number(chapter.dataset.at) && time < Number(end);
  });
  const previous = cinema.querySelector('[aria-current]');
  if (previous === active) return;
  previous?.removeAttribute('aria-current');
  active?.setAttribute('aria-current', 'time');
}

for (const chapter of chapters) {
  chapter.addEventListener('click', () => {
    film.currentTime = Number(chapter.dataset.at);
    playFilm();
  });
}
film.addEventListener('timeupdate', updateChapter);
film.addEventListener('seeked', updateChapter);

watch.addEventListener('click', event => {
  if (!plainClick(event) || !cinema.showModal || !film.canPlayType('video/mp4')) return;
  event.preventDefault();
  playbackError.hidden = true;
  cinema.showModal();
  // Keep the entire movie off the initial page load, even on a fast connection.
  if (!film.hasAttribute('src')) film.src = watch.href;
  playFilm();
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
  updateChapter();
  watch.focus({ preventScroll: true });
});
