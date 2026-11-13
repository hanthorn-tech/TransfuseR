export const THEME_KEY = 'transfuser-theme';
export const UI_KEY = 'transfuser-ui';
/** Runs before the page paints, so the chosen theme never flashes. Dark is the default. */
export const themeScript = [
  'try{',
  `var t=localStorage.getItem("${THEME_KEY}");`,
  'if(t==="light")document.documentElement.dataset.theme="light";',
  `var u=localStorage.getItem("${UI_KEY}");`,
  'if(u)document.documentElement.dataset.ui=u;',
  '}catch(e){}',
].join('');
