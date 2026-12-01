//! Input events sent from Swift (already decoded from Ghostty's VT input by ConundrumEditor's
//! `TerminalInputDecoder`), converted to the crossterm events Helix consumes.

use crossterm::event::{
    Event, KeyCode, KeyEvent, KeyEventKind, KeyEventState, KeyModifiers, MouseButton, MouseEvent,
    MouseEventKind,
};

/// Modifier bits: 1 = shift, 2 = alt/option, 4 = control, 8 = command/super.
const SHIFT: u8 = 1;
const ALT: u8 = 2;
const CONTROL: u8 = 4;
const SUPER: u8 = 8;

#[derive(Debug, Clone, uniffi::Enum)]
pub enum HelixKey {
    /// One grapheme of typed text. Multi-scalar graphemes are sent as consecutive key presses.
    Character { value: String },
    Enter,
    Tab,
    Backspace,
    Escape,
    Delete,
    Insert,
    Up,
    Down,
    Left,
    Right,
    Home,
    End,
    PageUp,
    PageDown,
    Function { number: u8 },
}

#[derive(Debug, Clone, Copy, uniffi::Enum)]
pub enum HelixMouseKind {
    Press,
    Release,
    Drag,
    ScrollUp,
    ScrollDown,
}

#[derive(Debug, Clone, uniffi::Enum)]
pub enum HelixInput {
    Key { key: HelixKey, modifiers: u8 },
    /// A bracketed paste.
    Paste { text: String },
    /// `column`/`row` are zero-based cells. `button`: 0 primary, 1 middle, 2 secondary.
    Mouse { kind: HelixMouseKind, button: u8, column: u16, row: u16, modifiers: u8 },
    Focus { gained: bool },
}

fn modifiers(bits: u8) -> KeyModifiers {
    let mut modifiers = KeyModifiers::NONE;
    if bits & SHIFT != 0 {
        modifiers |= KeyModifiers::SHIFT;
    }
    if bits & ALT != 0 {
        modifiers |= KeyModifiers::ALT;
    }
    if bits & CONTROL != 0 {
        modifiers |= KeyModifiers::CONTROL;
    }
    if bits & SUPER != 0 {
        modifiers |= KeyModifiers::SUPER;
    }
    modifiers
}

fn key_event(code: KeyCode, modifiers: KeyModifiers) -> Event {
    Event::Key(KeyEvent {
        code,
        modifiers,
        kind: KeyEventKind::Press,
        state: KeyEventState::NONE,
    })
}

pub(crate) fn to_crossterm(input: HelixInput) -> Vec<Event> {
    match input {
        HelixInput::Key { key, modifiers: bits } => {
            let modifiers = modifiers(bits);
            let code = match key {
                HelixKey::Character { value } => {
                    return value
                        .chars()
                        .map(|c| key_event(KeyCode::Char(c), modifiers))
                        .collect();
                }
                HelixKey::Enter => KeyCode::Enter,
                HelixKey::Tab => KeyCode::Tab,
                HelixKey::Backspace => KeyCode::Backspace,
                HelixKey::Escape => KeyCode::Esc,
                HelixKey::Delete => KeyCode::Delete,
                HelixKey::Insert => KeyCode::Insert,
                HelixKey::Up => KeyCode::Up,
                HelixKey::Down => KeyCode::Down,
                HelixKey::Left => KeyCode::Left,
                HelixKey::Right => KeyCode::Right,
                HelixKey::Home => KeyCode::Home,
                HelixKey::End => KeyCode::End,
                HelixKey::PageUp => KeyCode::PageUp,
                HelixKey::PageDown => KeyCode::PageDown,
                HelixKey::Function { number } => KeyCode::F(number),
            };
            vec![key_event(code, modifiers)]
        }
        HelixInput::Paste { text } => vec![Event::Paste(text)],
        HelixInput::Mouse { kind, button, column, row, modifiers: bits } => {
            let button = match button {
                0 => MouseButton::Left,
                1 => MouseButton::Middle,
                _ => MouseButton::Right,
            };
            let kind = match kind {
                HelixMouseKind::Press => MouseEventKind::Down(button),
                HelixMouseKind::Release => MouseEventKind::Up(button),
                HelixMouseKind::Drag => MouseEventKind::Drag(button),
                HelixMouseKind::ScrollUp => MouseEventKind::ScrollUp,
                HelixMouseKind::ScrollDown => MouseEventKind::ScrollDown,
            };
            vec![Event::Mouse(MouseEvent { kind, column, row, modifiers: modifiers(bits) })]
        }
        HelixInput::Focus { gained } => {
            vec![if gained { Event::FocusGained } else { Event::FocusLost }]
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn converts_keys() {
        let events = to_crossterm(HelixInput::Key {
            key: HelixKey::Character { value: "w".into() },
            modifiers: CONTROL,
        });
        assert_eq!(events, vec![key_event(KeyCode::Char('w'), KeyModifiers::CONTROL)]);
        let events = to_crossterm(HelixInput::Key { key: HelixKey::Escape, modifiers: 0 });
        assert_eq!(events, vec![key_event(KeyCode::Esc, KeyModifiers::NONE)]);
    }
}
