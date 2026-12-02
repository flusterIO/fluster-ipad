; Highlights for Conundrum. Capture names follow Helix's scopes
; (https://docs.helix-editor.com/themes.html#syntax-highlighting).

; Headings ---------------------------------------------------------------------

(heading (atx_h1_marker)) @markup.heading.1
(heading (atx_h2_marker)) @markup.heading.2
(heading (atx_h3_marker)) @markup.heading.3
(heading (atx_h4_marker)) @markup.heading.4
(heading (atx_h5_marker)) @markup.heading.5
(heading (atx_h6_marker)) @markup.heading.6

[
  (atx_h1_marker)
  (atx_h2_marker)
  (atx_h3_marker)
  (atx_h4_marker)
  (atx_h5_marker)
  (atx_h6_marker)
] @markup.heading.marker

(id_attribute) @label

; Blocks -----------------------------------------------------------------------

(block_quote) @markup.quote
(block_quote_marker) @punctuation.special

(list_marker) @markup.list.unnumbered
(ordered_list_marker) @markup.list.numbered
(task_checked) @markup.list.checked
(task_unchecked) @markup.list.unchecked

(thematic_break) @punctuation.special
(section_rule) @markup.heading

(comment) @comment
(docs_command) @keyword.directive
(front_matter) @comment.block

(footnote_label) @markup.link.label

(table_row "|" @punctuation.delimiter)
(table_delimiter_row) @punctuation.special

(fenced_code_block (fence_delimiter) @punctuation.bracket)
(code_language) @label
(code_meta) @attribute
(code_content) @markup.raw.block

(math_block (math_delimiter) @punctuation.bracket)
(math_content) @markup.raw.block

; Inline -----------------------------------------------------------------------

(strong_emphasis_italic) @markup.bold
(strong_emphasis) @markup.bold
(emphasis) @markup.italic
(strikethrough) @markup.strikethrough

(code_span) @markup.raw.inline
(code_span (code_span_delimiter) @punctuation.bracket)
(code_span_language) @label

(inline_math) @markup.raw.inline
(display_math) @markup.raw.inline

(link (link_text) @markup.link.text)
(link_destination) @markup.link.url
(note_destination) @markup.link.label
(id_destination) @markup.link.label

(footnote_reference) @markup.link.label
(citation) @markup.link.label
(tag) @label
(emoji) @string.special.symbol
(escape) @constant.character.escape

; Components -------------------------------------------------------------------

(tag_name) @tag
(end_tag) @tag
(start_tag ">" @tag)
(self_closing_tag "/>" @tag)
(property_name) @attribute
(property "=" @operator)
(string) @string
(expression "{" @punctuation.bracket "}" @punctuation.bracket)
