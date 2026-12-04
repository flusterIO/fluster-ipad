import type { ReactNode } from "react";
import type { Metadata } from "next";
import "../../core/styles/docs.scss";
import "@conundrum/ts/ui/blog.css";

export const metadata: Metadata = {
    description: "The blog powered by Conundrum, about Conundrum.",
};

// Each page renders the blog's shell itself: the sidebar marks the page's subject or post,
// and layouts don't receive search parameters.
export default function Layout({ children }: { children: ReactNode }): ReactNode {
    return children;
}
