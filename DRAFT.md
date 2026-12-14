# 残件（指示として適用しない）

仕様策定は完了。承認済み仕様は docs/finalImplementationSpec.md、履歴は CHANGELOG.md。実行計画は docs/tasks.md、試験計画は docs/testDesign.md、リリース条件は docs/releaseChecklist.md。

| タスク | 未解消事項 | 状態 |
| --- | --- | --- |
| T01 | 全追跡ファイルの台帳、対象環境・正式仕様確認 | 今回のGit追跡472件を台帳と照合し、検証器で全件一致。Windows 11 x64、Codex CLI/Desktop版、PowerShell/Python/ツール版と公式仕様の記録あり。Codex形態別の実動作確認は未完 |
| T02 | Codex設定・13 Agent・13 Skillの正式スキーマ・実動作確認と不足修正 | 構文検査済み。正式スキーマ・CLI/Desktop読込・13 Agent/Skill実動作未検証 |
| T03 | 全対象言語・技術の設定テンプレート補完 | Kotlin Maven設定と16言語の対応台帳を追加。framework/domainの既存設定断片との対応は部分確認。Rust Cargo、Lua Busted、Shell Bats等の不足と各採用版での適用試験が残る |
| T04 | 全テンプレート適用の検証専用サンプル | PowerShell言語、Pester、Playwright、Docker、Unity/Minecraft ignore用の隔離サンプルを追加。Pester、Playwright、ignore検査は成功。Docker Linux engine未稼働。全テンプレート試験は未完 |
| T05 | 状態管理・保存・復元 | 今回の統合Pesterは61件成功。ロック競合、破損、世代復元、リンク/パス境界、承認記録保全を子プロセス/単体で追加確認。実際の中断・権限境界・Windows実機復旧は未完 |
| T06 | PowerShell 7 Hook | Hookの異常JSON、入力欠損、session ID、resume欠損、startup保全、timeout子プロセスを追加試験。Codex実イベント発火・実環境timeout・Hook trust操作は未検証 |
| T07 | 自動検証スクリプト | Python/PyYAML同一実行環境、正規化パスの実パーサー、コード/テンプレート台帳の追跡照合を拡張。全追跡ファイル台帳・分類のRepository validationはローカルpass。製品コード100% coverage gateは未達 |
| T08 | Pester・GitHub Actions | 前回 Run 49177567236 は前回候補の品質ゲート未達。今回の統合実行でPester 6.3.0は61/61成功、Python unittestは6/6成功、ParseFormats.pyはcoverage.py 7.18.0で149/149文・92/92分岐。PowerShell: 命令1,142/1,536 (74.35%)、行592/761 (77.79%)、method21/25 (84.00%)。Invoke-StateHook.ps1 0/92,0/52,0/2; Invoke-Tests.ps1 0/139,0/64,0/1; QualityGate.psm1 582/697,283/319,8/8; Test-Repository.ps1 209/257,125/142,1/2; ParserRuntime.psm1/StateStore.psm1は全指標100%。統合quality runnerは未カバー指標でexit 1。今回候補Run 49184441556は失敗。PowerShell回帰2件とRepository validationはDockerfileのCRLF化に起因し、Windowsのcore.autocrlfによるLFからCRLFへの変換を確認。`.gitattributes`で検証DockerfileをLF固定し、ローカルRepository validation pass、該当回帰2件 pass、統合Pester61/61 passを再確認。修正後Run 49185208927はrepository-validation/static-analysis成功、powershell-tests/required-checks失敗。PowerShell命令/行/メソッドの未カバー指標で品質ゲート未達。 |
| T09 | README・対応版・制約・導入手順の最終整合 | Python品質依存を固定し、言語/framework検証台帳とサンプル説明を追加。README・CHANGELOG・環境記録・導入/更新手順の今回実測への更新と全体整合確認が残る |
| T10 | 正式構文検証・全テンプレート適用試験 | JSON/TOML/YAML/XML parser checks継続。今回のテンプレート適用は対象の一部に限定。正式Codex schemaと全テンプレートconsumer試験未完 |
| T11 | Windows 11正式対応形態の実機試験 | PowerShell、Python、Node/Chromium、Pester、Playwrightはローカル実行。Windows 11でCLI/Desktop、Codex実イベント、全テンプレート全機能の正式な隔離実機試験は未完 |
| T12 | Sol High全規程整合性検証 | 未実施 |
| T13 | Astra High最終独立レビュー | 未実施 |
| T14 | v1.0.0手動リリース | 未実施 |

