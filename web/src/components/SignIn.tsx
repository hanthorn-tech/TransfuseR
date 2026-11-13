'use client';
import { signIn } from 'next-auth/react';

export default function SignIn() {
  return <button onClick={() => signIn('oidc', { callbackUrl: '/' })}>Sign in</button>;
}
