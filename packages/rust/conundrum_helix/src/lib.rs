//! Runs [Helix](https://helix-editor.com) inside the Fluster apps (macOS and iPadOS) as the
//! ConundrumEditor's vim mode.
//!
//! Helix runs in-process on its own thread and tokio runtime. There is no TTY: Helix renders
//! through `helix_tui::backend::EmbeddedBackend`, which hands VT output to the Swift side
//! ([`HelixSessionDelegate::write_output`]); the Swift side feeds it into a Ghostty surface and
//! sends decoded keyboard/mouse input back with [`HelixSession::send_input`].

uniffi::setup_scaffolding!();

mod grammar;
mod input;
mod languages;
mod session;

pub use input::{HelixInput, HelixKey, HelixMouseKind};
pub use session::{HelixError, HelixSession, HelixSessionDelegate, HelixSessionOptions};