予備検証の実績: Agent13件の指定値・Skill13件の基本front matterを文字列確認、JSON8件を解析済み。ローカル形式パーサー54件成功を報告済み。正式スキーマ、ツール実動作、全ファイル網羅確認は未完。個別read-only Sandbox・再委譲禁止の技術的強制には制約があり、承認済みの行動指示・差分確認方式を実機で確認する。モデル識別子・利用可能性、対象版のHook対応は実環境で確認すること。

今回の実装では、coverage_statusを検証証拠として扱わないPowerShell/Python別計測、coverage.py JSONのstatement/branch厳密検証、Pester/Python必須テスト台帳、カバレッジ不合格時のファイル/指標別診断、全テンプレートと検証sampleの独立台帳、製品ソースの拡張子ベース漏れ検出を追加した。Python製品コードは149/149 statements・92/92 branches (100%)。PowerShell全6ファイルは命令74.35%、行77.79%、method84.00%で未達。Pester 61/61とPython unittest 6/6は成功したがquality runnerはPowerShell未カバー指標で失敗。Repository validationは最新候補の472追跡ファイルに対する台帳・形式検査がローカルpass。PSScriptAnalyzerはscripts/tests 10ファイルと検証用PowerShell 8ファイルでWarning/Error 0。テンプレートsampleの一部(Pester、Playwright、ignore fragments)はconsumer試験成功。Docker Linux engine unavailable、Kotlin Maven consumer試験環境なし、他多数の言語・template consumer試験は未実施。今回候補に対するGitHub Actions Run 49184441556は失敗（powershell-tests: 2回帰失敗、repository-validation: Dockerfile改行違反、static-analysis: success、required-checks: failure）。Dockerfileの改行修正後、ローカルの該当回帰2件・Repository validationはpass、統合Pester61/61 pass。修正後Run 49185208927: repository-validation success、static-analysis success、powershell-tests failure（Pester 61/61およびPython 6/6 pass後、カバレッジ未達）、required-checks failure。前回Run 49177567236は別候補の結果。

完了済みのタスクは証拠を確認して順次整理する。一般公開版では未検証1件でもリリース不可。非公開版は承認済み任意機能例外のみ。最終候補のDRAFT空化、Sol High・Astra Highの対象commit一致、候補外の証拠保管は docs/finalImplementationSpec.md RQ8 と docs/tasks.md に従う。空化は合格やリリース実施を意味しない。候補不合格時は残件を再記録する。

