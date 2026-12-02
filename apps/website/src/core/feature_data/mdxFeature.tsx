"use client";
import splitViewImg from "../../../public/assets/blog/screenshots/splitview.png";
import { type FeaturedContainerPropsRequired } from "#/features/landing_page/sections/feature_section/types";
import Image from "next/image";
import { buttonVariants } from "../shad/ui/button";
import { staticContent } from "../static_content";

export const mdxFeature: FeaturedContainerPropsRequired = {
    label: (
        <>
            Write in{" "}
            <Image
                src="/assets/logo/conundrum/conundrum_mid_light.svg"
                width={200}
                height={200}
                alt="Conundrum Logo"
                className="inline ml-1"
            />
        </>
    ),
    title: "Markdown... Xtended",
    displayContainerClasses: "max-h-fit",
    /* expandDisplay: true, */
    desc: () => {
        return (
            <div className={"w-full h-fit flex flex-col gap-4 md:gap-6"}>
                <div>
                    <span className={"text-[#1da5e5] font-semibold"}> Conundrum </span>{" "}
                    takes all the simplicity of markdown, and extends it to meet the needs
                    of academics, students and more advanced note-takers.
                </div>
                <div>
                    Scared of the learning curve? Don't be. Documentation is embedded
                    directly into the compiler, available right in your note.
                </div>
            </div>
        );
    },
    component: () => {
        return (
            <Image
                src="/assets/images/mockups/ipad/mockups/ghostty_editor_ipad.png"
                alt="Fluster mdx & code editor split view"
                width={640}
                height={400}
                className={
                    "max-[600px]:pt-[8rem] min-[600px]:w-auto min-[600px]:max-w-full min-[600px]:h-auto w-full h-auto object-contain"
                }
            />
        );
    },
};
