import path from "path";

/** The Fluster repository root. */
export const flusterRoot = path.resolve(__dirname, "../../");

/**
 * The Conundrum repository root: `CONUNDRUM_MONOREPO_ROOT` when set, otherwise the usual
 * checkout next to this one (`~/Desktop/rust/projects/conundrum` beside `~/Desktop/swift/Fluster`).
 */
export const conundrumRoot = process.env.CONUNDRUM_MONOREPO_ROOT
    ? path.resolve(process.env.CONUNDRUM_MONOREPO_ROOT)
    : path.resolve(flusterRoot, "../../rust/projects/conundrum");
