import Link from "next/link";
import { TechIconLink } from "./featureAssets/communityTechIcons/techIconLink";
import clsx from "clsx";
import { type FeaturedContainerPropsRequired } from "#/features/landing_page/sections/feature_section/types";
import Image from "next/image";

export const techIconClasses = "max-w-[20%] h-auto";

export const pluginArchitectureFeature: FeaturedContainerPropsRequired = {
    title: (
        <>
            <Image
                src="/assets/logo/conundrum/conundrum_mid_light.svg"
                width={200}
                height={220}
                alt="Conundrum Logo"
                className="inline ml-1"
            />
        </>
    ),
    label: "For those that expect more",
    desc: () => {
        return (
            <span>
                Fluster is powered by Conundrum, a Rust powered superset of markdown
                with a syntax designed after mdx.
                <br />
                Conundrum features a very intentional context per token that is
                unrivaled by other formats, making this the ideal language for the AI
                era.
            </span>
        );
    },
    component: ({ shouldShow }) => {
        return (
            <div
                className={
                    "w-full flex flex-row flex-wrap justify-center items-center max-w-[400px] gap-2 md:gap-4"
                }
            >
                <TechIconLink
                    show={shouldShow}
                    index={1}
                    className={clsx(
                        techIconClasses,
                        "bg-background [&_svg]:fill-white rounded-lg",
                    )}
                    icon="rust"
                />
                <TechIconLink
                    show={shouldShow}
                    index={2}
                    className={techIconClasses}
                    icon="ts"
                />
                <TechIconLink
                    show={shouldShow}
                    index={3}
                    className={techIconClasses}
                    icon="react"
                />
                <TechIconLink
                    show={shouldShow}
                    index={4}
                    className={clsx(techIconClasses, "fill-foreground stroke-foreground")}
                    icon="shad"
                />
                <TechIconLink
                    show={shouldShow}
                    index={5}
                    className={techIconClasses}
                    icon="scss"
                />
                <TechIconLink
                    show={shouldShow}
                    index={6}
                    className={techIconClasses}
                    icon="tailwind"
                />
                <TechIconLink
                    show={shouldShow}
                    index={7}
                    className={techIconClasses}
                    icon="redux"
                />
            </div>
        );
    },
};
