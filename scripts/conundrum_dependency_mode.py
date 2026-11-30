#!/usr/bin/env python3
"""Switch Fluster's Cargo manifests between registry and local Conundrum crates."""

from __future__ import annotations

import os
import re
import sys
from pathlib import Path


ROOT = Path(__file__).resolve().parent.parent
DEPENDENCIES = {
    "packages/rust/fluster_desktop_fs/Cargo.toml": {
        "conundrum_lang": "packages/rust/conundrum",
        "conundrum_config": "packages/rust/conundrum_config",
    },
    "packages/rust/fluster_internal_cli/Cargo.toml": {
        "conundrum_lang": "packages/rust/conundrum",
    },
    "packages/rust/fluster_core_utilities/Cargo.toml": {
        "conundrum_lang": "packages/rust/conundrum",
    },
    "packages/rust/wasm/fluster_wasm/Cargo.toml": {
        "conundrum_lsp": "packages/rust/conundrum_lsp",
        "conundrum_lang": "packages/rust/conundrum",
    },
}


def dependency_pattern(name: str) -> re.Pattern[str]:
    return re.compile(rf'^(\s*{re.escape(name)}\s*=\s*\{{)(.*)(\}}\s*(?:#.*)?)$')


def update_line(line: str, name: str, local_package: Path | None, manifest: Path) -> str:
    match = dependency_pattern(name).match(line)
    if not match:
        return line

    prefix, body, suffix = match.groups()
    body = re.sub(r'\s*path\s*=\s*"[^"]*"\s*,?', '', body).strip().strip(',')
    if local_package is not None:
        path = os.path.relpath(local_package, manifest.parent).replace(os.sep, "/")
        body = f'path = "{path}", {body}' if body else f'path = "{path}"'
    return f"{prefix} {body} {suffix}"


def main() -> int:
    if len(sys.argv) not in (2, 3) or sys.argv[1] not in {"local", "remote"}:
        print("usage: conundrum_dependency_mode.py local|remote [conundrum-root]", file=sys.stderr)
        return 2

    mode = sys.argv[1]
    conundrum_root = Path(sys.argv[2]).expanduser().resolve() if len(sys.argv) == 3 else None
    if mode == "local":
        if conundrum_root is None:
            env_root = os.environ.get("CONUNDRUM_MONOREPO_ROOT")
            conundrum_root = Path(env_root).expanduser().resolve() if env_root else None
        if conundrum_root is None or not (conundrum_root / "Cargo.toml").is_file():
            print(
                "Set CONUNDRUM_MONOREPO_ROOT to a Conundrum checkout containing Cargo.toml.",
                file=sys.stderr,
            )
            return 1

    errors = []
    updates: dict[Path, str] = {}
    for manifest_name, dependencies in DEPENDENCIES.items():
        manifest = ROOT / manifest_name
        original = manifest.read_text()
        lines = original.splitlines()
        for dependency, package_path in dependencies.items():
            package_root = conundrum_root / package_path if conundrum_root else None
            if package_root is not None and not (package_root / "Cargo.toml").is_file():
                errors.append(f"Missing local package manifest: {package_root / 'Cargo.toml'}")
                continue
            pattern = dependency_pattern(dependency)
            matching = [index for index, line in enumerate(lines) if pattern.match(line)]
            if len(matching) != 1:
                errors.append(f"Expected one {dependency} entry in {manifest_name}; found {len(matching)}")
                continue
            index = matching[0]
            lines[index] = update_line(lines[index], dependency, package_root, manifest)
        updates[manifest] = "\n".join(lines) + "\n"

    if errors:
        print("\n".join(errors), file=sys.stderr)
        return 1
    for manifest, content in updates.items():
        manifest.write_text(content)
    print(f"Conundrum Cargo dependencies set to {mode} mode.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
