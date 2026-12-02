import { markdownContentToDocumentationPair } from "./markdown_content_to_documentation_pair";
import path from "path";
import { globSync } from "glob";
import fs from "fs";
import {
    type InContentDocumentationId,
    type InContentDocumentationFormat,
} from "../../packages/webview_utils/src/core/code_gen/typeshare/conundrum";
import { execFile } from "child_process";
import { conundrumRoot, flusterRoot } from "./repo_roots";

// The docs are written in this repo and embedded by the Conundrum crate, in its own repository.
const root = flusterRoot;
const inputDir = path.resolve(root, "docs/in_content_docs");
const outputDir = path.resolve(
    conundrumRoot,
    "packages/rust/conundrum/src/embedded/in_content_docs/",
);

const componentOutDir = path.resolve(
    conundrumRoot,
    "packages/rust/conundrum/src/embedded/component_docs/"
)

for (const dir of [outputDir, componentOutDir]) {
    fs.mkdirSync(dir, { recursive: true });
}

const formatText = async (
    inputPath: string,
    outputPath: string,
): Promise<string> => {
    const root = process.env.FLUSTER_IOS_ROOT;
    if (!root) {
        console.error(
            "Cannot continue without the FLUSTER_IOS_ROOT environment variable set to  the root of your monorepo's workspace.",
        );
        return;
    }
    const cliPath = path.join(root, "target", "debug", "fluster_internal_cli");

    return new Promise((resolve, reject) => {
        execFile(
            cliPath,
            ["parse-conundrum", inputPath, outputPath],
            (err, stdout, stderr) => {
                if (err?.message) {
                    reject(err as Error);
                    return;
                }
                if (stderr) {
                    console.error(stderr);
                }
                resolve(stdout);
            },
        );
    });
};

export const inContentDocumentationIdToFileName = (
    id: InContentDocumentationId,
    format: InContentDocumentationFormat,
) => {
    return `${id}-${format}.mdx`;
};

export const writeContentToDocumentationId = (
    /**
     * The path relative to the monorepo root where the *input* documentation is contained.
     */
    inputPath: string,
) => {

    const inputFileName = path.basename(inputPath);


    const inputComponentDir = path.resolve(__dirname, "../../docs/in_content_docs/components/")
    const outDir = inputPath.includes(inputComponentDir) ? componentOutDir : outputDir;
    if (!fs.existsSync(inputPath)) {
        console.error(`Cannot continue... the ${inputFileName} file doesn't exist`);
        process.exit(1);
    }
    const fileContent = fs.readFileSync(inputPath, { encoding: "utf-8" });
    const group = markdownContentToDocumentationPair(fileContent);
    const shortOutputPath = path.resolve(
        outDir,
        inputFileName.replace(".mdx", "-short.mdx"),
    );
    const longOutputPath = path.resolve(
        outDir,
        inputFileName.replace(".mdx", "-full.mdx"),
    );

    console.log("longOutputPath: ", longOutputPath)

    fs.writeFileSync(shortOutputPath, group.short, { encoding: "utf-8" });
    // formatText(shortOutputPath, shortOutputPath).catch((err: unknown) => { // No more formatting docs ahead of time. This might break a LOT.
    //     console.error("Error: ", err);
    // });
    console.log(`Wrote documentation from ${inputPath} to ${shortOutputPath}.`);
    fs.writeFileSync(longOutputPath, group.full, { encoding: "utf-8" });
    // formatText(longOutputPath, longOutputPath).catch((err: unknown) => {
    //     console.error("Error: ", err);
    // });
    console.log(`Wrote documentation from ${inputPath} to ${longOutputPath}.`);
};

const getInputFiles = () => {
    // const d = fs.readdirSync(inputDir, { recursive: false });
    const d = globSync(`${inputDir}/**`, {
        nodir: true,
        absolute: true,
    });
    return d;
};

const files = getInputFiles();

files.forEach((d) => {
    writeContentToDocumentationId(d);
});
