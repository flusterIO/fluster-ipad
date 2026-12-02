/**
 * YouTube refuses to play embeds that arrive without an HTTP Referer (error 153), and the app
 * webviews load notes from `app://`, which never sends one. So inside the apps each YouTube
 * player is replaced by the video's thumbnail, linking to the video; the webviews open clicked
 * links in the browser or the YouTube app. Anywhere served over http(s), such as the website,
 * the normal embedded player is left alone.
 */
const youtubeEmbedRegex =
    /^https:\/\/(?:www\.)?(?:youtube-nocookie\.com|youtube\.com)\/embed\/([A-Za-z0-9_-]{11})(?:[?#]|$)/;

export interface YoutubeLink {
    videoId: string;
    watchUrl: string;
    thumbnailUrl: string;
}

/** The watch and thumbnail urls for a YouTube embed url, or null for any other url. */
export const youtubeLinkFromEmbedUrl = (src: string): YoutubeLink | null => {
    const match = youtubeEmbedRegex.exec(src);
    if (!match) {
        return null;
    }
    const videoId = match[1];
    const watch = new URL("https://www.youtube.com/watch");
    watch.searchParams.set("v", videoId);
    const start = new URL(src).searchParams.get("start");
    if (start && /^\d+$/.test(start)) {
        watch.searchParams.set("t", `${start}s`);
    }
    return {
        videoId,
        watchUrl: watch.toString(),
        thumbnailUrl: `https://i.ytimg.com/vi/${videoId}/hqdefault.jpg`,
    };
};

const playIcon =
    '<svg viewBox="0 0 68 48" width="68" height="48" aria-hidden="true"><path d="M66.52 7.74c-.78-2.93-2.49-5.41-5.42-6.19C55.79.13 34 0 34 0S12.21.13 6.9 1.55c-2.93.78-4.63 3.26-5.42 6.19C.06 13.05 0 24 0 24s.06 10.95 1.48 16.26c.78 2.93 2.49 5.41 5.42 6.19C12.21 47.87 34 48 34 48s21.79-.13 27.1-1.55c2.93-.78 4.64-3.26 5.42-6.19C67.94 34.95 68 24 68 24s-.06-10.95-1.48-16.26z" fill="#f00"/><path d="M45 24 27 14v20" fill="#fff"/></svg>';

const replaceIframe = (iframe: HTMLIFrameElement): void => {
    const link = youtubeLinkFromEmbedUrl(iframe.getAttribute("src") ?? "");
    if (!link) {
        return;
    }
    const anchor = document.createElement("a");
    anchor.href = link.watchUrl;
    anchor.title = "Watch on YouTube";
    anchor.className = iframe.className;
    anchor.setAttribute("aria-label", iframe.title || "Watch on YouTube");
    anchor.dataset.youtubeVideoId = link.videoId;
    Object.assign(anchor.style, {
        position: "relative",
        display: "flex",
        alignItems: "center",
        justifyContent: "center",
        aspectRatio: "16 / 9",
        backgroundColor: "#000",
        backgroundImage: `url("${link.thumbnailUrl}")`,
        backgroundSize: "cover",
        backgroundPosition: "center",
        borderRadius: "inherit",
        cursor: "pointer",
    } satisfies Partial<CSSStyleDeclaration>);
    anchor.innerHTML = playIcon;
    iframe.replaceWith(anchor);
};

const replaceIframesIn = (node: Node): void => {
    if (node instanceof HTMLIFrameElement) {
        replaceIframe(node);
    } else if (node instanceof Element) {
        node.querySelectorAll("iframe").forEach(replaceIframe);
    }
};

/** Replaces YouTube players with links to the video, when running inside the apps. */
export const replaceYoutubeEmbedsInApp = (): void => {
    if (typeof window === "undefined" || window.location.protocol !== "app:") {
        return;
    }
    replaceIframesIn(document.documentElement);
    new MutationObserver((records) => {
        for (const record of records) {
            record.addedNodes.forEach(replaceIframesIn);
        }
    }).observe(document.documentElement, { childList: true, subtree: true });
};
