import React, { type ReactNode } from "react";
import { getCdrmFile } from "#/features/cdrm/cdrm_data";
import { buttonVariants } from "../../core/shad/ui/button";
import Link from "next/link";
import { buildMetadata } from "#/core/seo/site";

export const metadata = buildMetadata({
    title: "Terms of Service",
    description: "Terms of service for Fluster.",
    path: "/tos",
});


const TermsOfServicePage = (): ReactNode => {
    const tos = getCdrmFile("legal/terms_of_service.cdrm");
    return (
        <div className="w-full h-fit min-h-screen flex flex-col justify-center items-center">
            <div
                className="@container/mdx @container/cdrm max-w-[1080px] mx-auto py-8 h-fit w-full px-6"
                dangerouslySetInnerHTML={{ __html: tos?.html ?? "" }}
            />
            <div className="w-full flex flex-row justify-end items-center max-w-[1080px] mx-auto">
                <Link href="/" className={buttonVariants()}>
                    Back to Fluster
                </Link>
            </div>
        </div>
    );
};

TermsOfServicePage.displayName = "TermsOfServicePage";

export default TermsOfServicePage;
