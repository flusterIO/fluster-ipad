// Generates snippets/bibtex.json for the Helix "vim mode" editor from the same BibLaTeX
// definitions the CodeMirror bibliography editor uses
// (packages/typescript/lezer/src/bibtex/snippets/biblatex.ts), so both editors stay in sync.
//
// Mirrors the CodeMirror defaults: `snippetRecs: true`, `autoCursor: true`,
// `suppressComments: false`, `smartSuggest: true` (entries outside an entry, fields inside one).
//
// Usage (from the repo root): node packages/rust/conundrum_helix/scripts/generate_bibtex_snippets.mjs

import { readFileSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const source = join(here, "../../../typescript/lezer/src/bibtex/snippets/biblatex.ts");
const output = join(here, "../snippets/bibtex.json");

// The definitions are plain data; evaluate them with a stand-in for `sections`.
const ts = readFileSync(source, "utf8")
  .replace(/^import .*$/gm, "")
  .replace(/^export const /gm, "const ");
const sections = new Proxy({}, { get: (_, name) => ({ name: String(name) }) });
const { biblatexEntries, biblatexFields } = new Function(
  "sections",
  `${ts}\nreturn { biblatexEntries, biblatexFields };`,
)(sections);

// LSP snippet syntax: escape `\`, `$` and `}` inside placeholder text.
const escapePlaceholder = (text) => text.replace(/[\\$}]/g, (c) => `\\${c}`);

const entrySnippet = (entry) => {
  let tabstop = 1;
  const field = (name) => `\n\t${name} = {\${${++tabstop}:${escapePlaceholder(name)}}}`;
  const recommended = entry.fields.recommended.map(field).join(",");
  const optional = entry.fields.optional.map(field).join(",");
  return {
    label: `@${entry.name}`,
    detail: entry.description,
    body:
      `@${entry.name}{\${1:citationkey},` +
      `\n\t% Recommended Fields:${recommended},` +
      `\n\n\t% Optional Fields:${optional}` +
      `\n}$0`,
    // Only at the start of a line, i.e. outside an entry.
    context: "^\\s*(?P<replace>@[A-Za-z]*)$",
  };
};

const fieldSnippet = (field) => ({
  label: field.name,
  detail: field.description,
  body: `${field.name} = {\${1:${escapePlaceholder(field.name)}}}\${2:,}\n$0`,
  // Only on an indented line with nothing but the partial field name, i.e. inside an entry.
  context: "^\\s+(?P<replace>[A-Za-z]+)$",
});

const snippets = [...biblatexEntries.map(entrySnippet), ...biblatexFields.map(fieldSnippet)];
writeFileSync(output, JSON.stringify(snippets, null, 2) + "\n");
console.log(`Wrote ${snippets.length} snippets to ${output}`);
