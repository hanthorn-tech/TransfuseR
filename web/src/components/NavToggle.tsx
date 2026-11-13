'use client';
import { useEffect, useState } from 'react';

/** The menu button of the header on a phone. The menu closes when a link in it is used. */
export default function NavToggle() {
  const [open, setOpen] = useState(false);
  useEffect(() => {
    const header = document.querySelector('header.top');
    if (!header) return;
    if (open) header.setAttribute('data-open', ''); else header.removeAttribute('data-open');
    const close = (e: Event) => { if ((e.target as HTMLElement).closest('nav a, .who a')) setOpen(false); };
    header.addEventListener('click', close);
    return () => header.removeEventListener('click', close);
  }, [open]);
  return <button type="button" className="menu-toggle" aria-label="Menu" aria-expanded={open} onClick={() => setOpen(o => !o)}><span /><span /><span /></button>;
}
