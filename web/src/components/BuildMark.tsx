'use client';
import { UI_ALT, UI_KEY, applyUi, currentUi } from '@/lib/theme';

export default function BuildMark() {
  function swap() {
    const root = document.documentElement;
    const next = currentUi(root) ? '' : UI_ALT;
    applyUi(root, next);
    try { if (next) localStorage.setItem(UI_KEY, next); else localStorage.removeItem(UI_KEY); } catch { /* private mode */ }
  }
  return <button type="button" className="mark" onClick={swap} aria-label="=^=">=^=</button>;
}
