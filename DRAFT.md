# 残件（指示として適用しない）

承認済み仕様・規程は `docs/finalImplementationSpec.md` と `AGENTS.md` から参照される文書に従う。本書は未完了事項と検証実績を管理し、新しい規程として適用しない。

## 現候補の検証実績

対象commit: `95519983c01e2f9d0670a4a4c3c02819375abc2c`。下記の証拠はこのcommitを対象とする。ローカル品質ランナー実行識別子は `438e6b9ab113442686e78dc470b3cc10`。GitHub Actions Run `49248486907`、試行1、Artifact ID: Repository `16732881705`、Static analysis `16732193294`、PowerShell tests `16731674654`。

- ローカルWindows 11 Pro x64、PowerShell 7.7.0、Pester 6.3.0、Python 3.12.7、PyYAML 6.0.4、coverage.py 7.18.0。
- Pester: 170成功、失敗0、skip0、inconclusive0、未実行0。Pester/NUnit結果と170件の必須台帳が一致。
- Python unittest: 6成功、失敗0、error0、skip0。`ParseFormats.py`: statements 149/149、branches 92/92 (100%)。
- ローカルPowerShell総計: instructions 2,518/2,582 (97.52%)、lines 1,245/1,270 (98.03%)、methods 58/58 (100%)。未達ファイルはInvoke-Tests.ps1 instructions15/20,lines11/13; QualityGate.psm1 926/972,394/403; TestRunner.psm1 342/355,197/208。各10ファイルのPowerShell製品コードのファイル別実測は品質Artifactに保存。
- CI PowerShell: Invoke-Tests.ps1 instructions15/20,lines11/13,methods3/3; QualityGate.psm1 926/972,394/403,10/10; TemplateConsumerEvidence.psm1 486/488,220/220,10/10; TestRunner.psm1 342/355,197/208,9/9。他の測定対象は全指標100%。計測差があるためCI値を独立の証拠として扱う。
- テンプレートconsumer証拠はローカル19/93件(pass evidence)、失敗10、未試行64。CIは20/93、失敗9、未試行64。全件揃わず品質ゲート不合格。Docker CLI/Go consumer不足と一部Markdown測定条件未充足が主な阻害。
- ローカルPSScriptAnalyzer: scripts/tests 21ファイル、Warning/Error 0（Information 44）。CI Static analysis success。Repository validationは484追跡ファイル、76通常テンプレート、93証拠契約を確認してsuccess。
- CI Run `49248486907`: repository-validation success、static-analysis success、powershell-tests failure、required-checks failure。失敗原因はPowerShell coverage未達とtemplate evidence未完了。Artifactを含むRun URL: https://github.com/SakurabaAliceVT/MyCodexAgent/actions/runs/49248486907

## T01〜T11残件

| タスク | 状態 | 未完了・未検証事項 |
| --- | --- | --- |
| T01 | 部分完了 | Windows/Codex/ツール版と追跡台帳を確認。Codex全形態と全公式consumerの実動作は未確認。 |
| T02 | 未完了 | 13 Agent・13 Skillの定義を確認。全実動作、Desktop、認証付きMCPを未確認。 |
| T03 | 部分完了 | 言語・技術台帳と`.mjs`/`.cjs`分類を更新。残テンプレート補完およびconsumer適用試験がある。 |
| T04 | 部分完了 | Markdown、Git ignore、Docker/Compose、fixtureの証拠生成を実装。93対象全件の証拠は未完。 |
| T05 | 部分完了 | 状態保存・復元・競合・破損等の単体/子プロセス試験あり。実機での中断・権限境界試験は未完。 |
| T06 | 部分完了 | Hook ACL隔離は従前securityReviewer承認対象。入口・処理の単体/子プロセス試験あり。Codex実イベント・trust操作は未検証。 |
| T07 | 部分完了 | Repository validation pass。全製品コード100% coverageは未達。 |
| T08 | 未完了 | Pester/Pythonは成功。PowerShell命令・行coverage未達、テンプレート証拠未完、CI品質ゲート失敗。 |
| T09 | 部分完了 | CHANGELOG・DRAFTを実績に合わせ更新。README・全導入/更新手順の最終整合確認が残る。 |
| T10 | 部分完了 | 正式形式parser検査済み。全93 consumer試験・Codex正式schema/consumer検証は未完。 |
| T11 | 未完了 | Windows 11 x64上の一部ツールを検証。Codex CLI/Desktop、Hook実イベント、全テンプレートの隔離実機試験は未完。 |

## T12〜T14

- T12 Sol High全規程整合性検証: 未実施。
- T13 Astra High最終独立レビュー: 未実施。
- T14 正式リリース: 未実施。

全製品コードの全計測可能coverage 100%、自動品質ゲート、全93対象の証拠、Windows/Codex実機試験、指定独立レビューが揃うまでリリース不可。未実施項目をpassとして記録しない。最終候補外のArtifactに対象commit/runと実測結果を保持し、証拠記録だけを目的に候補commitを循環更新しない。
