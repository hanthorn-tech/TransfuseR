export const THEME_KEY = 'transfuser-theme';
/** Runs before the page paints, so the chosen theme never flashes. Dark is the default. */
export const themeScript = [
  'try{',
  `var t=localStorage.getItem("${THEME_KEY}");`,
  'if(t==="light")document.documentElement.dataset.theme="light";',
  '}catch(e){}',
].join('');
