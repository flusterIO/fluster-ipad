export PROJECT_NAME := `basename $(PWD)`
export COMMIT := `git rev-parse HEAD`
export BRANCH := `git rev-parse --abbrev-rev HEAD`
export BUILD_DATE := `date -u +"%Y-%m-%d%H:%M:%SZ"`
# Set env variables
export RUST_BACKTRACE := "1"

set dotenv-required
set dotenv-path := ".env.local"
set dotenv-load := true



build_for_mac:
    ./scripts/build/build_for_mac.sh

generate_readmes:
	cd {{justfile_directory()}}/apps/conundrum_dashboard/src-tauri; cargo readme -o ../README.md
	cd {{justfile_directory()}}/packages/rust/conundrum; cargo readme -o README.md
	cd {{justfile_directory()}}/packages/rust/conundrum_macro_traits; cargo readme -o README.md
	cd {{justfile_directory()}}/packages/rust/conundrum_logic; cargo readme -o README.md
	cd {{justfile_directory()}}/packages/rust/conundrum_macros; cargo readme -o README.md
	cd {{justfile_directory()}}/packages/rust/conundrum_workspace; cargo readme -o README.md
	cd {{justfile_directory()}}/packages/rust/conundrum_docgen; cargo readme -o README.md
	cd {{justfile_directory()}}/packages/rust/conundrum; cargo readme -o README.md
	cd {{justfile_directory()}}/packages/rust/conundrum_fs; cargo readme -o README.md
	cd {{justfile_directory()}}/packages/rust/conundrum_db; cargo readme -o README.md
	cd {{justfile_directory()}}/packages/rust/conundrum_lsp; cargo readme -o README.md
	cd {{justfile_directory()}}/packages/rust/conundrum_cli; cargo readme -o README.md
	cd {{justfile_directory()}}/packages/rust/conundrum_swift; cargo readme -o README.md
	cd {{justfile_directory()}}/packages/rust/conundrum_server_rs; cargo readme -o README.md
	cd {{justfile_directory()}}/packages/rust/conundrum_config; cargo readme -o README.md

docgen: generate_readmes
	cargo run --bin conundrum_docgen

compile_website_conundrum:
	cd {{justfile_directory()}}/apps/website; cargo run --bin cdrm compile-directory

build_conundrum_ts: build_conundrum_wasm
	cd {{justfile_directory()}}/packages/rust/conundrum_ts; WIREIT_PARALLEL=1 pnpm build

build_glue_code: build_conundrum_ts
	cd {{justfile_directory()}}/packages/rust/conundrum; pnpm build:ts

clear_conundrum_database:
	rm -rf /Users/bigsexy/Library/Application\ Support/conundrum/data/database

write_javascript_glue:
	./target/debug/fluster_internal_cli write-glue-code

run_when_online:
	zsh {{justfile_directory()}}/scripts/when_online.zsh

format_package_jsons:
	pnpm syncpack fix-mismatches
	pnpm syncpack format

write_database_types:
	cd {{justfile_directory()}}./packages/rust/conundrum_server_rs; cargo nextest run rpc::rspc_router::tests::write_rspc_route_types --no-capture

format_swift:
	swift-format format --configuration={{justfile_directory()}}/.swift-format -ipr {{justfile_directory()}}/apps/fluster
	swift-format format --configuration={{justfile_directory()}}/.swift-format -ipr {{justfile_directory()}}/packages/swift

initialize_db_and_build_server: clear_conundrum_database
	cd {{justfile_directory()}}/packages/rust/conundrum_db; cargo nextest run vector::database::initialize_db::initialize_db::tests::initializes_database --no-capture -v
	cd {{justfile_directory()}}/packages/rust/conundrum_server_rs; cargo build

resolve_swift_packages:
	cd {{justfile_directory()}}/packages/swift/FlusterData; swift package resolve
	cd {{justfile_directory()}}/packages/swift/FlusterMdx; swift package resolve
	cd {{justfile_directory()}}/packages/swift/FlusterSwift; swift package resolve
	cd {{justfile_directory()}}/packages/swift/FlusterAI; swift package resolve
	cd {{justfile_directory()}}/packages/swift/ConundrumEditorSwift; swift package resolve

