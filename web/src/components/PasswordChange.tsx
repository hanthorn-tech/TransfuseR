'use client';
import { useState } from 'react';
import { PasswordForm } from './SignIn';

export default function PasswordChange({ username }: { username: string }) {
  const [done, setDone] = useState(false);
  if (done) return <p className="message">Your password was changed.</p>;
  return <PasswordForm username={username} fixedUsername onDone={() => setDone(true)} />;
}
