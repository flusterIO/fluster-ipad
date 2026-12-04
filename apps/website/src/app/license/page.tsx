import React, { type ReactNode } from "react";
import { getCdrmFile } from "#/features/cdrm/cdrm_data";
import { ClientConundrumPage } from "../blog/by_path/[[...slug]]/client_cdrm";
import { type AnyBuilderOutput } from "../../../../../packages/rust/conundrum_ts/dist/src/types/general";
import Footer from "#/features/footer";
import { buildMetadata } from "#/core/seo/site";

export const metadata = buildMetadata({
    title: "License",
    description: "Licensing for Fluster and Conundrum.",
    path: "/license",
});


const LicensePage = (): ReactNode => {
    const item = getCdrmFile("legal/wct_license.md");
    return (
        <div className="w-full h-fit min-h-screen">
            <ClientConundrumPage
                item={item as unknown as AnyBuilderOutput["files"][number]}
            />
            <Footer />
        </div>
    );
};

LicensePage.displayName = "LicensePage";

export default LicensePage;