compile_conundrum_scss:
	cd {{justfile_directory()}}/packages/rust/conundrum; pnpm run build

format: format_package_jsons format_swift

benchmark_conundrum:
	tsx {{justfile_directory()}}/scripts/documentation/verify_benchmark_note.ts
	cd {{justfile_directory()}}/packages/rust/conundrum && cargo criterion --message-format="json" | tsx {{justfile_directory()}}/scripts/documentation/pipe_criterion_message_data_to_persistent_data.ts
	python packages/rust/conundrum/scripts/plot_conundrum_benchmarks.py

build_website:
	cd apps/website; pnpm build

website_dev:
	cd apps/website; pnpm dev

generate_build_output:
	cd {{justfile_directory()}}/apps/fluster; xcodebuild | tee xcodebuild.log | xcpretty

lint:
	cd {{justfile_directory()}}/apps/fluster; swiftlint lint

build_internal_cli:
	cd {{justfile_directory()}}/packages/rust/fluster_internal_cli; cargo build 

build_conundrum_wasm:
	cd {{justfile_directory()}}/packages/rust/wasm/conundrum_wasm; pnpm build

build_fluster_wasm:
	cd {{justfile_directory()}}/packages/rust/wasm/fluster_wasm; pnpm build

gather_component_docs: write_zod_schema_docs write_component_list_note
	tsx {{justfile_directory()}}/scripts/gather_component_docs.ts

generate_documentation_diagrams:
	./node_modules/@mermaid-js/mermaid-cli/src/cli.js -i ./docs/development/dependency_diagram/package_diagram.mmd -o ./docs/development/dependency_diagram/package_diagram_dark.png -t dark -b transparent
	./node_modules/@mermaid-js/mermaid-cli/src/cli.js -i ./docs/development/dependency_diagram/package_diagram.mmd -o ./docs/development/dependency_diagram/package_diagram_light.png -t default 
	./node_modules/@mermaid-js/mermaid-cli/src/cli.js -i ./docs/development/ai_parser_sequence/ai_parser_diagram.mmd -o ./docs/development/ai_parser_sequence/package_diagram_dark.png -t dark -b transparent
	./node_modules/@mermaid-js/mermaid-cli/src/cli.js -i ./docs/development/ai_parser_sequence/ai_parser_diagram.mmd -o ./docs/development/ai_parser_sequence/package_diagram_light.png -t default 
	./node_modules/@mermaid-js/mermaid-cli/src/cli.js -i ./docs/development/rust_parsing_sequence/rust_parsing_sequence.mmd -o ./docs/development/rust_parsing_sequence/rust_parsing_diagram_dark.png -t dark -b transparent
	./node_modules/@mermaid-js/mermaid-cli/src/cli.js -i ./docs/development/rust_parsing_sequence/rust_parsing_sequence.mmd -o ./docs/development/rust_parsing_sequence/rust_parsing_diagram_light.png -t default 

write_component_list_note:
	tsx {{justfile_directory()}}/scripts/documentation/write_embeddable_component_list_note.ts

write_zod_schema_docs: 
	tsx {{justfile_directory()}}/scripts/documentation/write_zod_schema_to_markdown.ts


write_in_content_docs_by_id: write_zod_schema_docs gather_component_docs write_zod_schema_docs
	tsx {{justfile_directory()}}/scripts/documentation/write_content_by_in_content_doc_id.ts

generate_docs: write_in_content_docs_by_id write_zod_schema_docs generate_documentation_diagrams gather_component_docs write_component_list_note


## Deprecated, now that component docs are being gathered by typescript, I think?
generate_component_docs_paths: build_internal_cli generate_documentation_diagrams 

generate_initial_note_paths: build_internal_cli gather_component_docs
	tsx {{justfile_directory()}}/scripts/generate_initial_note_paths.ts

generate_initial_note_data: generate_initial_note_paths write_in_content_docs_by_id write_zod_schema_docs
	./target/debug/fluster_internal_cli parse-initial-notes

write_typescript_types:
	typeshare {{justfile_directory()}}/packages/rust/conundrum --lang=typescript --output-folder={{justfile_directory()}}/packages/rust/conundrum_ts/src/code_gen/typeshare
	typeshare {{justfile_directory()}}/packages/rust/conundrum_server_rs --lang=typescript --output-folder={{justfile_directory()}}/packages/rust/conundrum_ts/src/code_gen/typeshare_server
	typeshare {{justfile_directory()}}/packages/rust/conundrum_db --lang=typescript --output-folder={{justfile_directory()}}/packages/rust/conundrum_ts/src/code_gen/typeshare_db

