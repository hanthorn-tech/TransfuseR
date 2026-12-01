/** @type {import('next').NextConfig} */
const nextConfig = {
  reactStrictMode: true,
  poweredByHeader: false,
  serverExternalPackages: ['pg'],
  // The Windows edition runs the self-contained server (.next/standalone) with a bundled Node: NEXT_OUTPUT=standalone.
  ...(process.env.NEXT_OUTPUT === 'standalone' ? { output: 'standalone' } : {}),
};
export default nextConfig;
