'use client';
import { UI_KEY, UI_STEPS, applyUi, currentUi } from '@/lib/theme';

export default function BuildMark() {
  function swap() {
    const root = document.documentElement;
    const next = UI_STEPS[(UI_STEPS.indexOf(currentUi(root) as (typeof UI_STEPS)[number]) + 1) % UI_STEPS.length];
    applyUi(root, next);
    try { if (next) localStorage.setItem(UI_KEY, next); else localStorage.removeItem(UI_KEY); } catch { /* private mode */ }
  }
  return <button type="button" className="mark" onClick={swap} aria-label="=^=">=^=</button>;
}
