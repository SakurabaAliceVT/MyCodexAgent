# 残件（指示として適用しない）

仕様策定は完了。承認済み仕様は docs/finalImplementationSpec.md、履歴は CHANGELOG.md。実行計画は docs/tasks.md、試験計画は docs/testDesign.md、リリース条件は docs/releaseChecklist.md。

| タスク | 未解消事項 | 状態 |
| --- | --- | --- |
| T01 | 全追跡ファイルの台帳、対象環境・正式仕様確認 | 追跡438件の静的検査とファイル別台帳作成を報告済み。台帳の完全性・Codex形態別対象版の実証未完 |
| T02 | Codex設定・13 Agent・13 Skillの正式スキーマ・実動作確認と不足修正 | 構文検査済み。正式スキーマ・CLI/Desktop読込・13 Agent/Skill実動作未検証 |
| T03 | 全対象言語・技術の設定テンプレート補完 | 追加テンプレート（C# Coverlet、Rust llvm-cov含む）と34変数カタログを作成。全適用対象の不足解消・各ツール版/適用検証未完 |
| T04 | 全テンプレート適用の検証専用サンプル | 未実装 |
| T05 | 状態管理・保存・復元 | 実装・一時Git repoで保存/破損検出/前世代読取のスモーク確認。Pester・競合/中断/権限境界の正式検証未完 |
| T06 | PowerShell 7 Hook | 実装。新規startupの最小状態初期化、既存状態確認・破損時停止を試験コード化。一時repo子プロセス回帰実行、Codex実イベント発火・timeout/非対応検証未完 |
| T07 | 自動検証スクリプト | 読取専用検証器で追跡全件のUTF-8/BOM/改行/最終改行/秘密パターン、Markdownリンク、テンプレート変数、13 Agent/Skill件数と形式構文を検査。正式なCodex設定/Hookスキーマ・消費者固有構造・全構成の意味検証は未完 |
| T08 | Pester・GitHub Actions | Python環境の不一致を修正し、検証器がPython版とPyYAML 6.0.4を同一実行ファイルで確認する回帰テストを追加。Pester 6.3.0で46件成功・0件失敗。StateStore.psm1、ParserRuntime.psm1、Test-Repository.ps1の実行計測は92.01%（576コマンド、100%未達）。PSScriptAnalyzer 1.25.0で8ファイルを再解析しWarning/Error 0件。GitHub Actions再実行、全製品コード100%は未完了 |
| T09 | README・対応版・制約・導入手順の最終整合 | Hook/検証器の状態を反映。手動導入・更新手順の実機確認、版確定、全成果物との最終整合未完 |
| T10 | 正式構文検証・全テンプレート適用試験 | 未完 |
| T11 | Windows 11正式対応形態の実機試験 | 未実施 |
| T12 | Sol High全規程整合性検証 | 未実施 |
| T13 | Astra High最終独立レビュー | 未実施 |
| T14 | v1.0.0手動リリース | 未実施 |

予備検証の実績: Agent13件の指定値・Skill13件の基本front matterを文字列確認、JSON8件を解析済み。ローカル形式パーサー54件成功を報告済み。正式スキーマ、ツール実動作、全ファイル網羅確認は未完。個別read-only Sandbox・再委譲禁止の技術的強制には制約があり、承認済みの行動指示・差分確認方式を実機で確認する。モデル識別子・利用可能性、対象版のHook対応は実環境で確認すること。

完了済みのタスクは証拠を確認して順次整理する。一般公開版では未検証1件でもリリース不可。非公開版は承認済み任意機能例外のみ。最終候補のDRAFT空化、Sol High・Astra Highの対象commit一致、候補外の証拠保管は docs/finalImplementationSpec.md RQ8 と docs/tasks.md に従う。空化は合格やリリース実施を意味しない。候補不合格時は残件を再記録する。
