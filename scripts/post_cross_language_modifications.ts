import consola from "consola";
import fs from "fs";
import assert from "node:assert";
import path from "path";

interface Replacer {
    query: string;
    replaceWith: string;
    dontPanicIfExists?: string[];
}

const HEADING_MARKER =
    "// This note has been modified by the build script. All work done here will be lost.";

const flusterRoot = process.env.FLUSTER_IOS_ROOT;

if (!flusterRoot) {
    console.error(`The FLUSTER_IOS_ROOT env variable must be set.`);
    process.exit(1);
}

const replacers: Record<
    string,
    {
        replacers?: Replacer[];
        header?: string;
    }
> = {
    [`${flusterRoot}/packages/webview_utils/src/core/code_gen/typeshare/conundrum.ts`]:
    {
        header: `${HEADING_MARKER}
export type ConundrumInt = number;
export type GridColumnsMap = Map<SizableOption, number>;
export type CL = string;
export type JsonContent = string;
export type DateTime = string | number | Date;`,
        replacers: [
            // {
            //     query: '| { tag: "Int", content: i128 }',
            //     dontPanicIfExists: ['| { tag: "Int", content: number }'],
            //     replaceWith: '| { tag: "Int", content: number }',
            // },
            {
                query: "DashMap<",
                dontPanicIfExists: ["Map<"],
                replaceWith: "Map<",
            },
        ],
    },
    [`${flusterRoot}/packages/webview_utils/src/core/code_gen/typeshare/fluster_core_utilities.ts`]:
    {
        header: `${HEADING_MARKER}
import { type SizableOption, type ConundrumError } from "./conundrum";`,
        replacers: [],
    },
    [`${flusterRoot}/packages/swift/FlusterData/Sources/FlusterData/code_gen/typeshare/FlusterCoreUtilities.swift`]:
    {
        header: `${HEADING_MARKER} 
import ConundrumSwift`,
        replacers: [
            {
                query: "public struct EditorChangeEvent {",
                dontPanicIfExists: ["public struct EditorChangeEvent: Codable {"],
                replaceWith: "public struct EditorChangeEvent: Codable {",
            },
            {
                query: "public enum WebviewFontSize: String, Codable {",
                dontPanicIfExists: [
                    "public enum WebviewFontSize: String, Codable, CaseIterable {",
                ],
                replaceWith:
                    "public enum WebviewFontSize: String, Codable, CaseIterable {",
            },
            // {
            //     query: "public enum CodeEditorTheme: String, Codable, CaseIterable {",
            //     dontPanicIfExists: ["public enum CodeEditorTheme: String, Codable, CaseIterable, Hashable {"],
            //     replaceWith: "public enum CodeEditorTheme: String, Codable, CaseIterable, Hashable {"
            // },
            {
                query: `public enum CodeEditorTheme: String, Codable {`,
                dontPanicIfExists: [
                    `public enum CodeEditorTheme: String, Codable, CaseIterable {`,
                ],
                replaceWith: `public enum CodeEditorTheme: String, Codable, CaseIterable {`,
            },
            {
                query: `public enum CodeEditorKeymap: String, Codable {`,

                dontPanicIfExists: [
                    `public enum CodeEditorKeymap: String, Codable, CaseIterable {`,
                ],
                replaceWith: `public enum CodeEditorKeymap: String, Codable, CaseIterable {`,
            },
            {
                query: `public enum FlusterTheme: String, Codable {`,

                dontPanicIfExists: [
                    `public enum FlusterTheme: String, Codable, CaseIterable {`,
                ],
                replaceWith: `public enum FlusterTheme: String, Codable, CaseIterable {`,
            },
            {
                query: "public enum EquationNumberingStrategy: String, Codable {",
                dontPanicIfExists: [
                    "public enum EquationNumberingStrategy: String, Codable, CaseIterable {",
                ],
                replaceWith:
                    "public enum EquationNumberingStrategy: String, Codable, CaseIterable {",
            },
        ],
    },
};

export const replaceStuff = (replacers: Replacer[], filePath: string) => {
    const fp = filePath;
    consola.info(`Modifying ${fp}`);
    let content = fs.readFileSync(fp, {
        encoding: "utf-8",
    });

    console.log("content: ", content);
    for (const replacer of replacers) {
        const queryExists = content.includes(replacer.query);
        if (
            !queryExists &&
            !replacer.dontPanicIfExists.some((item) => content.includes(item))
        ) {
            assert(
                queryExists,
                `Attempted to modify generated content that doesn't exist: ${replacer.query}`,
            );
        }
        content = content.replaceAll(replacer.query, replacer.replaceWith);
    }

    fs.writeFileSync(fp, content, { encoding: "utf-8" });
};

const writeHeader = (header: string, filePath: string): void => {
    const fp = filePath;
    const content = fs.readFileSync(fp, { encoding: "utf-8" });
    if (content.startsWith(HEADING_MARKER)) {
        console.log("Already applied modifications. Returning...");
        return;
    }

    const new_content = `${header}
${content}`;
    fs.writeFileSync(fp, new_content, { encoding: "utf-8" });
};

if (process.argv.length < 3) {
    for (const fp in replacers) {
        const item = replacers[fp];
        replaceStuff(item.replacers, fp);
        const header = item.header;
        if (header) {
            writeHeader(header, fp);
        }
    }
} else {
    const fp = process.argv[2];
    const item = replacers[fp];
    if (item) {
        replaceStuff(item.replacers, fp);
        const header = item.header;
        if (header) {
            writeHeader(header, fp);
        }
    } else {
        console.error("No replacable item found. Can't replace anything.");
    }
}
