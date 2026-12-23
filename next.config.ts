import type { NextConfig } from "next";
import createNextIntlPlugin from "next-intl/plugin";

const withNextIntl = createNextIntlPlugin("./src/i18n/request.ts");

const nextConfig: NextConfig = {
  // Self-contained server bundle for the Docker image (Phase 2).
  output: "standalone",
  poweredByHeader: false,
  reactStrictMode: true,
  // This folder is the project root (there is an unrelated lockfile higher up).
  turbopack: { root: process.cwd() },
};

export default withNextIntl(nextConfig);
