# 残件（指示として適用しない）

承認済み仕様・規程は `docs/finalImplementationSpec.md` と `AGENTS.md` から参照される文書に従う。本書は未完了事項と今回の候補で確認した事実の記録であり、新しい規程ではない。

## 現在の候補

作業ブランチ `codex/v1.0.0-release-candidate`、開始HEAD `02d6207a715094a73f3745e0cc9ae8a2f2a14aad`。今回の変更はまだ候補コミット上での全体品質実行・CI検証を終えていない。下記の完了判定は保守的に未完了としている。

| タスク | 状態 | 残件・根拠 |
| --- | --- | --- |
| T01 | 部分完了 | Windows/Codex/ツール版の記録と追跡484件の台帳照合を実施。正式仕様および複数形態の実動作確認が残る。 |
| T02 | 未完了 | 13 Agent・13 Skillの定義・基本構文を確認。全Agent/Skillの実動作、Desktop、認証付きMCPは未確認。 |
| T03 | 部分完了 | 言語テンプレートの網羅台帳を更新し、`.mjs`/`.cjs`を実行可能設定として分類。全consumer適用試験は未完了。 |
| T04 | 部分完了 | Markdown、Git ignore、Docker/Compose、fixture向け実測証拠生成経路を追加。93対象全件の試験・証拠は未完了。Docker Engine等が使えない項目あり。 |
| T05 | 部分完了 | 状態管理の単体・子プロセス試験あり。実機での中断、復元、権限境界は未確認。 |
| T06 | 部分完了 | Hook入口・処理の単体および子プロセス試験あり。Codex実イベントとユーザーtrust操作は未確認。Hookセキュリティ承認は従前の対象コードに限り有効。 |
| T07 | 部分完了 | Repository validation成功。全製品コード・全計測可能指標の品質ゲート合格は未確認。 |
| T08 | 未完了 | 今回候補の全Pester/Python/静的解析/カバレッジ、GitHub Actions未完了。直近Focused Pester: QualityGate 31、ParserRuntime 21、TestRunner 44、TemplateContracts 11件成功。全体集計ではない。 |
| T09 | 部分完了 | CHANGELOGを今回の実装概要へ更新。README・対応版・全導入/更新手順との最終整合確認が残る。 |
| T10 | 部分完了 | Repository validationでJSON/TOML/YAML/XML等を解析。全consumerによるテンプレート適用と正式Codex schema検証は未完了。 |
| T11 | 未完了 | Windows 11 x64上の一部ツールを利用。全機能、Codex CLI/Desktop、Hook実イベントの正式隔離試験は未完了。 |
| T12 | 未実施 | Sol Highによる全規程整合性検証。 |
| T13 | 未実施 | Astra Highによる最終独立レビュー。 |
| T14 | 未実施 | 正式リリース。 |

## 今回の実装内容

- PowerShell品質ゲートの台帳配列・重複分類・不正レポート境界の回帰テストを追加。
- `Invoke-Tests.ps1`と`TestRunner.psm1`、`Test-Repository.ps1`の実行経路をテスト可能にし、CLI/子プロセス試験を追加。
- `TemplateConsumerEvidence.psm1`を追加し、実際に成功したMarkdown、Git ignore、Docker/Compose、fixture consumerの結果だけをrun/commit単位の生レポート・SHA-256付き部分証拠として記録する経路をTestRunnerへ接続。93件全体が揃わない場合はゲート不合格を維持する。
- CIログ・レポート・結果をRUNNER_TEMPのrun/attempt別ディレクトリへ隔離。
- Repository validation: Python 3.12.7/PyYAML 6.0.4、追跡484件、通常テンプレート76件、証拠契約93件で成功。PSScriptAnalyzer全体と統合品質実行は未実施。

## 今回候補で未確認の品質値

候補コミット後に品質ランナーを実行し、Pester/Python全件、対象ファイル別・指標別coverage、テンプレート証拠件数、静的解析、CI結果を記録する。成功扱いできる全体結果はまだない。実測証拠がないテンプレートはpassにしない。

Windows 11 Proの複数情報源による識別記録は存在するが、`Get-ComputerInfo`のProductName表示不整合は残る。OS buildだけを根拠に全機能の実機試験済みとは扱わない。

## リリース条件

全製品コードの計測可能coverage 100%、自動品質ゲート、93対象の適用証拠、Windows/Codex実機試験、Sol High・Astra Highの対象commit一致レビューが完了するまでリリース不可。最終候補外で必要な証拠を保存し、証拠追記だけを目的とする候補更新循環を避ける。
