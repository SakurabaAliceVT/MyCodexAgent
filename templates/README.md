# 共通設定テンプレート

本ディレクトリは案件ごとの設定作成・統合用の原本であり、一括コピーして全技術を導入するものではない。承認済み規程はpolicies/commonConfiguration.mdほか該当規程を参照する。

## 適用手順

1. 対象OS・言語・フレームワーク・導入済みツールの版・対象ソース/テスト範囲を確認する。
2. commonの3ファイル（.editorconfig、.gitattributes、.gitignore）と該当言語/技術の必要ファイルだけを選ぶ。
3. 既存設定と比較し、既存ユーザーの書式・設定・ファイルを保全する。無断上書き、一括整形、git add --renormalize、追跡解除を行わない。
4. *.fragmentは対応する設定への追記・統合用であり、実行用ファイル名ではない。@...@は案件確定値で置換する。未解決の変数や不要な依存設定を配置しない。
   変数名と用途は[variables.json](variables.json)を参照する。カタログは値の決定を代行しない。
5. 複数言語のESLint、Prettier、EditorConfig、Git属性/除外等は競合を確認して統合する。外部ライブラリや生成物の実体は除外するが、自作コードを名前だけで誤除外しない。
6. 対象版の公式仕様を照合し、構文、実際の設定適用、build/test/lint/formatを検証する。既存設定変更・依存導入・OS変更等には共通権限規程を適用する。

## テンプレートの補足

- C/C++: cppのclang-format/clang-tidyはCでも該当する規程を確認して利用可。CMake最低4.0.0。WindowsはMSVC x64、vcpkgは承認済み環境のVCPKG_ROOT（指定済み配置はE:\lib\vcpkg）を確認し、共有ファイルに端末固有絶対パスを埋め込まない。CMakeListsは対象ソースや依存を追加する雛形。C23は対応環境・要件がある場合に選択する。
- Java: pom.xmlはSpring Bootを使わない新規Maven案件のベース（Java 21）。@...@の版を正式対応版で確定する。Spring Boot/Minecraft MOD等の基盤が別のJDKやビルド構成を要求する場合は個別規程に従う。Gradleの自動JDK取得は無効とする。Checkstyleの外部必須命名等は理由付き局所調整。
- Kotlin: detekt.ymlとEditorConfig断片を対象detekt/ktlint版で確認し、JVM版・ビルド方式・JaCoCo等は案件別に設定する。
- JavaScript/TypeScript: ESLint Flat Configは対象Node.js・ESLint・typescript-eslintの対応版で利用する。Node/browser/test環境のglobalsは対象別に設定。混在案件では設定を統合する。JestのcollectCoverageFromは全自作製品ソースを網羅するよう調整し、未importのファイルを見落とさない。Prettier設定は該当Web技術で共用可。ただしHTML void要素等の確定書式に反する自動整形は適用しない。
- Python: pyproject.tomlはツール設定のベース。既存のproject/build-system/依存設定と統合する。Ruff/mypy/pytest/coverageの対象版を確認。coverageのsourceは全自作製品コードの実際の配置に合わせる。pytest-cov等を用いbranch計測と100%閾値を明示。
- C#: Directory.Build.propsとEditorConfig断片は通常.NET新規案件用。Unityや既存案件へ無条件適用しない。SDKの版・TargetFramework・arch・外部API名の例外は個別規程に従う。テストとカバレッジは選定したテスト基盤で設定。
- C#: Directory.Build.targetsはIsTestProject=trueのプロジェクトにCoverlet.MSBuildを追加し、line/branch/method各100%を要求する断片。@coverletVersion@を対象SDK・テスト基盤で検証して解決する。MSTest等Microsoft Testing Platform v2採用時はCoverlet.MSBuild方式との互換性を確認し、未対応構成へ無条件適用しない。
- Rust: rustfmtの設定を対象toolchainで確認し、Cargoのedition/toolchain/依存は案件別。coverage.ps1はcargo-llvm-covのline/region/functionを100%に要求する。branch指標は対象toolchainで計測できるかを別途確認し、計測不能を達成扱いしない。Clippy・cargo-llvm-cov等は対象版を確認して使用。
- Go: gofmt標準。golangci-lintは必要時のみ、同テンプレートはv2系。go.env.exampleは環境値の例であり自動読込されない。GOTOOLCHAIN=localを実行環境へ適用し、無断Toolchain取得を禁止。go.modは案件ごとに確定。
- SQL: Flyway設定は採用案件のみ。接続先・認証は外部から与える。設定作成は本番適用やデータ移行を承認するものではない。
- HTML/CSS: html-validate、Stylelintは採用する設定・プラグインの対応版を確認。外部class等の例外、配信専用表示の規程は維持する。Prettierは共用設定を参照。
- PowerShell: PSScriptAnalyzer設定は対応版で検証。5.1の非ASCIIファイルだけBOM例外とする。Pesterの対象コード、指標、100%閾値、テスト結果の終了コード検証は案件ごとに設定。
- Shell: .shellcheckrc、EditorConfig断片を利用。shfmtは対象dialectと4スペース・LFを確認。Windows上では要件に応じてWSL等の実行環境を明示する。
- Lua: StyLua/Luacheckは対象Lua/ホストAPIで調整。OBSやCC等のホスト固有globalは必要分のみ宣言。Busted/LuaCov等の対象版と計測範囲を確定。
- Unity/Minecraft MOD: 除外設定の断片は生成物だけに適用し、既存追跡ファイルを勝手に外さない。Unity Editor版は毎回ユーザー指定、.meta/ProjectSettings/Packages manifest・lockを追跡。
- Playwright: 実際の対象browser/project、baseURL、server起動条件、必要な環境を案件ごとに指定し、ブラウザーの無断導入は禁止。OBS実機検証はユーザー担当。
- Docker: .dockerignoreはベース。Build Context、生成物、依存実体、秘密の配置に合わせて調整する。
- state: .codex/state/に必要な状態テンプレートを配置する。Git追跡対象外、秘密禁止。承認・検証・レビューを対象commitに結び付ける。

## 品質ゲート

テンプレートの存在やLint合格のみで完成・検証済みとしない。最終対象commitで全計測可能なカバレッジ指標100%を目標/閾値とし、未達・計測不能・未実施の理由と範囲を報告する。JaCoCo等で計測データが欠けて検査がskipされた場合も合格扱いしない。実機確認の確定済み例外は維持。自作コード除外・閾値緩和・ユーザー書式の変更は明示承認が必要。

本テンプレートは対象プロジェクトの完成済みビルド設定ではない。特定フレームワークの依存、コンパイラー、ランタイム、テストライブラリ等の版は案件開始時に確定し、公式資料と実環境で検証する。
