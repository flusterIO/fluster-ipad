/**
 * Conundrum's plots are drawn by plotly.js. Its `plot` glue script uses `window.Plotly` when it's
 * set, and otherwise calls `window.cdrmLoadPlotly`, which loads the copy bundled with Fluster so
 * plots work offline. (Standalone HTML exports load plotly.js from a CDN instead.)
 *
 * The bundle is large, so it's only loaded the first time a note has a plot.
 */
declare global {
    interface Window {
        Plotly?: unknown;
        cdrmLoadPlotly?: () => Promise<unknown>;
    }
}

let loading: Promise<unknown> | null = null;

export const attachPlotlyLoader = () => {
    window.cdrmLoadPlotly = () => {
        loading ??= import("plotly.js/dist/plotly.min.js").then((m: { default?: unknown }) => {
            const plotly = m.default ?? m;
            window.Plotly = plotly;
            return plotly;
        });
        return loading;
    };
};
