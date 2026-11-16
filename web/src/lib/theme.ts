export const THEME_KEY = 'transfuser-theme';
export const UI_KEY = 'transfuser-ui';
/** The alternate displays, in the order the mark in the footer steps through them. */
export const UI_STEPS = ['', 'lcars', 'lcars-red'] as const;
/** Puts a display on the page: `data-ui` holds the frame, `data-alert` the second palette. */
export function applyUi(root: HTMLElement, value: string) {
  if (value) root.dataset.ui = 'lcars'; else delete root.dataset.ui;
  if (value === 'lcars-red') root.dataset.alert = 'red'; else delete root.dataset.alert;
}
/** The display on the page now, as stored. */
export function currentUi(root: HTMLElement) {
  return root.dataset.ui ? (root.dataset.alert === 'red' ? 'lcars-red' : 'lcars') : '';
}
/** Runs before the page paints, so the chosen theme never flashes. Dark is the default. */
export const themeScript = [
  'try{',
  `var t=localStorage.getItem("${THEME_KEY}");`,
  'if(t==="light")document.documentElement.dataset.theme="light";',
  `var u=localStorage.getItem("${UI_KEY}");`,
  'if(u==="lcars"||u==="lcars-red")document.documentElement.dataset.ui="lcars";',
  'if(u==="lcars-red")document.documentElement.dataset.alert="red";',
  '}catch(e){}',
].join('');
