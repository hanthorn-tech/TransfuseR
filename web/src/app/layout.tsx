import type { Metadata } from 'next';
import Link from 'next/link';
import './globals.css';
import { capabilities } from '@/lib/perms';
import { getCurrentUser } from '@/lib/session';

export const metadata: Metadata = { title: 'TransfuseR', description: 'Prehospital blood transfusion program records and metrics' };
export const dynamic = 'force-dynamic';

export default async function RootLayout({ children }: { children: React.ReactNode }) {
  const user = await getCurrentUser();
  const can = user ? capabilities(user) : null;
  return (
    <html lang="en">
      <body>
        <header className="top">
          <Link href="/" className="brand">TransfuseR</Link>
          {user && can && (
            <>
              <nav>
                {can.emsRead && <Link href="/responses">EMS responses</Link>}
                {can.hospitalRead && <Link href="/followups">Hospital follow-up</Link>}
                {can.emsRead && <Link href="/program">Program data</Link>}
                {(can.emsRead || can.hospitalRead) && <Link href="/reports">Reports</Link>}
                {(can.emsRead || can.agencyEdit) && <Link href="/agencies">Agencies</Link>}
                <Link href="/facilities">Hospitals</Link>
                {can.admin && <Link href="/admin">Admin</Link>}
              </nav>
              <span className="who">{user.displayName} · <a href="/api/logout">Sign out</a></span>
            </>
          )}
        </header>
        <main>{children}</main>
      </body>
    </html>
  );
}