build_cross_language_schemas: generate_initial_note_data write_typescript_types
	$FLAT_BUFFER_PATH -o ./packages/swift/FlusterData/Sources/FlusterData/code_gen/flat_buffer/ ./flatbuffers_schemas/v1_flat_buffer_schema.fbs --swift
	$FLAT_BUFFER_PATH -o ./packages/rust/fluster_core_utilities/src/code_gen/flat_buffer/ ./flatbuffers_schemas/v1_flat_buffer_schema.fbs --rust
	$FLAT_BUFFER_PATH -o ./packages/webview_utils/src/core/code_gen/flat_buffer/ ./flatbuffers_schemas/v1_flat_buffer_schema.fbs --ts
	$FLAT_BUFFER_PATH -o ./packages/generated/desktop_bindings/src/flat_buffer/ ./flatbuffers_schemas/v1_flat_buffer_schema.fbs --ts
	typeshare {{justfile_directory()}}/packages/rust/fluster_core_utilities --lang=typescript --output-folder={{justfile_directory()}}/packages/webview_utils/src/core/code_gen/typeshare
	typeshare {{justfile_directory()}}/packages/rust/fluster_core_utilities --lang=swift --output-folder={{justfile_directory()}}/packages/swift/FlusterData/Sources/FlusterData/code_gen/typeshare
	typeshare {{justfile_directory()}}/packages/rust/conundrum/src/output/html/glue/glue_code_rust/cdrm_web_events.rs --lang=swift --swift-prefix=CDRM --output-folder={{justfile_directory()}}/packages/swift/FlusterData/Sources/FlusterData/code_gen/typeshare_conundrum
	typeshare {{justfile_directory()}}/packages/rust/conundrum --lang=typescript --output-folder={{justfile_directory()}}/packages/webview_utils/src/core/code_gen/typeshare
	typeshare {{justfile_directory()}}/packages/rust/conundrum --lang=typescript --output-folder={{justfile_directory()}}/packages/rust/wasm/fluster_wasm/src_typescript/core/code_gen/typeshare


build_conundrum_rust: build_conundrum_ts
	cargo build -p conundrum_lang

run_post_cross_language_mods:
	tsx {{justfile_directory()}}/scripts/post_cross_language_modifications.ts

build_conundrum_swift: build_conundrum_ts
	cd {{justfile_directory()}}/packages/rust/conundrum_swift; cargo swift package -y --xcframework-name Conundrum 
	cp -r {{justfile_directory()}}/packages/rust/conundrum_swift/extra_swift/ {{justfile_directory()}}/packages/rust/conundrum_swift/ConundrumSwift/Sources/ConundrumSwift/
	tsx {{justfile_directory()}}/scripts/post_cross_language_modifications.ts

build_desktop_fs:
	cd {{justfile_directory()}}/packages/rust/fluster_desktop_fs; cargo swift package -y --xcframework-name FlusterDT

build_fluster_bibliography:
	cd {{justfile_directory()}}/packages/rust/fluster_bibliography; cargo swift package -y --xcframework-name FlusterBib

gather_rustdoc_markdown:
	cargo doc-md -p conundrum_lang --no-deps -o {{justfile_directory()}}/docs/generated/rustdoc/conundrum

clear_macos_database:
	trash "/Users/bigsexy/Library/Containers/com.fluster.flusterdesktop/Data/Library/Application Support/default.store"

build_fluster_lezer:
	cd {{justfile_directory()}}/packages/typescript/lezer; pnpm build

build_cross_language_all: build_cross_language_schemas 
	tsx {{justfile_directory()}}/scripts/post_cross_language_modifications.ts

generate_initial_launch_data: generate_initial_note_paths generate_component_docs_paths generate_initial_note_data write_in_content_docs_by_id

build_ipad_simulator:
	cd {{justfile_directory()}}/apps/fluster; xcodebuild -destination "platform=iOS Simulator,name=iPad Pro 13-inch M5 26.1" -scheme Fluster build

