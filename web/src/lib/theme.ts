export const THEME_KEY = 'transfuser-theme';
export const UI_KEY = 'transfuser-ui';
/** The mark in the footer switches between the usual display and the alternate one. */
export const UI_ALT = 'lcars-red';
/** Puts a display on the page: `data-ui` holds the frame, `data-alert` the second palette. */
export function applyUi(root: HTMLElement, value: string) {
  if (value) root.dataset.ui = 'lcars'; else delete root.dataset.ui;
  if (value) root.dataset.alert = 'red'; else delete root.dataset.alert;
}
/** The display on the page now, as stored. */
export function currentUi(root: HTMLElement) {
  return root.dataset.ui ? UI_ALT : '';
}
/** Runs before the page paints, so the chosen theme never flashes. Dark is the default. */
export const themeScript = [
  'try{',
  `var t=localStorage.getItem("${THEME_KEY}");`,
  'if(t==="light")document.documentElement.dataset.theme="light";',
  `var u=localStorage.getItem("${UI_KEY}");`,
  'if(u){document.documentElement.dataset.ui="lcars";document.documentElement.dataset.alert="red";}',
  '}catch(e){}',
].join('');
