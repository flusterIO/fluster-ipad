import { createBlogModel, type BlogModel } from "@conundrum/ts/ui/blog-ssr";
import { getCdrmOutput } from "#/features/cdrm/cdrm_data";

let cached: { output: ReturnType<typeof getCdrmOutput>; model: BlogModel } | null = null;

/**
 * The blog, built from the compiled notes and the `blog` section of `cdrm_config.json`. Rebuilt
 * only when the notes change.
 */
export const getBlogModel = (): BlogModel => {
    const output = getCdrmOutput();
    if (cached?.output !== output) {
        cached = { output, model: createBlogModel(output, { baseUrl: "/blog" }) };
    }
    return cached.model;
};
