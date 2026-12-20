# 言語別テンプレート台帳

この台帳は `languages/` の16規程と `templates/languages/` の追跡ファイルを照合します。テンプレートは必要なファイルだけを案件へ適用します。テンプレート内の `@...@` は案件・依存関係・対象ツール版を確定した後に解決します。

## 言語別の提供物と今回のCI結果

以下の件数はCI Run `50519803093` の対象候補 `5b5b22693d6ed923d1e0b6df2f0890ce47ffe382` に登録された言語別テンプレート・検証サンプルです。各ファイルの検証方式、契約上の必須指標、実測値、consumerと版、生レポート参照、SHA-256は[ファイル別証拠対応表](../../docs/verification/templateEvidence-50519803093.csv)に記録しています。

| 言語 | 提供テンプレート | 想定する主な適用検証 | Run 50519803093 |
| --- | --- | --- | --- |
| C | [CMakeLists.txt](c/CMakeLists.txt), [CMakePresets.json](c/CMakePresets.json), [CTestPresets.md](c/CTestPresets.md), [gitignore.fragment](c/gitignore.fragment) | CMake configure/build、CTest、対象compilerの警告検査 | 7/7対象合格。CMake 4.2.3、MSVC/CTest、ignore、Markdown等はファイル別表を参照 |
| C++ | [.clang-format](cpp/.clang-format), [.clang-tidy](cpp/.clang-tidy), [CMakeLists.txt](cpp/CMakeLists.txt), [CMakePresets.json](cpp/CMakePresets.json), [CTestPresets.md](cpp/CTestPresets.md), [gitignore.fragment](cpp/gitignore.fragment), [vcpkg.json](cpp/vcpkg.json) | MSVC x64 configure/build、CTest、clang-format、clang-tidy、vcpkg manifest解決 | 10/10対象合格。CMake 4.2.3、Clang 20.1.8、vcpkg等はファイル別表を参照 |
| C# | [Directory.Build.props](cSharp/Directory.Build.props), [Directory.Build.targets](cSharp/Directory.Build.targets), [editorconfig.fragment](cSharp/editorconfig.fragment), [gitignore.fragment](cSharp/gitignore.fragment), [global.json](cSharp/global.json) | .NET SDKでrestore/build/test、Coverlet line/branch/method | 12/12対象合格。.NET SDK 10.0.403、EditorConfig 0.17.1等はファイル別表を参照 |
| CSS | [.stylelintrc.json](css/.stylelintrc.json), [package.json](css/package.json) | npm ci、Stylelint、Prettier check | 2/2対象合格。Node 22.14.0、npm 10.9.2 |
| Go | [.golangci.yml](go/.golangci.yml), [coverage.ps1](go/coverage.ps1), [gitignore.fragment](go/gitignore.fragment), [go.env.example](go/go.env.example) | `GOTOOLCHAIN=local`でgo test、go vet／linter、gofmt、statement coverage | 4/4対象合格。Go 1.24.2、golangci-lint 2.16.0等はファイル別表を参照 |
| HTML | [.htmlvalidate.json](html/.htmlvalidate.json), [package.json](html/package.json) | npm ci、html-validate、Prettier check | 2/2対象合格。Node 22.14.0、npm 10.9.2 |
| Java | [build.gradle.kts](java/build.gradle.kts), [pom.xml](java/pom.xml), [gradle.properties](java/gradle.properties), [Checkstyle設定](java/config/checkstyle/checkstyle.xml), [gitignore.fragment](java/gitignore.fragment) | Maven/Gradle build/test、Checkstyle、JaCoCo等 | 11/11対象合格。Maven 3.10.2、Gradle 8.10.2、JDK 21.0.13等はファイル別表を参照 |
| JavaScript | [.prettierrc.json](javaScript/.prettierrc.json), [eslint.config.mjs](javaScript/eslint.config.mjs), [jest.config.cjs](javaScript/jest.config.cjs), [package.json](javaScript/package.json), [gitignore.fragment](javaScript/gitignore.fragment) | npm ci、ESLint、Jest coverage、Prettier check | 5/5対象合格。Node 22.14.0、npm 10.9.2等はファイル別表を参照 |
| Kotlin | [build.gradle.kts](kotlin/build.gradle.kts), [pom.xml](kotlin/pom.xml), [detekt.yml](kotlin/detekt.yml), [editorconfig.fragment](kotlin/editorconfig.fragment), [gradle.properties](kotlin/gradle.properties), [gitignore.fragment](kotlin/gitignore.fragment) | Maven/Gradle compile/test、detekt、JaCoCo等 | 14/14対象合格。Maven 3.10.2、Gradle 8.10.2、JDK 21.0.13等はファイル別表を参照 |
| Lua | [.luacheckrc](lua/.luacheckrc), [stylua.toml](lua/stylua.toml), [gitignore.fragment](lua/gitignore.fragment) | Lua構文・Luacheck・StyLua等 | 3/3対象合格。Lua 5.1.5等はファイル別表を参照 |
| PowerShell | [PSScriptAnalyzerSettings.psd1](powerShell/PSScriptAnalyzerSettings.psd1), [editorconfig.fragment](powerShell/editorconfig.fragment), [gitignore.fragment](powerShell/gitignore.fragment) | PowerShell 7でPester、PSScriptAnalyzer、カバレッジ | 7/7対象合格。Pester 6.3.0、PowerShell 7.6.10、PSScriptAnalyzer 1.25.0等はファイル別表を参照 |
| Python | [pyproject.toml](python/pyproject.toml), [gitignore.fragment](python/gitignore.fragment) | 仮想環境、lint、coverage、consumer設定試験 | 2/2対象合格。Python 3.11.18等はファイル別表を参照 |
| Rust | [coverage.ps1](rust/coverage.ps1), [rustfmt.toml](rust/rustfmt.toml), [gitignore.fragment](rust/gitignore.fragment) | cargo test、Clippy、rustfmt、coverage | 3/3対象合格。Cargo 1.85.1等はファイル別表を参照 |
| Shell Script | [.shellcheckrc](shellScript/.shellcheckrc), [editorconfig.fragment](shellScript/editorconfig.fragment) | Bash、ShellCheck、format設定 | 2/2対象合格。Bash 5.2.21等はファイル別表を参照 |
| SQL | [flyway.conf](sql/flyway.conf) | Flywayの安全な非本番確認 | 1/1対象合格。Flyway 10.22.0 |
| TypeScript | [eslint.config.mjs](typeScript/eslint.config.mjs), [jest.config.cjs](typeScript/jest.config.cjs), [package.json](typeScript/package.json), [tsconfig.json](typeScript/tsconfig.json), [gitignore.fragment](typeScript/gitignore.fragment) | npm ci、tsc、ESLint、Jest coverage、Prettier | 5/5対象合格。Node 22.14.0、npm 10.9.2等はファイル別表を参照 |

## 結果の範囲

- Run `50519803093` はWindows/Linux consumer jobsが生成した証拠を統合し、templateInventoryとtemplateVerificationContractsの全120対象について実測結果を照合しました。言語別表はこのうち90対象、残る30対象は共通設定・framework等で、すべて同じファイル別証拠対応表にあります。
- `templateInventory.csv` の `verification_status` は、各対象の過去宣言状態を `prior_verification_status` として保持したうえで、現在のmethod ID・必須指標・同一候補/Runの成功証拠から更新しています。台帳記載だけを合格根拠にしていません。
- このCIは候補 `5b5b22693d6ed923d1e0b6df2f0890ce47ffe382` の結果です。後から追加された文書・台帳修正を含む候補の品質証拠には流用しません。Linux CIはconsumer検証だけであり、製品の正式対応OSを拡大しません。

## 検証用サンプル

言語別検証サンプルは [`docs/verification/samples/languages/`](../../docs/verification/samples/languages/powerShell/README.md) にあります。各サンプルの実際の適用結果はファイル別証拠対応表で確認できます。
