# 残件（指示として適用しない）

## 2026-12-15候補の追加実績と継続残件

- Invoke-Tests.ps1のホスト終了アダプター、テンプレート設定consumer、Pester/Playwright適用consumerの実装と専用Pester試験を追加。部分実行の専用試験は21件成功、失敗・skip・未実行なし。これは候補全体の品質ゲート結果ではない。
- C#/.NET、Java、Kotlinの隔離検証サンプルを追加。C/C++、C#、Javaとignoreのローカル試験結果はSub Agentから報告されたが、今回の最終候補commitに紐づくCI証拠ではない。Java JUnit、Kotlin build/test/analysis、Maven/Gradleは未検証。
- 初回の正式ランナー実行で追加サンプル21件のtemplate inventory / verification contract登録漏れが見つかり、両台帳へ未実行契約として追加。
- 候補`fb9cc4a9945b1dfc6798a8d84ee1c3ad4ec8ff1a`（local run `bcaa7cdd0b3f478db29269477b53342b`）で正式ローカル統合実行：Pester 201/201、skip/notRun 0、Python unittest 6件・失敗等0、Python文149/149・分岐92/92、Repository validator pass（追跡516件、templateInventory全120行、template配下76件、code inventory製品コード13件）、PSScriptAnalyzer 1.25.0で26ファイルWarning/Error 0。統合品質ゲートはexit 1。Invoke-Tests.ps1 35/35命令・22/22行・6/6 method、既存9 PowerShellファイルは計測可能指標各100%。追加consumerモジュールはTemplateApplicationEvidence 452/544命令・228/236行・9/9 method、TemplateConfigurationEvidence 118/167・78/88・3/3、TemplateConsumerEvidence 524/606・236/278・10/10。Pythonは文149/149・分岐92/92。template evidenceは120対象中39 pass・81 failure/missingでpartial。全製品コード100%および自動品質ゲートは未達。生証拠は候補外Temp `MyCodexAgent-quality-evidence/c3f2390e071a4e409d67e492e55d6556` に保存。
- `consumer-configuration`はCMake presets、Git attributes、npm package manifestに実consumer経路がある。その他の登録設定は未対応consumerでfail-closedのまま。
- PesterおよびPlaywrightのサンプル適用consumer実行でテストは成功したが、証拠契約必須のstatement/branch/function coverageを両consumerの既存設定から計測できないため、application-quality証拠はblocked。pass行やカバレッジ値を作成していない。
- Ubuntu ignore-consumer jobのArtifact形式は既存の`template-evidence.json`へ統合されておらず、CI監査で契約検証器との非接続と期待対象パス完全照合不足を確認。Docker Engine実行を含むGitHub Actionsの再実行が必要。
- 本変更候補に対する全製品コード100%カバレッジ、全120対象証拠、自動品質ゲート合格、全T01〜T11完了、Luna High独立レビュー、Codex認証済み実機試験は未達または未検証。Windows 11ユーザー実機上のCodex認証・trust操作を要する試験はユーザー操作が必要。
- .NET SDK初回起動時にHTTPS開発証明書導入メッセージが表示されたとの報告がある。既存証明書ストアとの比較で今回プロセスが追加した証明書か確定できず、証明書の削除・信頼・変更は行っていない。ユーザーストア状態を別途確認する必要がある。

承認済み仕様・規程は `docs/finalImplementationSpec.md` と `AGENTS.md` から参照される文書に従う。本書は現在の残件を管理し、新しい規程として適用しない。

## T01〜T11の残件

