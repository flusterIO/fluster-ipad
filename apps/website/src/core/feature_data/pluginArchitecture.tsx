import { TechIconLink } from "./featureAssets/communityTechIcons/techIconLink";
import clsx from "clsx";
import { type FeaturedContainerPropsRequired } from "#/features/landing_page/sections/feature_section/types";

export const techIconClasses = "max-w-[20%] h-auto";

export const pluginArchitectureFeature: FeaturedContainerPropsRequired = {
    title: (
        <div>
            All about the <span className="italic font-serif">vibes...</span>
        </div>
    ),
    label: "Built to be built upon",
    desc: () => {
        return (
            <span>
                Conundrum is shipping an extensible set of starter applications, built
                to be built by you. With a shared data architecture that stays on your
                machine, you're free to choose an application that suites you best.{" "}
                <br />
                If one doesn't exist,{" "}
                <span className="italic font-serif">build it</span>.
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
