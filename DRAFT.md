# 残件（指示として適用しない）

承認済み仕様と適用規程は AGENTS.md および docs/finalImplementationSpec.md を参照する。
候補コミットごとの実測値は対応する CI Artifact と候補外の実行証拠で確認する。

## T01〜T11 の残件

- T01 / T02　Codex CLI/Desktop の正式対応版範囲、全13 Agent・13 Skill の実動作、認証付き MCP 接続と権限境界の実証が残る。隔離 CODEX_HOME での認証と trust はユーザー操作を要する。
- T03 / T04　全テンプレートとサンプルの consumer 適用、ビルド、静的解析、整形、テスト、計測可能なカバレッジの実測証拠を揃える。実行できない対象は CI の失敗理由と未実施理由を確認する。
- 設定ごとの正例・無効設定の拒否、CMake 実行トレース、ネイティブソースのカバレッジを最新候補の Windows/Linux CI で確認する。過去の Artifact は新候補の証拠に使用しない。
- T05 / T06　状態保存・復元・破損・競合・権限境界の自動試験と、実際の Codex イベントを用いる Hook 試験の最終候補での確認が残る。
- T07 / T08　全製品コードの計測可能指標100%、全対象の実測証拠、正式品質ゲートと必須 CI チェックの成功を最終候補で確認する。未計測と未実行は合格としない。
- T09 / T10　手動導入・更新時の既存設定保全、対応版、全テンプレート適用、正式 consumer・スキーマの候補一致を確認する。
- T11　Windows 11 x64 の全機能と CLI/Desktop の隔離実機試験を完了する。手順は docs/verification/manualHookTest.md を参照する。

## 実機操作と保全

- ユーザー自身による隔離 CODEX_HOME の認証、Hook の内容確認と trust、実イベントおよび Desktop 操作が必要。通常の CODEX_HOME と資格情報をコピーしない。
- 以前の隔離 probe は削除が拒否されている。対象は C:\Users\sakurahaarisu\AppData\Local\Temp\MyCodexAgent-CodexProbe-b2fd3300ede542788fa69fba50719fd0。安全性と所有権をユーザーが確認するまで削除しない。
- .NET HTTPS 開発証明書の表示について、過去の実行による新規作成かは未確定。証明書ストアの信頼設定を変更せず、必要ならユーザーが確認する。

## 独立レビューと次工程

- Luna High の通常独立レビューは自動品質条件を満たした候補に対して実施する。セキュリティ関連変更がある場合は指定 securityReviewer の確認も必要。
- T12 Sol High、T13 Astra High、T14 正式リリースは未実施。全必須証拠と実機試験が揃うまで移行しない。
