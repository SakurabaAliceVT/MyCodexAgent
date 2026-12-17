# 残件（指示として適用しない）

承認済み仕様と適用規程は AGENTS.md および docs/finalImplementationSpec.md を参照する。
候補コミットごとの実測値は対応する CI Artifact と候補外の実行証拠で確認する。

## T01〜T11 の残件

- T01 / T02　Codex CLI/Desktop の正式対応版範囲、全13 Agent・13 Skill の実動作、認証付き MCP 接続と権限境界の実証が残る。短縮隔離 CODEX_HOME の認証・Hook trust は完了したが、Agent 個別実動作等は未完了。
- T03 / T04　全テンプレートとサンプルの consumer 適用、ビルド、静的解析、整形、テスト、計測可能なカバレッジの実測証拠を揃える。実行できない対象は CI の失敗理由と未実施理由を確認する。
- 設定ごとの正例・無効設定の拒否、CMake 実行トレース、ネイティブソースのカバレッジを最新候補の Windows/Linux CI で確認する。過去の Artifact は新候補の証拠に使用しない。
- T05 / T06　状態保存・復元・破損・競合・権限境界の自動試験と、compact・SessionEnd・Desktop等の実機確認が残る。2026-12-17、CLI 0.156.1 の隔離 Codex exec 新規セッションと resume は成功し、schema 1 の状態ファイルがfixture `.gitignore`により除外された。対象fixtureは候補 `25af7e7268b12f19037795d6f55306b086a16a02` を基点に、隔離試験専用ブランチとignore設定のローカルcommitを持つ。
- T07 / T08　候補 `25af7e7268b12f19037795d6f55306b086a16a02` は全製品コードの計測可能指標100%、全対象証拠、CI全27ジョブ成功を確認済み。今回の手動試験手順・回帰テスト変更を含む新候補についてCIを再確認する。
- T09 / T10　手動導入・更新時の既存設定保全、対応版、全テンプレート適用、正式 consumer・スキーマの候補一致を確認する。
- T11　Windows 11 x64 の全機能と CLI/Desktop の隔離実機試験を完了する。短縮ホーム作成のセキュリティレビュー・CI・新規環境認証・Hook trustは完了。CLI startup/resume成功を確認したが、Desktop、compact、SessionEnd、全機能の受入試験は残る。手順は docs/verification/manualHookTest.md を参照する。

## 実機操作と保全

- 今後ユーザーによるDesktop画面操作等が必要。今回の隔離 `MCA-HOME` は認証済みで、CLIがlogin statusを認識し、承認済みHook trustを用いたstartup/resumeが動作した。再ログイン・trust再実施は現時点で要求しない。
- Hookの初回停止原因は、候補checkoutでfixture `.gitignore` が置換され、`.codex/state/` が欠落したこと。さらに試験手順がdetached HEADを使い、Hookが必要とするブランチを提供していなかった。fixtureに `.gitignore` 規則を追加し、ローカルブランチとcommitを作った後、Codex CLI startup/resumeが成功した。READMEと共通gitignore templateには必要規則があり、恒久的な製品Hook不備ではなく、候補受入手順の不足として修正中。
- 以前の隔離 probe は削除が拒否されている。対象は C:\Users\sakurahaarisu\AppData\Local\Temp\MyCodexAgent-CodexProbe-b2fd3300ede542788fa69fba50719fd0。安全性と所有権をユーザーが確認するまで削除しない。
- .NET HTTPS 開発証明書の表示について、過去の実行による新規作成かは未確定。証明書ストアの信頼設定を変更せず、必要ならユーザーが確認する。

## 独立レビューと次工程

- 短縮ホーム実装は候補 `25af7e7268b12f19037795d6f55306b086a16a02` のLuna High通常レビューとsecurityReviewerで承認済み。手順・回帰確認の追加変更はLuna Highレビュー後、pushとCI再確認が必要。
- T12 Sol High、T13 Astra High、T14 正式リリースは未実施。全必須証拠と実機試験が揃うまで移行しない。