launch_ipad_simulator: build_ipad_simulator
	cd {{justfile_directory()}}/apps/fluster; xcrun simctl launch "iPad Pro 13-inch M5 26.1" iglooDevelopment.Fluster 

build_all_rust: build_cross_language_all
	cargo build

build_fluster_core_rust_utilities: build_cross_language_all
	cd {{justfile_directory()}}/packages/rust/fluster_core_utilities; cargo build


transpile_component_glue_web:
	tsc -p {{justfile_directory()}}/packages/rust/conundrum/tsconfig.json


# Add `build_fluster_wasm` back to the end in here once the fucking internet isnt stopping the build
build_webview_utils: build_glue_code build_conundrum_ts build_cross_language_all build_fluster_lezer gather_component_docs
	pnpm run -C packages/webview_utils build:ts

build_dictionary_webview: build_cross_language_all build_webview_utils
	pnpm run -C packages/webviews/dictionary_webview build

build_dictionary_webview_mac: build_cross_language_all build_webview_utils
	pnpm run -C packages/webviews/dictionary_webview build:mac

build_dictionary_webview_ipad: build_cross_language_all build_webview_utils
	pnpm run -C packages/webviews/dictionary_webview build:ipad

build_note_detail_webview: build_cross_language_all build_webview_utils
	pnpm run -C packages/webviews/note_detail_webview build

build_note_detail_webview_ipad: build_cross_language_all build_webview_utils
	pnpm run -C packages/webviews/note_detail_webview build:ipad

build_note_detail_webview_mac: build_cross_language_all build_webview_utils
	pnpm run -C packages/webviews/note_detail_webview build:mac

build_standalone_mdx_preview_webview_ipad: build_webview_utils
	pnpm run -C packages/webviews/standalone_mdx_preview build:ipad

build_standalone_mdx_preview_webview_mac: build_webview_utils
	pnpm run -C packages/webviews/standalone_mdx_preview build:mac

build_standalone_mdx_editor_webview: build_webview_utils
	pnpm run -C packages/webviews/standalone_mdx_editor build

build_splitview_mdx_editor: build_webview_utils 
	cd {{justfile_directory()}}/packages/webviews/splitview_mdx_editor; pnpm build

build_splitview_mdx_editor_mac: build_webview_utils 
	cd {{justfile_directory()}}/packages/webviews/splitview_mdx_editor; pnpm build:mac
build_splitview_mdx_editor_ipad: build_webview_utils 
	cd {{justfile_directory()}}/packages/webviews/splitview_mdx_editor; pnpm build:ipad

build_bibtex_editor_webview: build_webview_utils
	pnpm run -C packages/webviews/bibtex_editor_webview build

build_bibtex_editor_webview_ipad: build_webview_utils
	pnpm run -C packages/webviews/bibtex_editor_webview build:ipad

build_bibtex_editor_webview_mac: build_webview_utils
	pnpm run -C packages/webviews/bibtex_editor_webview build:mac

build_fluster_language_lezer:
	./node_modules/@lezer/generator/src/lezer-generator.cjs ./packages/typescript/lezer/src/fluster/fluster_math.grammar -o ./packages/typescript/lezer/src/fluster/fluster_math_parser.js

build_all_webviews: build_cross_language_all build_webview_utils build_splitview_mdx_editor build_bibtex_editor_webview build_note_detail_webview build_dictionary_webview

pre_ipad_build: generate_initial_launch_data write_zod_schema_docs build_conundrum_swift build_cross_language_all  build_fluster_bibliography generate_initial_note_paths build_splitview_mdx_editor_ipad build_bibtex_editor_webview_ipad build_note_detail_webview_ipad build_dictionary_webview_ipad

generate_shiki_themes:
	tsx scripts/write_bundled_themes.ts

pre_desktop_build: generate_shiki_themes write_zod_schema_docs generate_initial_launch_data build_conundrum_swift build_cross_language_all build_fluster_bibliography generate_initial_note_paths build_fluster_core_rust_utilities build_webview_utils build_splitview_mdx_editor_mac build_standalone_mdx_preview_webview_mac build_bibtex_editor_webview_mac build_dictionary_webview_mac build_note_detail_webview_mac

test_rust: build_cross_language_schemas
	cargo nextest run --no-capture
