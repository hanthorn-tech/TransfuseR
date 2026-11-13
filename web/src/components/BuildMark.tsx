'use client';
import { UI_KEY } from '@/lib/theme';

export default function BuildMark() {
  function swap() {
    const root = document.documentElement;
    const on = root.dataset.ui !== 'lcars';
    if (on) root.dataset.ui = 'lcars'; else delete root.dataset.ui;
    try { if (on) localStorage.setItem(UI_KEY, 'lcars'); else localStorage.removeItem(UI_KEY); } catch { /* private mode */ }
  }
  return <button type="button" className="mark" onClick={swap} aria-label="=^=">=^=</button>;
}
