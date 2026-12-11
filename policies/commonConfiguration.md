# 共通設定（CF1〜10）
CF1: MyCodexAgentでtemplate管理、使用技術のみ配置、新規適用、既存確認・差分提案、無断上書き禁止、固有設定可、規程緩和承認、自動既存反映禁止、対象版適合、共有Git・個人除外、構文実適用検証。
CF2: EditorConfig root=true、言語例外同一file、UTF8 BOMなし/CRLF/space4/YAML2/120目安/末尾改行必須/行末空白除去、Markdown意味空白保持、Go tabs LF、Shell LF、Makefile tabs、PS5.1必要時BOM。生成・外部コード整形除外、既存ユーザー/作成者不明indent維持、一括整形無指示禁止、非対応設定formatter補完。
CF3: gitattributes text auto、Git内部LF正規化・作業tree CRLF基本、Shell/Go/Dockerfile等LF、画像音声動画実行圧縮binary、LFS必要時、既存一括正規化・global Git変更無断禁止、Unity固有規程。
CF4: gitignore共通template、OS/IDE個人/生成build/test一時/coverage/依存実体/秘密/.codex/state除外、共有IDE必要時・lockfile言語規程・.env.example・案件AGENTS追跡、追跡解除無断禁止、過広範囲pattern禁止。
CF5: formatter/linter案件別、EditorConfig整合・競合解消、修正対象file限定、危険fix原則禁止、無効化理由/緩和承認、局所警告抑制、既存新規警告区別・新規原則解消、品質gateで検証、設定自動更新禁止、非対応命名review、保存時整形ユーザー判断。
CF6: Java Maven/Gradle/解析/JaCoCo、Kotlin Maven/Gradle/detekt/ktlint/coverage、C/C++ clang-format/clang-tidy/cppcheck/CMake、JS/TS ESLint/Prettier/Jest/Playwright/TS tsconfig、SQL DB別/Flyway、Python pyproject/Ruff/mypy/pytest、C# EditorConfig/MSBuild/Roslyn/test、Rust Cargo/rustfmt/Clippy/coverage、Go module/解析/coverage、HTML validator/Prettier、CSS Stylelint/Prettier、PS PSScriptAnalyzer/Pester、Shell ShellCheck/shfmt/Bats-core、Lua Luacheck/StyLua/Busted/LuaCov。用途固有追加、技術採用規程維持。
CF7: build template技術別、Debug/Release対応時分離、arch/compiler既確定、警告積極、新規自作warnings-as-errors検討、外部警告分離、端末絶対path共有禁止、環境設定分離、wrapper、必要依存のみ、案件作成時版確定、既存無断再編禁止、実build検証。
CF8: test設定案件別、標準検出、単体結合E2E必要時分離、再現command、timeout種別、独立並列、終了code、retry原則無効/合理例外、標準report、計測可能全指標100%閾値、生成外部等合理除外、自作除外明示承認、未達品質gate未達・理由報告・ユーザー判断、閾値無断低下禁止、本番接続設定禁止、test認証分離。OBS実機等既確定検証分担維持。
CF9: IDEユーザー選択、VS Code/VS/IDEA必要時、拡張推奨可/無断導入禁止、global設定無断変更禁止、debug/task必要時共有、個人除外、IDE非依存build原則、固有絶対path共有禁止。
CF10: templates/common, languages, frameworks, stateで管理、複数言語統合、重複共通化、競合無条件上書き禁止、変数解決・未解決配置禁止、適用手順README/Skill、対象tool実検証、CHANGELOG記録。
