//! Tree-sitter grammars compiled into the library by build.rs.

use std::ffi::c_void;
use std::ptr::NonNull;
use std::sync::Once;

use tree_house::tree_sitter::Grammar;

extern "C" {
    fn tree_sitter_bibtex() -> *const c_void;
    #[cfg(has_conundrum_grammar)]
    fn tree_sitter_conundrum() -> *const c_void;
}

/// Registers every compiled-in grammar with Helix's loader. Safe to call repeatedly.
pub(crate) fn register_static_grammars() {
    static ONCE: Once = Once::new();
    ONCE.call_once(|| {
        // SAFETY: these are the language functions of the grammars compiled by build.rs; each
        // returns a pointer to a static `TSLanguage`.
        unsafe {
            register("bibtex", tree_sitter_bibtex());
            #[cfg(has_conundrum_grammar)]
            register("conundrum", tree_sitter_conundrum());
        }
    });
}

/// Whether the Conundrum grammar was compiled in.
pub(crate) const HAS_CONUNDRUM_GRAMMAR: bool = cfg!(has_conundrum_grammar);

/// # Safety
/// `language` must be null or point to a static `TSLanguage`.
unsafe fn register(name: &str, language: *const c_void) {
    if let Some(language) = NonNull::new(language as *mut c_void) {
        // SAFETY: `Grammar` is `#[repr(transparent)]` over a non-null `TSLanguage` pointer
        // (tree-house-bindings), which is exactly what we have here.
        let grammar = unsafe { std::mem::transmute::<NonNull<c_void>, Grammar>(language) };
        helix_loader::grammar::register_static_grammar(name, grammar);
    }
}
