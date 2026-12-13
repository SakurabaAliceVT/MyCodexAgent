# 残件（指示として適用しない）

仕様策定は完了。承認済み仕様は docs/finalImplementationSpec.md、履歴は CHANGELOG.md。実行計画は docs/tasks.md、試験計画は docs/testDesign.md、リリース条件は docs/releaseChecklist.md。

| タスク | 未解消事項 | 状態 |
| --- | --- | --- |
| T01 | 全追跡ファイルの台帳、対象環境・正式仕様確認 | 今回のGit追跡444件を台帳と照合し、検証器で全件一致。Windows 11 x64、Codex CLI/Desktop版、PowerShell/Python/ツール版と公式仕様の記録あり。Codex形態別の実動作確認は未完 |
| T02 | Codex設定・13 Agent・13 Skillの正式スキーマ・実動作確認と不足修正 | 構文検査済み。正式スキーマ・CLI/Desktop読込・13 Agent/Skill実動作未検証 |
| T03 | 全対象言語・技術の設定テンプレート補完 | 追加テンプレート（C# Coverlet、Rust llvm-cov含む）と34変数カタログを作成。全適用対象の不足解消・各ツール版/適用検証未完 |
| T04 | 全テンプレート適用の検証専用サンプル | 未実装 |
| T05 | 状態管理・保存・復元 | Pesterを含む現在の回帰試験58件が成功。ロック競合、破損、世代復元、リンク/パス境界を試験。追加の中断/権限境界と実環境運用試験は未完 |
| T06 | PowerShell 7 Hook | 子プロセス試験を含む回帰試験成功。Codex実イベント発火、timeout実測、実環境での信頼操作確認は未完 |
| T07 | 自動検証スクリプト | 追跡444件の台帳照合、Markdownローカル参照、必須規程参照、文字コード/秘密、13 Agent/Skill、実パーサー構文・一部消費者意味検査を実装し今回pass。正式スキーマ全項目、追加負系統合試験は未完 |
| T08 | Pester・GitHub Actions | 対象commit 0eedcc585b31deb1870e03880587525e489bc279のRun 49177210460はfailure（repository-validation success、Pester job failure、static-analysis success、required-checks failure）。Pester 6.3.0: 58成功/0失敗/0 skip/0未実行。PSScriptAnalyzer 1.25.0: 10ファイル、Warning/Error 0。4ファイル948命令の集計92.09%。命令/行/メソッド: ParserRuntime.psm1 101/101,46/46,3/3; QualityGate.psm1 319/346,137/146,6/6; StateStore.psm1 250/250,138/138,9/9; Test-Repository.ps1 203/251,122/139,1/2。製品コード7ファイル中3ファイル・実行可能/設定template5件のカバレッジ/適用試験が未完。全製品コード100%未達。CI失敗はテスト失敗ではなく品質ゲートの未カバー/未計測検出 |
| T09 | README・対応版・制約・導入手順の最終整合 | Hook/検証器の状態を反映。手動導入・更新手順の実機確認、版確定、全成果物との最終整合未完 |
| T10 | 正式構文検証・全テンプレート適用試験 | 未完 |
| T11 | Windows 11正式対応形態の実機試験 | OS/buildとCLI/Desktop情報の確認のみ。隔離repoで全機能を実演する正式実機試験は未完 |
| T12 | Sol High全規程整合性検証 | 未実施 |
| T13 | Astra High最終独立レビュー | 未実施 |
| T14 | v1.0.0手動リリース | 未実施 |

予備検証の実績: Agent13件の指定値・Skill13件の基本front matterを文字列確認、JSON8件を解析済み。ローカル形式パーサー54件成功を報告済み。正式スキーマ、ツール実動作、全ファイル網羅確認は未完。個別read-only Sandbox・再委譲禁止の技術的強制には制約があり、承認済みの行動指示・差分確認方式を実機で確認する。モデル識別子・利用可能性、対象版のHook対応は実環境で確認すること。

今回追加した品質ゲート対応: カバレッジ対象/追跡台帳照合、丸め前のファイル別命令/行/メソッド判定、NUnit XMLでの必須Pester試験の完全実行判定、CI独立job化、TOML/JSON/YAML/XML実パーサーとCodex設定/Agent/Hook/Skillの一部意味検証、UTF-16/不正テキスト/既知バイナリの分類と秘密検査、AGENTSから必須規程への参照、Markdown参照先のGit追跡確認を実装した。残存未カバー箇所、Python/Hook/テストランナー/5 templateの計測または適用検査は未解決。Run 49177210460のCIは実行済みで、品質未達により失敗した。

完了済みのタスクは証拠を確認して順次整理する。一般公開版では未検証1件でもリリース不可。非公開版は承認済み任意機能例外のみ。最終候補のDRAFT空化、Sol High・Astra Highの対象commit一致、候補外の証拠保管は docs/finalImplementationSpec.md RQ8 と docs/tasks.md に従う。空化は合格やリリース実施を意味しない。候補不合格時は残件を再記録する。
