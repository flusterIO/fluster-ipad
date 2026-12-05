import { describe, expect, it } from "vitest";
import { isInMath } from "./math_shorthand";

describe("isInMath", () => {
    it("finds inline and display math", () => {
        expect(isInMath("Energy $E = mc")).toBe(true);
        expect(isInMath("$$\n\\int_0")).toBe(true);
    });

    it("ignores closed math, code and escaped dollars", () => {
        expect(isInMath("Energy $E$ is ")).toBe(false);
        expect(isInMath("$$\nx\n$$\nafter")).toBe(false);
        expect(isInMath("```\n$x")).toBe(false);
        expect(isInMath("`$x")).toBe(false);
        expect(isInMath("costs \\$5 and")).toBe(false);
    });
});
