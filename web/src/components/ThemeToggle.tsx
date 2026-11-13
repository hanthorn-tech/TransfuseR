'use client';
import { useEffect, useState } from 'react';
import { THEME_KEY as KEY } from '@/lib/theme';

export default function ThemeToggle() {
  const [theme, setTheme] = useState<'dark' | 'light'>('dark');
  useEffect(() => setTheme(document.documentElement.dataset.theme === 'light' ? 'light' : 'dark'), []);
  function toggle() {
    const next = theme === 'dark' ? 'light' : 'dark';
    if (next === 'light') document.documentElement.dataset.theme = 'light';
    else delete document.documentElement.dataset.theme;
    try { localStorage.setItem(KEY, next); } catch { /* private mode */ }
    setTheme(next);
  }
  return <button type="button" className="theme-toggle" onClick={toggle} aria-label="Switch between dark and light mode">{theme === 'dark' ? 'Light mode' : 'Dark mode'}</button>;
}
