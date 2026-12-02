/**
 * External scanner for tree-sitter-conundrum.
 *
 *  - `_bol`: a zero-width token at the start of every non-blank line. Block constructs (headings,
 *    lists, quotes, tables, fences, math blocks, …) are only valid after it, which is how the
 *    grammar knows a `#` or `-` starts a line rather than sitting in the middle of a sentence.
 *    It's not emitted before a component's closing tag (`</Card>`), so the tag closes the
 *    component instead of starting a new block.
 *  - `front_matter`: a `---` … `---` block, only valid at the very start of the document.
 *  - `code_span_content`: the text between a code span's backticks, minus a trailing `{:lang}`
 *    that sits directly before the closing backtick. Not produced when the span has no closing
 *    backtick on the line, so a stray backtick stays plain text.
 *
 * The scanner keeps no state.
 */

#include "tree_sitter/parser.h"

#include <stdbool.h>

enum TokenType {
  BOL,
  FRONT_MATTER,
  ERROR_SENTINEL,
  CODE_SPAN_CONTENT,
};

void *tree_sitter_conundrum_external_scanner_create(void) { return NULL; }
void tree_sitter_conundrum_external_scanner_destroy(void *payload) { (void)payload; }
unsigned tree_sitter_conundrum_external_scanner_serialize(void *payload, char *buffer) {
  (void)payload;
  (void)buffer;
  return 0;
}
void tree_sitter_conundrum_external_scanner_deserialize(void *payload, const char *buffer,
                                                        unsigned length) {
  (void)payload;
  (void)buffer;
  (void)length;
}

static bool is_newline(int32_t c) { return c == '\n' || c == '\r'; }
static bool is_space(int32_t c) { return c == ' ' || c == '\t'; }

/// Consumes `---` plus trailing spaces and checks that the line ends there.
static bool consume_delimiter_line(TSLexer *lexer) {
  for (int i = 0; i < 3; i++) {
    if (lexer->lookahead != '-') return false;
    lexer->advance(lexer, false);
  }
  while (is_space(lexer->lookahead)) lexer->advance(lexer, false);
  return is_newline(lexer->lookahead) || lexer->eof(lexer);
}

static void consume_line_ending(TSLexer *lexer) {
  if (lexer->lookahead == '\r') lexer->advance(lexer, false);
  if (lexer->lookahead == '\n') lexer->advance(lexer, false);
}

/// `---\n … \n---`. Leaves the token end after the closing `---` (and its trailing spaces).
static bool scan_front_matter(TSLexer *lexer) {
  if (!consume_delimiter_line(lexer) || lexer->eof(lexer)) return false;
  consume_line_ending(lexer);
  while (!lexer->eof(lexer)) {
    // At the start of a line: is it the closing delimiter?
    if (lexer->lookahead == '-') {
      if (consume_delimiter_line(lexer)) {
        lexer->mark_end(lexer);
        return true;
      }
    }
    while (!is_newline(lexer->lookahead) && !lexer->eof(lexer)) lexer->advance(lexer, false);
    consume_line_ending(lexer);
  }
  return false;
}

static bool is_language_char(int32_t c) {
  return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_' ||
         c == '+' || c == '#' || c == '.' || c == '-';
}

/// Scans up to the closing backtick. The token ends before a final `{:lang}` when one is directly
/// followed by the backtick, otherwise at the backtick. Fails when the token would be empty or the
/// span isn't closed on this line.
static bool scan_code_span_content(TSLexer *lexer) {
  bool has_content = false;
  for (;;) {
    int32_t c = lexer->lookahead;
    if (c == '`') return has_content;
    if (lexer->eof(lexer) || is_newline(c)) return false;

    if (c == '{') {
      // Possibly the language. Leave the token end before `{` until we know.
      lexer->advance(lexer, false);
      if (lexer->lookahead == ':') {
        lexer->advance(lexer, false);
        bool has_name = false;
        while (is_language_char(lexer->lookahead)) {
          lexer->advance(lexer, false);
          has_name = true;
        }
        if (has_name && lexer->lookahead == '}') {
          lexer->advance(lexer, false);
          if (lexer->lookahead == '`') return has_content;
        }
      }
      // It was content after all; whatever stopped us is examined on the next iteration.
      lexer->mark_end(lexer);
      has_content = true;
      continue;
    }

    lexer->advance(lexer, false);
    lexer->mark_end(lexer);
    has_content = true;
  }
}

bool tree_sitter_conundrum_external_scanner_scan(void *payload, TSLexer *lexer,
                                                 const bool *valid_symbols) {
  (void)payload;

  // During error recovery every symbol is valid; don't produce anything then.
  if (valid_symbols[ERROR_SENTINEL]) return false;

  if (valid_symbols[CODE_SPAN_CONTENT]) {
    lexer->mark_end(lexer);
    if (scan_code_span_content(lexer)) {
      lexer->result_symbol = CODE_SPAN_CONTENT;
      return true;
    }
    return false;
  }

  if (lexer->get_column(lexer) != 0) return false;
  if (lexer->eof(lexer) || is_newline(lexer->lookahead)) return false;

  // Zero-width unless front matter extends it.
  lexer->mark_end(lexer);

  if (valid_symbols[FRONT_MATTER] && lexer->lookahead == '-') {
    if (scan_front_matter(lexer)) {
      lexer->result_symbol = FRONT_MATTER;
      return true;
    }
    // Not front matter; fall back to `_bol` (still zero-width at the marked position).
    if (valid_symbols[BOL]) {
      lexer->result_symbol = BOL;
      return true;
    }
    return false;
  }

  if (!valid_symbols[BOL]) return false;

  // `</Name>` at the start of a line closes a component; don't open a block before it.
  if (lexer->lookahead == '<') {
    lexer->advance(lexer, false);
    if (lexer->lookahead == '/') {
      lexer->advance(lexer, false);
      if (lexer->lookahead >= 'A' && lexer->lookahead <= 'Z') return false;
    }
  }

  lexer->result_symbol = BOL;
  return true;
}