今回作業の追記（候補 `929bbaa`、2026-12-14）: Hook隔離準備はLocalAppData祖先ACL・owner・canonical path・reparse point・正確なGUID名・markerを検査し、保護ACL適用/再確認後にmarkerとfixtureを作る順序へ変更。Cleanupは親境界、所有者、保護ACL、marker、全treeのreparse pointを確認できない場合に削除を拒否。securityReviewer GPT-6 Luna Highは修正後レビューで必須指摘なしと判定した。テンプレート証拠契約93件を作り、検証方法、分類別必須指標、生レポートSHA-256、対象commit/runを検査するfail-closedゲートを追加したが、93件分の実ツール証拠生成・CI artifact統合は未完了で、自動品質ゲートは未達。Python unittest結果JSON検証を追加し、Python 6/6、149/149 statement・92/92 branch。HookとテストランナーのロジックをStateHook.psm1/TestRunner.psm1へ分離し、Invoke-StateHook.ps1/Invoke-Tests.ps1は入口アダプター化した。候補commit `929bbaa` のPesterは97/97成功、Repository validationは481追跡ファイルでpass、PSScriptAnalyzerは24ファイルWarning/Error 0。品質runnerの診断出力がプロセス終了コードを汚染する不具合を修正し、作業ツリーの不一致を拒否する機能を追加。commit `929bbaa` のクリーン作業ツリー統合実行はPowerShell coverage未達・テンプレート実測証拠欠損によりexit 1。PowerShell Pester coverageは命令1,655/2,015、行851/997、method36/39で100%未達（ファイル別実測はdocs/verification/environment.md）。Python結果レポート自体は6/6・commit一致で検証pass。93対象の適用証拠、全製品コードcoverage 100%、Codex実イベント/Windows正式実機試験、Luna通常独立レビュー、今回commitへのCI実行は未完了。

後続CI記録: Run 49214280421 (`4a69cc56d2ac9c47ae67d715b5556420090d752a`) でrepository-validationとstatic-analysisは成功。powershell-testsはManualHookPreparationが失敗。GitHub-hosted Windows runnerの昇格実行で新規directory ownerがAdministrators SIDとなるケースを拒否していたため、作成dir ownerを現在ユーザーまたは組み込みAdministrators SIDに限定して許容し、ACL/cleanup制約を保つ修正を実施。securityReviewer再レビューは承認。Run 49214280421のrequired-checksと全体結果は失敗。修正commitのCI再実行待ち。

修正後CI記録: Run 49214917365 (`ac60b6d935843fb57f3d84835607e4c6ad89d967`) ではPester 97/97成功、ManualHookPreparationのowner検査を含む全回帰試験が成功。repository-validationとstatic-analysisも成功し、証拠artifactが対象SHA/run IDで保存された。powershell-testsおよびrequired-checksは、PowerShellカバレッジ未達と全テンプレート実測証拠の欠損でfail。Python 6/6およびParseFormats.py statement 149/149、branch 92/92はpass。workflow全体はfailure。


今回作業の追記（終了候補3635e342...からの変更・未push検証記録）: F25/F26として台帳整合性確認と実測品質証拠確認を分離。Get-TemplateEvidenceValidation は対象commit、全対象path、method、toolVersion、pass結果、非空metricsを検証し、重複・欠落・余分・失敗・破損・commit不一致を拒否。Invoke-Testsは実測テンプレートevidenceがない時にfail-closed。現時点で全93対象の実測evidence reportは未生成のため自動品質ゲートは未達。F27は.mjs/.cjsとscripts/bin配下のshebang実行ファイル検出、JS/TS検証経路必須チェックを追加し4回帰テストpass。F30はPython結果JSONにschemaVersion/対象commitを記録し、発見ID・実行数・失敗/error/skip・manifest errorsを検査。F31は18対象のテンプレート分類を修正、分類回帰試験を追加。F32は複数Windows情報源とMicrosoft release情報を照合し、environment.mdにProductName不一致と判定根拠を記録。Hook準備スクリプトのACL隔離・再parse point拒否・PowerShell quote escapeを修正し試験追加。Pester 68/68、Python unittest 6/6、Python parser 149/149 statements・92/92 branches。PowerShellは命令1201/1682 (71.40%)、行610/800 (76.25%)、method22/27 (81.48%)で未達。Invoke-StateHook 0/92,0/52,0/2; Invoke-Tests 0/172,0/73,0/1; QualityGate 641/810,301/349,9/10; Test-Repository 209/257,125/142,1/2; ParserRuntime/StateStore全指標100%。自動品質runnerは未達coverage/evidence不足でexit 1。今回の候補CIはpush後未確認。F28/F29分離実装、全テンプレート証拠生成、全coverage 100%、独立レビュー、Windows 11/CLI Desktop/Hook実動作は残件。
