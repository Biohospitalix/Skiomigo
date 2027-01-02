const steps = [...document.querySelectorAll('.steps details')];
const preview = document.querySelector('#preview');

function showScreen(step) {
  for (const other of steps) {
    if (other !== step) other.open = false;
  }
  preview.src = step.dataset.screen;
  preview.alt = step.dataset.alt;
  preview.className = step.dataset.shape || '';
}

for (const step of steps) {
  step.addEventListener('toggle', () => {
    if (step.open) showScreen(step);
  });
  step.querySelector('summary').addEventListener('click', event => {
    if (step.open) event.preventDefault();
  });
}

const share = document.querySelector('.share');
share.addEventListener('click', async event => {
  if (!navigator.share && !navigator.clipboard) return;
  event.preventDefault();
  const url = document.querySelector('link[rel="canonical"]').href;
  try {
    if (navigator.share) {
      await navigator.share({title: 'Skiomigo', text: 'Skiez pour de vrai. Rejouez vos pistes en 3D.', url});
    } else {
      await navigator.clipboard.writeText(url);
      share.querySelector('span').textContent = 'Lien copié !';
    }
  } catch (error) {
    if (error.name !== 'AbortError') location.href = share.href;
  }
});
