# 言語別テンプレート台帳

この台帳は `languages/` の16規程と `templates/languages/` の追跡ファイルを照合するためのものです。テンプレートは必要なファイルだけを案件へ適用します。ファイルの存在は、対象案件への適用やツール実行の検証済みを意味しません。

テンプレート内の `@...@` は、案件・依存関係・対象ツール版を確定した後に解決します。外部ツールの版をこのリポジトリで検証できていない項目は、適用前に公式資料と対象環境で確認してください。

## 言語別の提供物と検証範囲

| 言語 | 提供テンプレート | 想定する主な適用検証 | 今回の検証状況 |
| --- | --- | --- | --- |
| C | [CMakeLists.txt](c/CMakeLists.txt), [CMakePresets.json](c/CMakePresets.json), [CTestPresets.md](c/CTestPresets.md), [gitignore.fragment](c/gitignore.fragment) | CMake configure/build、CTest、対象compilerの警告検査 | 実コンパイル未実施 |
| C++ | [.clang-format](cpp/.clang-format), [.clang-tidy](cpp/.clang-tidy), [CMakeLists.txt](cpp/CMakeLists.txt), [CMakePresets.json](cpp/CMakePresets.json), [CTestPresets.md](cpp/CTestPresets.md), [gitignore.fragment](cpp/gitignore.fragment), [vcpkg.json](cpp/vcpkg.json) | MSVC x64 configure/build、CTest、clang-format、clang-tidy、vcpkg manifest解決 | 実適用・コンパイル未実施 |
| C# | [Directory.Build.props](cSharp/Directory.Build.props), [Directory.Build.targets](cSharp/Directory.Build.targets), [editorconfig.fragment](cSharp/editorconfig.fragment), [gitignore.fragment](cSharp/gitignore.fragment), [global.json](cSharp/global.json) | .NET SDKでrestore/build/test、対象テスト基盤でCoverlet line/branch/methodを確認 | 実適用未実施。Coverlet版は未解決変数 |
| CSS | [.stylelintrc.json](css/.stylelintrc.json), [package.json](css/package.json) | npm ci、Stylelint、Prettier check | 実適用未実施 |
| Go | [.golangci.yml](go/.golangci.yml), [coverage.ps1](go/coverage.ps1), [gitignore.fragment](go/gitignore.fragment), [go.env.example](go/go.env.example) | `GOTOOLCHAIN=local`でgo test、go vet／選定linter、gofmt、statement coverage | Go toolchain未導入のため未実施 |
| HTML | [.htmlvalidate.json](html/.htmlvalidate.json), [package.json](html/package.json) | npm ci、html-validate、Prettier check | 実適用未実施 |
| Java | [build.gradle.kts](java/build.gradle.kts), [pom.xml](java/pom.xml), [gradle.properties](java/gradle.properties), [Checkstyle設定](java/config/checkstyle/checkstyle.xml), [gitignore.fragment](java/gitignore.fragment) | 対象JDKでMaven/Gradle build/test、Checkstyle、SpotBugs/PMD、JaCoCo line/branch/method/instruction | 実適用未実施。各版変数は案件で解決 |
| JavaScript | [.prettierrc.json](javaScript/.prettierrc.json), [eslint.config.mjs](javaScript/eslint.config.mjs), [jest.config.cjs](javaScript/jest.config.cjs), [package.json](javaScript/package.json), [gitignore.fragment](javaScript/gitignore.fragment) | 対象Node/npmでnpm ci、ESLint、Jest coverage、Prettier check | 実依存適用・テスト未実施 |
| Kotlin | [build.gradle.kts](kotlin/build.gradle.kts), [pom.xml](kotlin/pom.xml), [detekt.yml](kotlin/detekt.yml), [editorconfig.fragment](kotlin/editorconfig.fragment), [gradle.properties](kotlin/gradle.properties), [gitignore.fragment](kotlin/gitignore.fragment) | MavenまたはGradleでcompile/test、detekt、ktlint、JaCoCo line/branch/method/instruction | POM XML構文のみ。Maven/Gradle消費者試験未実施 |
| Lua | [.luacheckrc](lua/.luacheckrc), [stylua.toml](lua/stylua.toml), [gitignore.fragment](lua/gitignore.fragment) | 対象Lua/host版で構文・Luacheck・StyLua・Busted・LuaCov | 実適用未実施。Busted/LuaCov設定・sampleは未作成 |
| PowerShell | [PSScriptAnalyzerSettings.psd1](powerShell/PSScriptAnalyzerSettings.psd1), [editorconfig.fragment](powerShell/editorconfig.fragment), [gitignore.fragment](powerShell/gitignore.fragment) | PowerShell 7でPester、PSScriptAnalyzer、全命令/行/メソッドcoverage | 隔離sampleはPester 6.3.0で3/3成功、5/5命令・行、1/1メソッド。PSScriptAnalyzer 1.25.0 warning/error 0 |
| Python | [pyproject.toml](python/pyproject.toml), [gitignore.fragment](python/gitignore.fragment) | 専用venv、pytest/branch coverage、Ruff、mypy。製品source範囲へ合わせて設定を統合 | CPython/PyYAML構文ツール検証のみ。pytest/coverage/Ruff/mypyによるsample適用未実施 |
| Rust | [coverage.ps1](rust/coverage.ps1), [rustfmt.toml](rust/rustfmt.toml), [gitignore.fragment](rust/gitignore.fragment) | Stable toolchain、cargo test、Clippy、rustfmt、cargo-llvm-cov line/region/function | Rust toolchain未導入のため未実施。Cargo manifest/sample未作成 |
| Shell Script | [.shellcheckrc](shellScript/.shellcheckrc), [editorconfig.fragment](shellScript/editorconfig.fragment) | 対象BashでShellCheck、shfmt、Bats-coreと必要なshellcheck/format試験 | Bash/ShellCheck/shfmt/Bats未確認。専用test sample未作成 |
| SQL | [flyway.conf](sql/flyway.conf) | 採用DB・Flyway版に対するvalidate、dry-run等の安全な非本番確認 | DB接続を要する検証未実施 |
| TypeScript | [eslint.config.mjs](typeScript/eslint.config.mjs), [jest.config.cjs](typeScript/jest.config.cjs), [package.json](typeScript/package.json), [tsconfig.json](typeScript/tsconfig.json), [gitignore.fragment](typeScript/gitignore.fragment) | 対象Node/npmでnpm ci、tsc、ESLint、Jestのline/branch/function/statement coverage、Prettier check | 実依存適用・ビルド・テスト未実施 |

## 実行した言語sample

[`docs/verification/samples/languages/powerShell/`](../../docs/verification/samples/languages/powerShell/README.md) は、PowerShell言語設定を隔離して試す小規模検証fixtureです。テンプレートのPSScriptAnalyzer設定をコピーして適用し、Pesterで正常・空・空白・null境界を試験します。結果は上記台帳に限定して記録し、他言語やframeworkの合格に流用しません。

## 未完了の補完・適用試験

- Kotlin Maven構成は追加しましたが、Maven実行環境がないためMavenのモデル解決、compile、test、JaCoCo実計測は未確認です。Kotlin Maven pluginの`extensions`構成は[公式Kotlin Mavenガイド](https://kotlinlang.org/docs/maven-configure-project.html)に基づきます。
- RustのCargo manifest/Clippy設定、LuaのBusted/LuaCov sample、ShellのBats sample、C/C++/C#/Java/Kotlin/JS/TS/Pythonの隔離test sampleと適用試験を整備する必要があります。
- 全ツール版は案件ごとに選択する仕様です。この台帳は検証済みの全対象版一覧ではなく、本リポジトリのローカル環境で試せなかった対象は未検証としています。
