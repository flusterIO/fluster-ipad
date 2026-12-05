import { EditorSelection, type Extension } from "@codemirror/state";
import { EditorView } from "@codemirror/view";

/**
 * What a doubled character becomes in math: `**` → `^{}`, `__` → `_{}`.
 */
const mathShorthandCommands: Record<string, string> = {
    "*": "^",
    "_": "_",
};

/**
 * Whether the end of `textBeforeCursor` is inside math: inline `$…$` (one line) or display
 * `$$…$$` (any number of lines). Code fences and inline code aren't math, and `\$` isn't a
 * delimiter. Matches `MathShorthand.isInMath` in the Swift editor (ConundrumEditorCore).
 */
export const isInMath = (textBeforeCursor: string): boolean => {
    const lines = textBeforeCursor.split("\n");
    let inFence = false;
    let inDisplay = false;
    for (let index = 0; index < lines.length; index++) {
        const line = lines[index];
        const isLast = index === lines.length - 1;
        const trimmed = line.replace(/^[ \t]+/, "");
        if (!inDisplay && (trimmed.startsWith("```") || trimmed.startsWith("~~~"))) {
            if (isLast) return false;
            inFence = !inFence;
            continue;
        }
        if (inFence) {
            if (isLast) return false;
            continue;
        }
        let inInline = false;
        let inCode = false;
        let i = 0;
        while (i < line.length) {
            const c = line[i];
            if (c === "\\") {
                i += 2;
                continue;
            }
            if (c === "`" && !inInline && !inDisplay) {
                inCode = !inCode;
            } else if (!inCode && c === "$") {
                if (line[i + 1] === "$" && !inInline) {
                    inDisplay = !inDisplay;
                    i += 2;
                    continue;
                }
                if (!inDisplay) inInline = !inInline;
            }
            i++;
        }
        if (isLast) return !inCode && (inDisplay || inInline);
    }
    return false;
};

/**
 * Math shorthands for the note editor: in `$…$` or `$$…$$`, typing `**` becomes `^{}` and `__`
 * becomes `_{}`, with the cursor between the braces. Outside math, and after a backslash
 * (`\*`, `\_`), the characters are left as typed. Works in every keymap's insert mode.
 */
export const mathShorthand: Extension = EditorView.inputHandler.of((view, from, to, text) => {
    const command = mathShorthandCommands[text];
    if (command === undefined || from !== to || from < 1) return false;
    const state = view.state;
    if (state.sliceDoc(from - 1, from) !== text) return false;
    if (from >= 2 && state.sliceDoc(from - 2, from - 1) === "\\") return false;
    if (!isInMath(state.sliceDoc(0, from - 1))) return false;
    view.dispatch({
        changes: { from: from - 1, to, insert: `${command}{}` },
        selection: EditorSelection.cursor(from - 1 + command.length + 1),
        userEvent: "input.type",
        scrollIntoView: true,
    });
    return true;
});
