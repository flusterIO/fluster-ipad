const lockedPackages = [];

// @ts-check
/** @type {import("syncpack").RcFile} */
const config = {
  sortPackages: true,
  formatRepository: true,
  sortFirst: [
    "name",
    "version",
    "description",
    "homepage",
    "keywords",
    "funding",
    "author",
    "contributors",
    "type",
    "private",
    "publishConfig",
    "bin",
    "files",
    "scripts",
    "wireit",
    "types",
    "main",
    "exports",
    "engines",
    "dependencies",
    "devDependencies",
    "peerDependencies",
    "prisma",
    "prettier",
    "xo",
    "ava",
    "packageManager",
    "ulld-pluginConfig",
    "pnpm",
    "release-it",
    "commitlint",
    "license",
    "dum-commit",
  ],
  semverGroups: [
    {
      label: "use exact version numbers in production",
      packages: ["**"],
      dependencyTypes: ["prod", "dev", "peer"],
      dependencies: ["**"],
      range: "",
    },
  ],
  customTypes: {
    engines: {
      path: "engines",
      strategy: "versionsByName",
    },
  },
  versionGroups: [
    {
      // "typescript": "*" resolves to TypeScript 7 (the native compiler), which has no
      // JavaScript API; vite-plugin-dts, Next.js and typescript-eslint need one. Exact
      // version, so the "exact version numbers" rule above leaves it alone. TS 7 stays
      // available as @typescript/native.
      dependencies: ["typescript"],
      packages: ["**"],
      pinVersion: "npm:@typescript/typescript6@6.0.2",
      label: "Pin typescript to 6 (TS 7 has no JS API)",
    },
    {
      label: "Ignore local pnpm links and workspace protocols",
      dependencies: ["@conundrum/ts", "@conundrum/*"],
      specifierTypes: ["link"],
      packages: ["**"],
      isIgnored: true,
    },
    {
      dependencyTypes: ["dev"],
      dependencies: ["@types/react-dom"],
      pinVersion: "19.2.2",
      label: "pin @types/react-dom",
    },
    {
      dependencyTypes: ["dev"],
      dependencies: ["@types/react"],
      pinVersion: "19.2.2",
      label: "pin @types/react",
    },
    {
      dependencies: ["react"],
      pinVersion: "19.2.0",
      label: "Pin react in packages.",
    },

    {
      dependencies: ["react-dom"],
      pinVersion: "19.2.0",
      label: "Pin react-dom in packages.",
    },
    {
      dependencies: ["@tanstack/react-table"],
      pinVersion: "8.21.3",
      label: "Pin react-table",
    },
    {
      dependencies: [
        "@codemirror/autocomplete",
        "@codemirror/language",
        "@codemirror/lint",
        "@codemirror/state",
      ],
      pinVersion: "^6.0.0",
      label: "Pin codemirror to v6",
      dependencyTypes: ["peer", "dev", "prod"],
    },
    {
      dependencies: ["@lezer/common", "@lezer/go", "@lezer/markdown"],
      pinVersion: "^1.0.0",
      label: "Pin lezer to latest shared peer.",
      dependencyTypes: ["peer", "dev", "prod"],
    },
    ...lockedPackages.map((n) => {
      return {
        dependencies: [n.name],
        pinVersion: n.version,
        packages: ["!@fluster/website"],
        label: `Pin ${n.name}`,
      };
    }),
  ],
};

/* @ts-ignore */
module.exports = config;
