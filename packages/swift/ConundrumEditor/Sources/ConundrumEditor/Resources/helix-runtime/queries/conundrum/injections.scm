; Fenced code: ```python
(fenced_code_block
  (code_language) @injection.language
  (code_content) @injection.content)

; Math
((math_content) @injection.content
  (#set! injection.language "latex"))

((inline_math) @injection.content
  (#set! injection.language "latex"))

((display_math) @injection.content
  (#set! injection.language "latex"))

; YAML front matter
((front_matter) @injection.content
  (#set! injection.language "yaml"))
