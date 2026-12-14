# 残件（指示として適用しない）

承認済み仕様・規程は `docs/finalImplementationSpec.md` と `AGENTS.md` から参照される文書に従う。本書は未完了事項と検証実績を管理し、新しい規程として適用しない。

## 最新の統合実測

- 実測対象commit: `797d15796f100ca381730d9d204a6b6bc745627e`。この後、実測中に判明した必須Pester識別子の古さを直すため、必須テスト台帳を現在の170件へ更新した。現HEADでの再実行が必要。
- Windows 11 Pro x64、PowerShell 7.7.0、Pester 6.3.0、Python 3.12.7、PyYAML 6.0.4、coverage.py 7.18.0。
- Pester実行: 170件成功、0失敗、0 skip、0 inconclusive、0未実行。直前台帳に改名後の1識別子が反映されておらず、品質ランナーの必須テスト照合は不合格。台帳を170件の現行ExpandedPathへ更新済み。
- Python unittest: 6件成功、失敗・error・skip各0。`ParseFormats.py`: statements 149/149、branches 92/92（100%）。
- PowerShell統合coverage: instructions 2,518/2,582 (97.52%)、lines 1,245/1,270 (98.03%)、methods 58/58 (100%)。未達ファイル: `Invoke-Tests.ps1` instruction15/20,line11/13; `QualityGate.psm1` 926/972,394/403; `TestRunner.psm1` 342/355,197/208。その他の対象PowerShellファイルはinstruction/line/method各100%。
- ファイル別: Invoke-StateHook 12/12,10/10,3/3; Invoke-Tests 15/20,11/13,3/3; ManualHookAcl 13/13,8/8,2/2; ParserRuntime 101/101,46/46,3/3; QualityGate 926/972,394/403,10/10; StateHook 104/104,71/71,6/6; StateStore 250/250,138/138,9/9; TemplateConsumerEvidence 488/488,220/220,10/10; Test-Repository 267/267,150/150,3/3; TestRunner 342/355,197/208,9/9。
- Template consumer実測証拠: 19/93件生成、10件はconsumer実行失敗、残64件は未実施。全対象揃わず自動品質ゲートは不合格。Docker CLI未導入、Go consumer未導入。Markdown対象の一部はlocal-reference測定条件を満たさない。
- PSScriptAnalyzer: scripts/tests 21ファイル、Warning/Error 0（Informationは別途44件）。Repository validationは484追跡ファイル、76通常template、93証拠契約の台帳・形式検査をpass。最終HEADで再実行する。

## T01〜T11残件

| タスク | 状態 | 未完了・未検証事項 |
| --- | --- | --- |
| T01 | 部分完了 | Windows/Codex/ツール版と追跡台帳を確認。Codex全形態と全公式consumerの実動作は未確認。 |
| T02 | 未完了 | 13 Agent・13 Skillの定義を確認。全実動作、Desktop、認証付きMCPを未確認。 |
| T03 | 部分完了 | 言語・技術台帳と`.mjs`/`.cjs`分類を更新。残テンプレート補完およびconsumer適用試験がある。 |
| T04 | 部分完了 | Markdown、Git ignore、Docker/Compose、fixtureの証拠生成を実装。93対象中19件のみ証拠化。隔離framework試験が残る。 |
| T05 | 部分完了 | 状態保存・復元・競合・破損等の単体/子プロセス試験あり。実機での中断・権限境界試験は未完。 |
| T06 | 部分完了 | Hook ACL隔離は従前securityReviewer承認対象。入口・処理の単体/子プロセス試験あり。Codex実イベント・trust操作は未検証。 |
| T07 | 部分完了 | Repository validation pass。PowerShell品質ゲートの残coverageがあり、全コード100%未達。 |
| T08 | 未完了 | 必須テスト台帳を修正し、最終HEADの再実行が必要。直前統合runnerはcoverage不足・証拠不足でexit 1。GitHub Actions未確認。 |
| T09 | 部分完了 | CHANGELOGとDRAFTを更新。README・全導入/更新手順との最終整合を要確認。 |
| T10 | 部分完了 | 正式形式parser検査済み。93件全consumer試験・Codex正式schema/consumer検証は未完。 |
| T11 | 未完了 | Windows 11 x64上の一部ツールを検証。Codex CLI/Desktop、Hook実イベント、全テンプレートの隔離実機試験は未完。 |

## T12〜T14

- T12 Sol High全規程整合性検証: 未実施。
- T13 Astra High最終独立レビュー: 未実施。
- T14 正式リリース: 未実施。

全製品コードの全計測可能coverage 100%、自動品質ゲート、全93対象の証拠、Windows/Codex実機試験、指定独立レビューが揃うまでリリース不可。未実施項目をpassとして記録しない。最終候補外のArtifactで対象commit/runと実測結果を保管し、証拠記録だけを目的に候補commitを循環更新しない。
