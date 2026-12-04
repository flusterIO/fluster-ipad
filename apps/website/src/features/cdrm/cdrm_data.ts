import path from "node:path";
import { loadConundrumOutput } from "@conundrum/ts/server";

/**
 * The compiled notes, written by `cdrm compile-project` / `watch-directory` (see
 * `cdrm_config.json`). Read on the server only; committed to git so builds don't need `cdrm`.
 */
export const CDRM_DATABASE = path.join(process.cwd(), "src/features/cdrm/cdrm.db");

/** Every compiled note and the `blog` settings, re-read only when the database changes. */
export const getCdrmOutput = () => loadConundrumOutput(CDRM_DATABASE);

/** One compiled note by its relative path, e.g. `legal/soul.md`. */
export const getCdrmFile = (relativePath: string) =>
    getCdrmOutput().files.find((f) => f.relative_path === relativePath);
