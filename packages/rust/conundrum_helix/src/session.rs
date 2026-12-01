//! One embedded Helix editor: its own thread, tokio runtime and `Application`.

use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU32, AtomicU64, Ordering};
use std::sync::{Arc, Mutex, Once};
use std::thread::JoinHandle;
use std::time::Duration;

use anyhow::{anyhow, Context as _};
use futures_util::StreamExt;
use helix_core::{Position, Rope};
use helix_term::application::Application;
use helix_term::args::Args;
use helix_term::config::Config;
use helix_tui::backend::{EmbeddedBackend, EmbeddedTerminal};
use helix_view::clipboard::{set_embedded_clipboard, EmbeddedClipboard};
use helix_view::events::DocumentDidChange;
use helix_view::DocumentId;
use tokio::sync::mpsc;
use tokio_stream::wrappers::UnboundedReceiverStream;

use crate::input::{to_crossterm, HelixInput};
use crate::{grammar, languages};

#[derive(Debug, thiserror::Error, uniffi::Error)]
pub enum HelixError {
    #[error("{message}")]
    Startup { message: String },
}

#[derive(Debug, Clone, uniffi::Record)]
pub struct HelixSessionOptions {
    /// The document's initial text.
    pub text: String,
    /// File extension that selects the language, e.g. `bib`.
    pub file_extension: String,
    /// Directory holding Helix's runtime files (`queries/`, `themes/`).
    pub runtime_directory: String,
    /// Writable directory for the session's document file and Helix's config/log paths.
    pub state_directory: String,
    /// The contents of a Helix `config.toml` (`theme`, `[editor]`, `[keys]`).
    pub config_toml: String,
    pub columns: u16,
    pub rows: u16,
}

/// Implemented in Swift. Called from Helix's thread.
#[uniffi::export(with_foreign)]
pub trait HelixSessionDelegate: Send + Sync {
    /// VT output for the terminal surface.
    fn write_output(&self, bytes: Vec<u8>);
    /// The complete text of the document, after every change.
    fn text_did_change(&self, text: String);
    fn clipboard_contents(&self) -> Option<String>;
    fn set_clipboard_contents(&self, text: String);
    /// Helix quit (`:q`, or after `stop()`).
    fn session_did_exit(&self);
}

struct Terminal {
    delegate: Arc<dyn HelixSessionDelegate>,
    /// `columns << 16 | rows`
    size: AtomicU32,
}

impl Terminal {
    fn set_size(&self, columns: u16, rows: u16) {
        self.size
            .store((u32::from(columns) << 16) | u32::from(rows), Ordering::Relaxed);
    }
}

impl EmbeddedTerminal for Terminal {
    fn write(&self, bytes: &[u8]) {
        self.delegate.write_output(bytes.to_vec());
    }

    fn size(&self) -> (u16, u16) {
        let size = self.size.load(Ordering::Relaxed);
        ((size >> 16) as u16, (size & 0xFFFF) as u16)
    }
}

struct Clipboard(Arc<dyn HelixSessionDelegate>);

impl EmbeddedClipboard for Clipboard {
    fn get_contents(&self) -> Option<String> {
        self.0.clipboard_contents()
    }

    fn set_contents(&self, content: &str) {
        self.0.set_clipboard_contents(content.to_owned());
    }
}

#[derive(uniffi::Object)]
pub struct HelixSession {
    input: mpsc::UnboundedSender<crossterm::event::Event>,
    runtime: tokio::runtime::Handle,
    terminal: Arc<Terminal>,
    document: DocumentId,
    thread: Mutex<Option<JoinHandle<()>>>,
}

#[uniffi::export]
impl HelixSession {
    /// Starts Helix on its own thread with `options.text` loaded. Returns once the editor is ready.
    #[uniffi::constructor]
    pub fn start(
        options: HelixSessionOptions,
        delegate: Arc<dyn HelixSessionDelegate>,
    ) -> Result<Arc<Self>, HelixError> {
        start(options, delegate)
            .map(Arc::new)
            .map_err(|err| HelixError::Startup { message: format!("{err:#}") })
    }

    pub fn send_input(&self, events: Vec<HelixInput>) {
        for event in events.into_iter().flat_map(to_crossterm) {
            let _ = self.input.send(event);
        }
    }

    pub fn resize(&self, columns: u16, rows: u16) {
        if columns == 0 || rows == 0 {
            return;
        }
        self.terminal.set_size(columns, rows);
        let _ = self.input.send(crossterm::event::Event::Resize(columns, rows));
    }

    /// Replaces the document's text (as one undoable change) when it differs.
    pub fn set_text(&self, text: String) {
        let document = self.document;
        self.runtime.spawn(helix_term::job::dispatch(move |editor, _compositor| {
            let focus = editor.tree.focus;
            let view = editor.tree.get_mut(focus);
            if view.doc != document {
                return;
            }
            let Some(doc) = editor.documents.get_mut(&document) else {
                return;
            };
            let new_text = Rope::from(text.as_str());
            if *doc.text() == new_text {
                return;
            }
            let transaction = helix_core::diff::compare_ropes(doc.text(), &new_text);
            doc.apply(&transaction, view.id);
            doc.append_changes_to_history(view);
        }));
    }

    /// Closes the editor. `session_did_exit` is called once it has shut down.
    pub fn stop(&self) {
        self.runtime.spawn(helix_term::job::dispatch(|editor, _compositor| {
            let views: Vec<_> = editor.tree.views().map(|(view, _)| view.id).collect();
            for view in views {
                editor.close(view);
            }
        }));
    }
}

impl Drop for HelixSession {
    fn drop(&mut self) {
        self.stop();
        // Don't join: the caller may be the main thread. The Helix thread exits on its own.
        drop(self.thread.lock().ok().and_then(|mut thread| thread.take()));
    }
}

