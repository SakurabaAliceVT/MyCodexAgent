# 残件（指示として適用しない）

承認済み仕様・規程は `docs/finalImplementationSpec.md` と `AGENTS.md` から参照される文書に従う。本書は現在の残件を管理し、新しい規程として適用しない。

## T01〜T11の残件

- T01: Codex CLI/Desktop・認証付きMCP・全consumer環境の実動作と正式版範囲が未確定。
- T02: 13 SkillのCodex prompt-input認識は確認したが、13 Agentと13 Skill全ての実動作、CLI/Desktopでの適用、MCP実接続は未確認。
- T03/T04: C/C++の隔離サンプルは作成し、CMake 4.2.3・MSVC 19.51.36260.0で各CTest 1/1成功。既定のVS 17 2022 presetはこの端末にVS 2022がなく実行不能。その他の全言語・技術テンプレートconsumer試験と証拠生成は未完了。
- T05/T06: 状態管理・Hookの単体および子プロセス試験は存在する。Codexの実イベント、trust操作、手動隔離試験は未完了。
- T07/T08: 全製品コードの計測可能指標100%と統合自動品質ゲートは未達。Run `49266093781`(候補`c7508ee…`)と`49273596764`(候補`ac6ed97…`)は15分timeoutでcancelled。Run `49273596764`ログではPester段階をMockしたTestRunnerテストでもMockが効かず、直後に11ファイルsuiteを再帰実行。repository-validation/static-analysisは成功、Pester artifact未生成。候補`8cba46223c9c623d3ecb5699b66f1e6d074f9433`のローカル`Invoke-Tests.ps1`では再帰なしで統合実行が終了したが、Pester 178/179（失敗1）、Python 6/6成功、テンプレート証拠26/99・consumer失敗3・未試行70、品質ゲート不合格。PowerShell計測値は全体命令2616/2630（99.47%）、行1281/1284（99.77%）、method 60/60（100%）。未カバー命令は`Invoke-Tests.ps1` 2、`TemplateConsumerEvidence.psm1` 2、`TestRunner.psm1` 10。Python `ParseFormats.py`はstatements149/149、branches92/92。失敗した1件はテンプレート証拠テスト内のPester Mockが計測中に検証器へ適用されずfixture台帳を不整合にしたため。モックに依存せずtracked Markdown fixtureと実consumer異常結果を使うよう改修し、focused試験1/1成功。コミット後の全テスト、統合coverage、CI再実行は未取得。子パス境界のfocused試験1/1成功。`QualityGate.psm1` focused計測は972/972命令・403/403行・10/10 method。`TestRunner.psm1` focused計測は修正前版で355/355命令・208/208行・9/9 method。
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
