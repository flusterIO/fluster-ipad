//! Compiles the tree-sitter grammars that are linked into the library (iOS can't load grammar
//! dylibs at runtime, so Helix's usual `runtime/grammars/*.so` approach is replaced by
//! `helix_loader::grammar::register_static_grammar`).
//!
//! - `grammars/bibtex`: tree-sitter-bibtex at the revision Helix 25.07 pins.
//! - `grammars/conundrum`: synced from the conundrum repo's `packages/rust/tree_sitter_conundrum`
//!   by `scripts/helix/sync_conundrum_grammar.sh`. Optional: without it `.cdrm` files are plain text.

use std::path::Path;

fn compile(name: &str, src: &Path) {
    println!("cargo:rerun-if-changed={}", src.display());
    let mut build = cc::Build::new();
    build
        .include(src)
        .file(src.join("parser.c"))
        .flag_if_supported("-std=c11")
        .flag_if_supported("-Wno-unused-parameter")
        .flag_if_supported("-Wno-unused-but-set-variable")
        .flag_if_supported("-Wno-trigraphs")
        .warnings(false);
    let scanner = src.join("scanner.c");
    if scanner.exists() {
        build.file(scanner);
    }
    build.compile(&format!("tree-sitter-{name}"));
}

fn main() {
    println!("cargo:rustc-check-cfg=cfg(has_conundrum_grammar)");

    compile("bibtex", Path::new("grammars/bibtex/src"));

    let conundrum = Path::new("grammars/conundrum/src");
    println!("cargo:rerun-if-changed={}", conundrum.display());
    if conundrum.join("parser.c").exists() {
        compile("conundrum", conundrum);
        println!("cargo:rustc-cfg=has_conundrum_grammar");
    }
}