- T01: Codex CLI/Desktop・認証付きMCP・全consumer環境の実動作と正式版範囲が未確定。
- T02: 13 SkillのCodex prompt-input認識は確認したが、13 Agentと13 Skill全ての実動作、CLI/Desktopでの適用、MCP実接続は未確認。
- T03/T04: C/C++の隔離サンプルは作成し、CMake 4.2.3・MSVC 19.51.36260.0で各CTest 1/1成功。既定のVS 17 2022 presetはこの端末にVS 2022がなく実行不能。その他の全言語・技術テンプレートconsumer試験と証拠生成は未完了。
- T05/T06: 状態管理・Hookの単体および子プロセス試験は存在する。Codexの実イベント、trust操作、手動隔離試験は未完了。
- T07/T08: 全製品コードの計測可能指標100%と統合自動品質ゲートは未達。候補`29a36b561db5c6cd3b7438de74d49c7bf4f83f87`のclean local integration runではPester 188/188（failed/skipped/inconclusive/notRun 0）、Python unittest 6/6、Python coverage 149/149 statements・92/92 branches。PowerShell命令2628/2630（99.92%）、行1284/1284（100%）、method60/60（100%）。`TestRunner.psm1`は命令370/370、行215/215、method10/10。`TemplateConsumerEvidence.psm1`は命令515/515、行228/228、method10/10。`Invoke-Tests.ps1`は命令24/26、行15/15、method4/4で、残2命令はCLI終了処理。テンプレート証拠は全契約99件中pass 26、consumer失敗3、未試行70。Run `49292048918`（同候補）ではrepository-validation/static-analysis成功、Pester 188/188、PowerShell命令2628/2630（99.92%）。`TemplateConsumerEvidence.psm1`のWindows CI命令・行・methodは515/515、228/228、10/10。CI品質ゲートは`Invoke-Tests.ps1`の終了命令2件とテンプレート証拠不足で不合格。Docker/Go consumer未導入分岐のテストは通過し、実ツール不足によるDocker 2件とGo 1件の未検証は継続。
- T09: README、導入・更新手順、対応版、CHANGELOGの候補最終整合確認が残る。
- T10: Repository validatorで追跡490ファイル、code inventory 11製品コード/9実行可能または設定テンプレート、template inventory 99件を照合しpass。全99件のconsumer適用試験、Codex正式consumer/実スキーマ検証は未完了。
- T11: Windows 11 Pro 26H2 x64 build 26300.9974の複数情報源による確認は記録済み。Windows 11上での全機能、CLI/Desktop、全Agent/Skill/MCP/Hookの正式実機試験は未完了。

## 品質証拠と阻害事項

- PowerShell static analysis: scripts/tests 21ファイル、Warning/Error 0。AST parse error 0。
- 最新ローカル統合実行の対象commitは `0d462eaba19138aa6a212df6d5a33363aa1ca230`（C/C++サンプル6件を台帳に加える前）。その実行でテンプレート証拠は93件中26件生成、3件失敗、64件未試行。失敗はDocker CLI consumerが2件、Go consumerが1件。新しいC/C++サンプル6件の試験は一時作業環境での実測であり、最終候補commitに結び付いた証拠ではない。
- 実行環境はPython 3.12.7の一時venvでPyYAML 6.0.4、coverage.py 7.18.0。既存Anaconda環境は変更していない。Java/C# consumer試験時に.NET HTTPS開発証明書のインストール表示があったが、証明書の今回新規作成は確認できず、削除・変更していない。
- Run `49261187762`のArtifactで実Python結果JSONは対象commit一致・6件実行成功を確認。PowerShellゲート失敗のログ内「Python report invalid」は失敗系回帰テストの期待出力であり、CI本体のPython不整合ではない。CIの自動品質ゲートはカバレッジ未達とテンプレート証拠欠損で不合格。CIで生成済みのテンプレート証拠は26/99件、Docker consumer 2件とGo consumer 1件失敗、残り未試行。5件のGit ignore隔離consumer実測は別runで取得したが、現行証拠状態・CIの全件ゲートには未統合。新候補のCIは未完了・未検証。
- Codex隔離homeには認証がなく、Agent実行とMCP接続試行が401で生成開始前に停止。通常CODEX_HOMEは変更していない。一時Codex probe削除はツールポリシーに拒否され、`C:\Users\sakurahaarisu\AppData\Local\Temp\MyCodexAgent-CodexProbe-b2fd3300ede542788fa69fba50719fd0` が残存。

## 独立レビュー・次ゲート

- Luna High通常独立レビュー: 自動品質ゲート未達のため未実施。
- T12 Sol High全規程整合性検証: 未実施、未移行。
- T13 Astra High最終独立レビュー: 未実施。
- T14正式リリース: 未実施。全自動品質条件、全テンプレート実証、Windows/Codex実機試験および指定レビュー完了前はリリース不可。
- ユーザー手動操作: 隔離CODEX_HOMEでCodexにログインし、Docs MCPのみを承認してAgent/Skill/MCP実動作を試験する。Hook試験は最新候補に対応した隔離fixture上でCodexのHook trustを確認し、startup/compact/endと異常系の証拠を取得する。通常CODEX_HOMEや既存案件の設定・認証情報はコピーしない。
