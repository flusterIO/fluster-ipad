import { createBlogModel, type BlogSource } from "@conundrum/ts/ui/blog-ssr";
import data from "#/features/cdrm/cdrm.json";

/**
 * The blog, built once from the compiled notes. Its settings are the `blog` section of
 * `cdrm_config.json`, copied into `cdrm.json` by `cdrm compile-project` / `watch-directory`.
 */
export const blogModel = createBlogModel(data as unknown as BlogSource, { baseUrl: "/blog" });
