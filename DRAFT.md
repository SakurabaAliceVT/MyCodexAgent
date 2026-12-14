# 残件（指示として適用しない）

承認済み仕様・規程は `docs/finalImplementationSpec.md` と `AGENTS.md` から参照される文書に従う。本書は現在の残件を管理し、新しい規程として適用しない。

## T01〜T11の残件

- T01: Codex CLI/Desktop・認証付きMCP・全consumer環境の実動作と正式版範囲が未確定。
- T02: 13 SkillのCodex prompt-input認識は確認したが、13 Agentと13 Skill全ての実動作、CLI/Desktopでの適用、MCP実接続は未確認。
- T03/T04: C/C++の隔離サンプルは作成し、CMake 4.2.3・MSVC 19.51.36260.0で各CTest 1/1成功。既定のVS 17 2022 presetはこの端末にVS 2022がなく実行不能。その他の全言語・技術テンプレートconsumer試験と証拠生成は未完了。
- T05/T06: 状態管理・Hookの単体および子プロセス試験は存在する。Codexの実イベント、trust操作、手動隔離試験は未完了。
- T07/T08: 全製品コードの計測可能指標100%と統合自動品質ゲートは未達。直近の全体Pester実行では174/174成功、skip/inconclusive/notRun各0。PowerShellは2,553/2,594命令、1,258/1,267行、59/59 method。`Invoke-Tests.ps1` 24/26命令、`QualityGate.psm1` 948/972命令・402/403行、`TemplateConsumerEvidence.psm1` 492/494命令、`TestRunner.psm1` 342/355命令・197/208行が未達。Pythonは6/6成功、`ParseFormats.py` statements 149/149・branches 92/92。
- T09: README、導入・更新手順、対応版、CHANGELOGの候補最終整合確認が残る。
- T10: Repository validatorで追跡490ファイル、code inventory 11製品コード/9実行可能または設定テンプレート、template inventory 99件を照合しpass。全99件のconsumer適用試験、Codex正式consumer/実スキーマ検証は未完了。
- T11: Windows 11 Pro 26H2 x64 build 26300.9974の複数情報源による確認は記録済み。Windows 11上での全機能、CLI/Desktop、全Agent/Skill/MCP/Hookの正式実機試験は未完了。

## 品質証拠と阻害事項

- PowerShell static analysis: scripts/tests 21ファイル、Warning/Error 0。AST parse error 0。
- 最新ローカル統合実行の対象commitは `0d462eaba19138aa6a212df6d5a33363aa1ca230`（C/C++サンプル6件を台帳に加える前）。その実行でテンプレート証拠は93件中26件生成、3件失敗、64件未試行。失敗はDocker CLI consumerが2件、Go consumerが1件。新しいC/C++サンプル6件の試験は一時作業環境での実測であり、最終候補commitに結び付いた証拠ではない。
- 実行環境はPython 3.12.7の一時venvでPyYAML 6.0.4、coverage.py 7.18.0。既存Anaconda環境は変更していない。Java/C# consumer試験時に.NET HTTPS開発証明書のインストール表示があったが、証明書の今回新規作成は確認できず、削除・変更していない。
- CIは本候補commitで未実行。GitHub Actions最新結果・Artifactを取得するまでCI合格として扱わない。
- Codex隔離homeには認証がなく、Agent実行とMCP接続試行が401で生成開始前に停止。通常CODEX_HOMEは変更していない。一時Codex probe削除はツールポリシーに拒否され、`C:\Users\sakurahaarisu\AppData\Local\Temp\MyCodexAgent-CodexProbe-b2fd3300ede542788fa69fba50719fd0` が残存。

## 独立レビュー・次ゲート

- Luna High通常独立レビュー: 自動品質ゲート未達のため未実施。
- T12 Sol High全規程整合性検証: 未実施、未移行。
- T13 Astra High最終独立レビュー: 未実施。
- T14正式リリース: 未実施。全自動品質条件、全テンプレート実証、Windows/Codex実機試験および指定レビュー完了前はリリース不可。
- ユーザー手動操作: 隔離CODEX_HOMEでCodexにログインし、Docs MCPのみを承認してAgent/Skill/MCP実動作を試験する。Hook試験は最新候補に対応した隔離fixture上でCodexのHook trustを確認し、startup/compact/endと異常系の証拠を取得する。通常CODEX_HOMEや既存案件の設定・認証情報はコピーしない。
