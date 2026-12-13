# T01 実装環境・仕様確認記録

## 基準と対象

- 対象: `MyCodexAgent`、`origin` の GitHub リポジトリ
- 開始時 `origin/master`: `0826b75eb37d9a481e2c1771d9a09cce20020df5`
- 検証時作業ブランチ: `codex/v1.0.0-release-candidate`
- 追跡ファイル台帳: [trackedFileInventory.csv](../trackedFileInventory.csv)。全行は `git ls-files` から作成し、各ファイルに検査種別と未検証範囲を割り当てる。割当は意味検証の合格を主張しない。

## 実機とツール

| 項目 | 確認値 | 検証範囲・制約 |
| --- | --- | --- |
| Windows | Windows 11 26H2 x64、build 26300.9974 | Microsoft公式リリース情報でbuild 26300系列を照合。ローカル ProductName 表示が古いため、build/DisplayVersionと公式資料を併記 |
| Codex CLI | 0.156.1 | `codex --version` / `codex --help`。Agent実行・隔離Codex設定読込・MCP接続は未検証 |
| Codex Desktop | 26.1209.4107.0 x64 | ローカルAppx package情報。Hook導入/実イベント実行は未検証 |
| PowerShell | 7.7.0 | PowerShell AST構文解析、状態管理回帰試験、検証器を実行 |
| Python / PyYAML | Python 3.12.7 / PyYAML 6.0.4 (temporary venv) | tomllib、JSON、PyYAML、XML構文解析および依存確認に使用 |
| Node.js / npm | 24.21.0 / 12.2.2 | 実装環境版を記録。全JavaScript/TypeScript/Webテンプレートの依存導入・適用は未実施 |
| .NET SDK | 10.0.403 | C#テンプレートのbuild/test/coverage実行は未実施 |
| Java | 25.0.3 | JavaテンプレートはJava 21 toolchain対象。Gradle/Maven消費者による適用試験未実施 |
| CMake | 4.2.3 | CMake最低版4.0.0以上。C/C++サンプルの実コンパイル未実施 |
| Pester | 6.3.0（CurrentUser）、3.4.0（Windows PowerShell同梱） | PowerShell 7.7.0で本リポジトリの58テストを実行 |
| PSScriptAnalyzer | 1.25.0（CurrentUser） | PowerShell 7.7.0で`scripts/`・`tests/`のWarning/Errorを解析 |
| Go, Rust, Shell, Lua, Gradle | 対象版の実行環境を確認できず | 該当テンプレートのbuild/test/lint/coverageは未検証 |

CIパーサー実行環境の回帰確認では、Python 3.12.7とPyYAML 6.0.4を一時venvで使用した。今回のPester実行およびRepository検証器は同じvenvのPython/PyYAMLを使用し成功。GitHub Actionsではsetup-pythonの`pythonLocation`配下の`python.exe`を明示する。venvは一時領域にあり、リポジトリ管理対象外。Pester 6.3.0とPSScriptAnalyzer 1.25.0はCurrentUserモジュールとして使用し、10ファイルの静的解析でWarning/Error 0件。Run 49177210460（対象commit 0eedcc585b31deb1870e03880587525e489bc279）はrepository-validation/static-analysis成功、Pester 58/58成功、品質ジョブとrequired-checksは未カバーコードおよび未計測/未適用対象を理由に失敗。

## 公式仕様と範囲

- [Codex hooks](https://developers.openai.com/codex/hooks/)、[Codex configuration reference](https://developers.openai.com/codex/config-reference/)、[Codex subagents](https://developers.openai.com/codex/subagents/) を構成キー・Hookイベント・Agent定義の照合資料とする。構文解析と仕様照合は実イベントの発火や全Agentの実行証拠を代替しない。
- [Windows 11 release information](https://learn.microsoft.com/en-us/windows/release-health/windows11-release-information) でOS build系列を照合。
- 対象の公式安定版と対応範囲は実機動作を確認後に確定する。ここに記載した端末の版情報だけでは正式対応宣言としない。

## 未完了

T01の追跡ファイル台帳と環境調査を記録した。Codex CLI/Desktopの隔離設定での実読込、全13 Agent/Skillの動作、HookのCodexイベント実行、他言語ツール版と適用確認は未検証であり、T02/T03/T06/T10/T11に残す。
