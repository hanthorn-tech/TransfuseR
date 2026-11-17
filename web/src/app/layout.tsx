import type { Metadata } from 'next';
import Link from 'next/link';
import './globals.css';
import './ui-47.css';
import { capabilities } from '@/lib/perms';
import BuildMark from '@/components/BuildMark';
import NavToggle from '@/components/NavToggle';
import ThemeToggle from '@/components/ThemeToggle';
import { themeScript } from '@/lib/theme';
import { getCurrentUser } from '@/lib/session';

export const metadata: Metadata = { title: 'TransfuseR', description: 'Prehospital blood transfusion program records and metrics' };
export const dynamic = 'force-dynamic';

export default async function RootLayout({ children }: { children: React.ReactNode }) {
  const user = await getCurrentUser();
  const can = user ? capabilities(user) : null;
  return (
    <html lang="en" suppressHydrationWarning>
      <head><script dangerouslySetInnerHTML={{ __html: themeScript }} /></head>
      <body>
        <header className="top">
          <Link href="/" className="brand">TransfuseR</Link>
          {user && can && <NavToggle />}
          {user && can && (
            <>
              <nav>
                {can.emsRead && <Link href="/responses">EMS responses</Link>}
                {can.emsWrite && <Link href="/link">Link PCRs</Link>}
                {can.emsWrite && <Link href="/import">Import PCRs</Link>}
                {can.hospitalRead && <Link href="/followups">Hospital follow-up</Link>}
                {can.emsRead && <Link href="/program">Program data</Link>}
                {(can.emsRead || can.hospitalRead) && <Link href="/reports">Reports</Link>}
                {(can.emsRead || can.agencyEdit) && <Link href="/agencies">Agencies</Link>}
                <Link href="/facilities">Hospitals</Link>
                {can.emsRead && <Link href="/suppliers">Suppliers</Link>}
                {can.users && <Link href="/users">Users</Link>}
                {can.admin && <Link href="/admin">Admin</Link>}
              </nav>
              <span className="who">{user.displayName} · <a href="/api/logout">Sign out</a></span>
            </>
          )}
          <ThemeToggle />
        </header>
        <main>{children}</main>
        <footer className="foot">TransfuseR version {process.env.TRANSFUSER_BUILD ?? 'development'}<BuildMark /></footer>
      </body>
    </html>
  );
}