/// Process-wide setup, done once: runtime/config/log locations, compiled-in grammars, snippets.
fn prepare_process(options: &HelixSessionOptions) -> anyhow::Result<()> {
    static ONCE: Once = Once::new();
    ONCE.call_once(|| {
        // Must happen before Helix first reads its runtime directories.
        std::env::set_var("HELIX_RUNTIME", &options.runtime_directory);
        let state = Path::new(&options.state_directory);
        helix_loader::initialize_config_file(Some(state.join("config.toml")));
        helix_loader::initialize_log_file(Some(state.join("helix.log")));
        grammar::register_static_grammars();
    });
    languages::register_snippets()
}

fn start(
    options: HelixSessionOptions,
    delegate: Arc<dyn HelixSessionDelegate>,
) -> anyhow::Result<HelixSession> {
    prepare_process(&options)?;
    set_embedded_clipboard(Some(Arc::new(Clipboard(delegate.clone()))));

    // Helix edits a file; give every session its own.
    static NEXT_DOCUMENT: AtomicU64 = AtomicU64::new(0);
    let state = PathBuf::from(&options.state_directory);
    std::fs::create_dir_all(&state)
        .with_context(|| format!("couldn't create {}", state.display()))?;
    let document_path = state.join(format!(
        "document-{}-{}.{}",
        std::process::id(),
        NEXT_DOCUMENT.fetch_add(1, Ordering::Relaxed),
        options.file_extension
    ));
    std::fs::write(&document_path, &options.text)
        .with_context(|| format!("couldn't write {}", document_path.display()))?;

    let terminal = Arc::new(Terminal {
        delegate,
        size: AtomicU32::new(0),
    });
    terminal.set_size(options.columns.max(1), options.rows.max(1));

    let (input_tx, input_rx) = mpsc::unbounded_channel();
    let (ready_tx, ready_rx) =
        std::sync::mpsc::channel::<anyhow::Result<(tokio::runtime::Handle, DocumentId)>>();

    let thread_terminal = terminal.clone();
    let config_toml = options.config_toml;
    let thread = std::thread::Builder::new()
        .name("helix".into())
        .spawn(move || {
            let runtime = match tokio::runtime::Builder::new_multi_thread()
                .worker_threads(2)
                .thread_name("helix-worker")
                .enable_all()
                .build()
            {
                Ok(runtime) => runtime,
                Err(err) => {
                    let _ = ready_tx.send(Err(err.into()));
                    return;
                }
            };
            let handle = runtime.handle().clone();
            let started = runtime.block_on(run(
                thread_terminal.clone(),
                document_path.clone(),
                config_toml,
                input_rx,
                ready_tx,
                handle,
            ));
            runtime.shutdown_timeout(Duration::from_millis(500));
            let _ = std::fs::remove_file(&document_path);
            if started {
                thread_terminal.delegate.session_did_exit();
            }
        })
        .context("couldn't start the Helix thread")?;

    let (runtime, document) = ready_rx
        .recv()
        .map_err(|_| anyhow!("Helix stopped during startup"))??;

    Ok(HelixSession {
        input: input_tx,
        runtime,
        terminal,
        document,
        thread: Mutex::new(Some(thread)),
    })
}

/// Runs Helix until it quits. Returns whether it started.
async fn run(
    terminal: Arc<Terminal>,
    document_path: PathBuf,
    config_toml: String,
    input: mpsc::UnboundedReceiver<crossterm::event::Event>,
    ready: std::sync::mpsc::Sender<anyhow::Result<(tokio::runtime::Handle, DocumentId)>>,
    handle: tokio::runtime::Handle,
) -> bool {
    let (mut app, document) = match create_application(&terminal, &document_path, &config_toml) {
        Ok(started) => started,
        Err(err) => {
            let _ = ready.send(Err(err));
            return false;
        }
    };

    let delegate = terminal.delegate.clone();
    helix_event::register_hook!(move |event: &mut DocumentDidChange<'_>| {
        if !event.ghost_transaction && event.doc.id() == document {
            delegate.text_did_change(event.doc.text().to_string());
        }
        Ok(())
    });

    let _ = ready.send(Ok((handle, document)));

    let mut events =
        UnboundedReceiverStream::new(input).map(Ok::<crossterm::event::Event, std::io::Error>);
    if let Err(err) = app.run(&mut events).await {
        log::error!("Helix exited with an error: {err:#}");
    }
    true
}

fn create_application(
    terminal: &Arc<Terminal>,
    document_path: &Path,
    config_toml: &str,
) -> anyhow::Result<(Application, DocumentId)> {
    let config = Config::load(
        Ok(config_toml.to_owned()),
        Ok(languages::REQUIRED_CONFIG_TOML.to_owned()),
    )
    .map_err(|err| anyhow!("invalid Helix config: {err}"))?;

    let languages: helix_core::syntax::config::Configuration =
        toml::from_str(languages::LANGUAGES_TOML).context("invalid language config")?;
    let loader = helix_core::syntax::Loader::new(languages)
        .map_err(|err| anyhow!("couldn't load languages: {err:?}"))?;

    let backend = EmbeddedBackend::new(terminal.clone(), &config.editor);
    let mut args = Args::default();
    args.files
        .insert(document_path.to_path_buf(), vec![Position::default()]);

    let app = Application::new_with_backend(args, config, loader, backend)
        .context("couldn't start Helix")?;
    let document = app
        .editor
        .documents()
        .find(|doc| doc.path().is_some())
        .map(|doc| doc.id())
        .context("Helix didn't open the document")?;
    Ok((app, document))
}
