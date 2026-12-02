#!/usr/bin/env python3
"""Generates snippets/conundrum_math.json: the LaTeX snippets offered inside Conundrum math.

Run from anywhere: python3 packages/rust/conundrum_helix/scripts/generate_math_snippets.py

Triggers match the webview (CodeMirror) editor's math completions
(packages/webview_utils/src/features/editor/code_editor/data/snippets/math_snippets.ts): typing
the bare command name (`frac`, `alpha`, `pmatrix`) offers the snippet, and a leading backslash
(`\\frac`) works too. Either way the whole typed word is replaced.

Bodies are written as plain LaTeX with LSP-style tabstops (`$1`, `${1:default}`, `$0`); `body()`
escapes the backslashes for Helix's snippet syntax.
"""

import json
from pathlib import Path

OUTPUT = Path(__file__).resolve().parent.parent / "snippets" / "conundrum_math.json"

# Offered only inside math, after an optional backslash plus letters at the cursor.
CONTEXT = r"(?P<replace>\\?[A-Za-z]*)$"
INSIDE = ["math_block", "inline_math", "display_math"]


def body(latex: str) -> str:
    """Escapes literal backslashes for the snippet syntax. Tabstops use `$`, which LaTeX here
    never needs literally."""
    return latex.replace("\\", "\\\\")


def snippet(label: str, detail: str, latex: str) -> dict:
    return {
        "label": label,
        "detail": detail,
        "body": body(latex),
        "context": CONTEXT,
        "inside": INSIDE,
    }


def symbol(name: str, detail: str) -> dict:
    return snippet(f"\\{name}", detail, f"\\{name}$0")


snippets = []

# 1. Greek letters
for name in ["alpha", "beta", "gamma", "delta", "epsilon", "zeta", "eta", "theta", "iota",
             "kappa", "lambda", "mu", "nu", "xi", "omicron", "pi", "rho", "sigma", "tau",
             "upsilon", "phi", "chi", "psi", "omega"]:
    snippets.append(symbol(name, "Greek lower"))
for name in ["Gamma", "Delta", "Theta", "Lambda", "Xi", "Pi", "Sigma", "Upsilon", "Phi", "Psi",
             "Omega"]:
    snippets.append(symbol(name, "Greek upper"))
for name in ["varepsilon", "varphi", "varrho", "vartheta", "varsigma"]:
    snippets.append(symbol(name, "Greek variation"))

# 2. Fonts
for name, detail, default in [
    ("mathbb", "Blackboard bold (R, Z, C)", "${1:R}"),
    ("mathcal", "Calligraphic", "$1"),
    ("mathfrak", "Fraktur", "$1"),
    ("mathbf", "Bold face", "$1"),
    ("mathrm", "Roman / upright", "$1"),
    ("mathsf", "Sans serif", "$1"),
    ("mathtt", "Typewriter", "$1"),
    ("text", "Text", "$1"),
]:
    snippets.append(snippet(f"\\{name}", detail, f"\\{name}{{{default}}}$0"))

# 3. Operations, relations and symbols
for name, detail in [
    ("cdot", "Dot product"), ("times", "Cross product"), ("div", "Division"),
    ("pm", "Plus-minus"), ("mp", "Minus-plus"), ("leq", "Less than or equal"),
    ("geq", "Greater than or equal"), ("neq", "Not equal"), ("approx", "Approximately"),
    ("equiv", "Equivalent"), ("propto", "Proportional to"), ("sim", "Similar"),
    ("ll", "Much less than"), ("gg", "Much greater than"), ("in", "Element of"),
    ("subset", "Subset"), ("supset", "Superset"), ("cup", "Union"), ("cap", "Intersection"),
    ("forall", "For all"), ("exists", "Exists"), ("nabla", "Del / gradient"),
    ("partial", "Partial derivative"), ("infty", "Infinity"),
    ("hbar", "Reduced Planck constant"), ("ell", "Cursive l"), ("Im", "Imaginary part"),
    ("Re", "Real part"), ("oplus", "Direct sum (also Earth)"), ("odot", "Hadamard product (also Sun)"),
]:
    snippets.append(symbol(name, detail))

# 4. Accents
for name, detail in [
    ("vec", "Vector"), ("hat", "Unit vector / operator"), ("bar", "Bar / mean"),
    ("dot", "Time derivative"), ("ddot", "Second time derivative"), ("tilde", "Tilde"),
    ("overline", "Overline"),
]:
    snippets.append(snippet(f"\\{name}", detail, f"\\{name}{{$1}}$0"))

# 5. Structures
snippets += [
    snippet("\\frac", "Fraction", r"\frac{${1:num}}{${2:den}}$0"),
    snippet("\\dfrac", "Display-style fraction", r"\dfrac{${1:num}}{${2:den}}$0"),
    snippet("\\dv", "Derivative", r"\frac{d ${1:f}}{d ${2:x}}$0"),
    snippet("\\pdv", "Partial derivative", r"\frac{\partial ${1:f}}{\partial ${2:x}}$0"),
    snippet("\\sqrt", "Square root", r"\sqrt{$1}$0"),
    snippet("\\sum", "Summation", r"\sum_{${1:i=0}}^{${2:n}} $0"),
    snippet("\\prod", "Product", r"\prod_{${1:i=0}}^{${2:n}} $0"),
    snippet("\\int", "Definite integral", r"\int_{${1:a}}^{${2:b}} $3 \,d${4:x}$0"),
    snippet("\\oint", "Contour integral", r"\oint_{${1:C}} $2 \,d${3:s}$0"),
    snippet("\\lim", "Limit", r"\lim_{${1:x} \to ${2:0}} $0"),
    snippet("\\underbrace", "Underbrace", r"\underbrace{$1}_{${2:label}}$0"),
    snippet("\\binom", "Binomial", r"\binom{${1:n}}{${2:k}}$0"),
]

# 6. Environments and sized delimiters. Environment labels have no backslash, as in the webview.
for env, detail in [("matrix", "Matrix"), ("pmatrix", "( Matrix )"), ("bmatrix", "[ Matrix ]"),
                    ("vmatrix", "| Determinant |")]:
    snippets.append(snippet(env, detail, f"\\begin{{{env}}}\n\t$1\n\\end{{{env}}}$0"))
snippets += [
    snippet("cases", "Piecewise",
            "\\begin{cases}\n\t$1 & \\text{if } $2 \\\\\n\t$3 & \\text{otherwise}\n\\end{cases}$0"),
    # `aligned` rather than `align`: it also works in inline math.
    snippet("align", "Aligned equations",
            "\\begin{aligned}\n\t$1 &= $2 \\\\\n\t$3 &= $4\n\\end{aligned}$0"),
    snippet("\\left(", "Auto-sizing ( )", r"\left( $1 \right)$0"),
    snippet("\\left[", "Auto-sizing [ ]", r"\left[ $1 \right]$0"),
    snippet("\\left{", "Auto-sizing { }", r"\left\{ $1 \right\}$0"),
]

labels = [s["label"] for s in snippets]
duplicates = {label for label in labels if labels.count(label) > 1}
assert not duplicates, f"duplicate labels: {duplicates}"

OUTPUT.write_text(json.dumps(snippets, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
print(f"wrote {len(snippets)} snippets to {OUTPUT}")
