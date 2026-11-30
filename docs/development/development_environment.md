# Fluster Development Environment

## Requirements

- `pnpm` is assumed as the package manager. It's written directly into many build scripts and an important part of the architecture.
- `cargo-swift` for building the `fluster_rust` package
- `cargo-nextest` for running rust tests.
- `typeshare-cli` for generating cross-language types... mostly enums.

### Environment

- Set `FLUSTER_IOS_ROOT` to the root directory of the ipad application on your system.
- Set `CONUNDRUM_MONOREPO_ROOT` to the root of the local Conundrum monorepo when its packages are checked out separately. Build scripts resolve Conundrum packages under `packages/rust`, `packages/swift`, `packages/typescript`, and `packages/rust/wasm`; they fall back to `FLUSTER_IOS_ROOT` when unset. `codemirror-lang-bib` and Fluster webview utilities remain under `FLUSTER_IOS_ROOT`.
- Run `./scripts/to_local.sh` to use the Conundrum Rust packages from that checkout. Run `./scripts/to_remote.sh` to restore registry dependencies. CI/CD runs `to_remote.sh` before publishing.
- Set `FLUSTER_PROD_BUILD="true"` to build local packages (not the actual xcode project) for production. You can creat a `.env.public` file the root of the monorepo's workspace to set this local to the project.
