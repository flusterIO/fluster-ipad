import React, { type ReactNode } from "react";
import { slugToFilePath } from "@conundrum/ts/pathUtils";
import { notFound } from "next/navigation";
import { ClientConundrumPage } from "./client_cdrm";
import { type AnyBuilderOutput } from "../../../../../../../packages/rust/conundrum_ts/dist/src/types/general";
import { ConundrumLoader } from "#/features/cdrm/cdrm_loader";
import type { Metadata } from "next";
import { JsonLd } from "#/core/seo/json_ld";
import { absoluteUrl, buildMetadata, paper, seo } from "#/core/seo/site";
import { findBlogEntry, getBlogEntries } from "#/core/seo/blog_entries";
import { breadcrumbJsonLd } from "#/core/seo/structured_data";
import { BlogBreadcrumb, BlogPostNav, BlogShell } from "@conundrum/ts/ui/blog-ssr";
import { getBlogModel } from "#/features/blog/blog_model";
import { getCdrmFile } from "#/features/cdrm/cdrm_data";
import { SidebarBanner } from "#/features/blog/banner";

interface ByPagePageProps {
    params: Promise<{ slug?: string[] }>;
}

export const dynamicParams = false;

export const generateStaticParams = (): { slug: string[] }[] =>
    getBlogEntries().map((e) => ({ slug: e.slug }));

export const generateMetadata = async (
    props: ByPagePageProps,
): Promise<Metadata> => {
    const entry = findBlogEntry((await props.params).slug);
    if (!entry) {
        return { robots: { index: false, follow: false } };
    }
    return buildMetadata({
        title: entry.title,
        description: entry.description ?? seo.description,
        path: entry.path,
        type: "article",
        keywords: entry.subject === "Physics" ? paper.keywords : seo.keywords,
    });
};

const ByPagePage = async (props: ByPagePageProps): Promise<ReactNode> => {
    const p = await props.params;
    const item = getCdrmFile(slugToFilePath(p.slug ?? []));
    if (!item) {
        return notFound();
    }
    const entry = findBlogEntry(p.slug);
    const blogModel = getBlogModel();
    return (
        <BlogShell model={blogModel} activePost={item.relative_path} banner={<SidebarBanner />}>
        <div className="@container/mdx @container/cdrm mdx w-full overflow-x-hidden px-6">
            {entry && (
                <JsonLd
                    data={[
                        {
                            "@context": "https://schema.org",
                            "@type": "Article",
                            headline: entry.title,
                            description: entry.description ?? undefined,
                            url: absoluteUrl(entry.path),
                            mainEntityOfPage: absoluteUrl(entry.path),
                            articleSection: entry.subject ?? undefined,
                            inLanguage: "en",
                            author: { "@type": "Person", name: seo.author },
                            publisher: { "@id": absoluteUrl("/#organization") },
                            ...(entry.subject === "Physics"
                                ? { citation: absoluteUrl(paper.path) }
                                : {}),
                        },
                        breadcrumbJsonLd([
                            { name: "Fluster", path: "/" },
                            { name: "Blog", path: "/blog" },
                            { name: entry.title, path: entry.path },
                        ]),
                    ]}
                />
            )}
            <ConundrumLoader />
            <div className="mx-auto max-w-[min(1080px,90vw)] pt-10">
                <BlogBreadcrumb model={blogModel} relativePath={item.relative_path} />
            </div>
            <ClientConundrumPage
                item={item as unknown as AnyBuilderOutput["files"][number]}
            />
            <div className="mx-auto max-w-[min(1080px,90vw)] pb-16">
                <BlogPostNav model={blogModel} relativePath={item.relative_path} />
            </div>
        </div>
        </BlogShell>
    );
};

ByPagePage.displayName = "ByPagePage";

export default ByPagePage;
