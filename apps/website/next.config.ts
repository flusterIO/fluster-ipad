import type { NextConfig } from "next";
import { createMDX } from "fumadocs-mdx/next";

const withMDX = createMDX({
    configPath: "./source.config.ts",
});

const nextConfig: NextConfig = {
    typescript: {
        ignoreBuildErrors: true,
    },
    serverExternalPackages: ["@fluster/webview_utils"],
    // The compiled notes are read at runtime (the blog index and the search endpoint), so the
    // database ships with the server functions.
    outputFileTracingIncludes: {
        "/**": ["./src/features/cdrm/cdrm.db"],
    },
    reactStrictMode: true,
    reactCompiler: false,
    images: {
        remotePatterns: [
            {
                protocol: "https",
                hostname: "ned.ipac.caltech.edu",
                pathname: "/**",
            },
        ],
        minimumCacheTTL: 3600,
    },
};

export default withMDX(nextConfig);
