import React, { type ReactNode } from "react";
import { BlogIndex, BlogShell, blogFilterFromSearchParams } from "@conundrum/ts/ui/blog-ssr";
import { buildMetadata } from "#/core/seo/site";
import { getBlogModel } from "#/features/blog/blog_model";
import { SidebarBanner } from "#/features/blog/banner";

export const metadata = buildMetadata({
    title: "Fluster & Conundrum Blog",
    description:
        "Guides, release notes and research from the Fluster and Conundrum projects, including the physics paper behind the interactive visualizer.",
    path: "/blog",
});

interface BlogHomePageProps {
    searchParams: Promise<Record<string, string | string[] | undefined> | undefined>;
}

const BlogHomePage = async ({ searchParams }: BlogHomePageProps): Promise<ReactNode> => {
    const filter = blogFilterFromSearchParams(await searchParams);
    const blogModel = getBlogModel();
    return (
        <BlogShell model={blogModel} filter={filter} banner={<SidebarBanner />}>
            <BlogIndex model={blogModel} filter={filter} />
        </BlogShell>
    );
};

BlogHomePage.displayName = "BlogHomePage";

export default BlogHomePage;
