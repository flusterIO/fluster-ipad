//! Compiles the tree-sitter grammars that are linked into the library (iOS can't load grammar
//! dylibs at runtime, so Helix's usual `runtime/grammars/*.so` approach is replaced by
//! `helix_loader::grammar::register_static_grammar`).

fn main() {
    let bibtex = std::path::Path::new("grammars/bibtex/src");
    println!("cargo:rerun-if-changed={}", bibtex.display());
    cc::Build::new()
        .include(bibtex)
        .file(bibtex.join("parser.c"))
        .flag_if_supported("-std=c11")
        .flag_if_supported("-Wno-unused-parameter")
        .flag_if_supported("-Wno-unused-but-set-variable")
        .flag_if_supported("-Wno-trigraphs")
        .warnings(false)
        .compile("tree-sitter-bibtex");
}
