/* Snow is confined to the Christmas film. The center stays clear for the ornament and gifts. */
const styles = document.createElement('link');
styles.rel = 'stylesheet';
styles.href = new URL('./snow.css', import.meta.url).href;

const field = document.createElement('div');
field.className = 'crystal-snow';
field.setAttribute('aria-hidden', 'true');
field.inert = true;

const zones = [
  {name:'west', lanes:10, phase:.09}, {name:'east', lanes:10, phase:.47},
  {name:'crown', lanes:6, phase:.82}, {name:'sill', lanes:4, phase:.29}
];

// Fixed phases keep the first frame populated, including when autoplay takes longer.
function sample(i, phase) {
  return (i * .61803398875 + phase) % 1;
}
function addZone({name, lanes, phase}, index) {
  const region = document.createElement('div');
  region.className = 'crystal-region ' + name;
  for (let i = 0; i < lanes; i++) {
    const depth = (i + index) % 5;
    const near = depth === 0;
    const middle = depth === 1 || depth === 3;
    const jitter = sample(i, phase);
    const seconds = (near ? 5.5 : middle ? 8.5 : 12.5) + jitter * 3;
    const duration = index > 1 ? seconds * .54 : seconds;
    const size = (near ? 4.05 : middle ? 1.65 : .64) * (.87 + .32 * jitter);
    const flake = document.createElement('i');
    flake.style.left = (10 + (i + .5) / lanes * 78) + '%';
    flake.style.setProperty('--flake-size', size.toFixed(2) + 'vmin');
    flake.style.setProperty('--facet', ((i * 5 + index * 2) % 6 * 20) + '%');
    flake.style.setProperty('--peak', String(near ? .9 : middle ? .73 : .43));
    flake.style.setProperty('--curl', ((i % 2 ? -1 : 1) * (near ? 15 : middle ? 9 : 5)) + 'cqw');
    flake.style.setProperty('--face', Math.round(jitter * 180) + 'deg');
    flake.style.setProperty('--reverse', (i + index) % 2 ? '-1' : '1');
    flake.style.animationDuration = duration.toFixed(2) + 's';
    flake.style.animationDelay = (-duration * sample(i,phase + index * .17)).toFixed(2) + 's';
    region.append(flake);
  }
  field.append(region);
}

const stage = document.querySelector('#movieSurface');
if (stage && document.documentElement.dataset.tac9Theme === 'christmas') {
  zones.forEach(addZone);
  document.head.append(styles);
  const setVisibility = () => field.toggleAttribute('data-paused', document.hidden);
  setVisibility();
  document.addEventListener('visibilitychange', setVisibility);
  window.addEventListener('pagehide', () => document.removeEventListener('visibilitychange', setVisibility), {once:true});
  stage.append(field);
}

