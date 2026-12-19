# 残件（指示として適用しない）

承認済み仕様・規程は `AGENTS.md`、`docs/finalImplementationSpec.md` および適用規程を参照する。この文書は現在の未完了事項のみを管理し、仕様・命令を追加しない。過去候補の実績は、その候補SHAに紐づく証拠として扱う。

## T01〜T11の残件

- **T01:** Windows 11 Pro x64 build 26300、ChatGPTアプリ内Codex、CLI 0.178.0の受入環境が報告されている。正式な対応版範囲の確定・記録は未完了。
- **T02:** c9ebd0a6で全13 Agentの定義hash一致、起動・課題実行・結果返却成功（Core起動エラー0件）が報告されている。Agentごとのmodel/reasoning設定受理と実行時適用は未検証。明示選択したSkill機能試験は12/13成功。Reviewer規程違反により過去のReviewerレビューは無効。修正後のReviewerと`independent-review` Skillの再試験が必要。自動意図判定は`docs/testDesign.md` V07の独立必須条件として明記されていないため、既存12件の結果を無効化しない。
- **T03 / T04:** 候補`02b8e44566822914c2eb1bc3d88b35253c08ff56`のCI Run 50475669256は27/27ジョブ成功。120/120テンプレート・サンプル検証を含む全必須自動試験が完了し、T03/T04は完了扱い。証拠は同一候補SHA・Runに紐付くArtifactで確認可能。
- **T05:** 状態管理手動試験10/10成功と報告された。V09〜V11の個別証拠対応を確認し、競合writer、中断、破損・復元、ACL/パス境界で未充足の必須ケースを解消する。
- **T06:** Hook直接handler試験6/6成功、CLIで新規セッション・prompt・compact・終了の一連操作成功と報告された。候補`02b8e44566822914c2eb1bc3d88b35253c08ff56`では各イベントの設定timeout（SessionStart startup/resume、PreCompact、PostCompactは30秒、SessionEndは3秒）のパーサー上限検査と、SessionEnd handlerの子プロセス実測が3秒未満で完了する回帰試験がCIで成功した。SessionStart startup/resume、PreCompact、PostCompact、SessionEndそれぞれのCodex lifecycle dispatcher起動を示すイベント別証拠は未取得。通常操作の成功から全イベントの発火を推定しない。
- **T07 / T08:** 候補`02b8e44566822914c2eb1bc3d88b35253c08ff56`のCI Run 50475669256で27/27ジョブが成功。Pester 467/467、Python unittest 69/69、PowerShell・Pythonの計測可能指標100%、Repository validation、静的解析、テンプレート120/120が同一候補で確認され、T07/T08は完了扱い。
- **T09:** 新規導入の420ファイルhash一致、隔離CLIホーム導入成功と報告された。更新時の既存設定保全、同名Agent/Skill競合、MCP設定統合、複数言語案件、失敗時の復元、ユーザーホーム内外の試験が残る。
- **T10:** CLI 0.178.0での一部設定・Hook/MCP操作が報告されたが、正式consumerによるAgentモデル設定等の受理証拠とイベント別Hook証拠が不足している。
- **T11:** Windows実機の上記環境、Agent 13件の実動作、Skill機能試験12/13、状態10/10、Hook直接handler 6/6、Docs MCP接続成功が報告されている。変更後Reviewerの行動再試験、Skill 1件再試験、CLI隔離ホームの認証/trust後試験、Desktopの隔離実機受入が残る。

## Reviewer規程違反と是正

- 受入試験でReviewerが比較用の一時ファイル`C:\Users\MCA-Acceptance\AppData\Local\Temp\candidate-reviewer.toml`を作成後に削除した。リポジトリ差分が残らなくてもRQ2-5〜8上の読み取り専用違反であり、当該レビュー結果は無効。元の違反記録を保持する。
- 2026-12-19に共通sandbox規程、review規程、reviewer/securityReviewer/researcher定義、independent-review/security-review Skillへ、リポジトリ内外の一時書込み・更新・削除・移動・リネーム、書込みコマンド、書込み後の削除、再委譲の禁止を具体化する変更を適用した。規程回帰テストは文面と参照整合を検査するだけで、実際のAgent行動を保証しない。変更後の隔離Reviewer実動作再試験が必要。

## 証拠方法・ユーザー受入待ち

- **Agent設定:** 対象候補の定義hash、Codex consumerが当該定義を読込・受理した記録、Agent別の起動・課題・結果、設定された正式model/reasoning識別子、consumerが露出する実行metadataと代替情報を同じ候補・実行記録に結び付ける。consumerが露出しない情報は推測せず未検証とする。独自telemetryは追加しない。
- **Hook lifecycle:** CLI 0.156.1、CLI 0.178.0、ChatGPTアプリ実行基盤を区別し、隔離fixtureでイベントを個別に起動する。公式ログ/イベント記録/JSON出力があればそのイベント名・起動結果・終了コードを記録する。公式記録がなければ、イベントを一度に一つだけ起動した際の既存CLI出力と状態ファイル差分を補助的証拠として提示し、dispatcher直接証拠とは呼ばない。Hook製品コードへの計測追加はしない。
- **状態試験:** 受入側の10/10ケースをV09〜V11のcase IDに対応付ける。充足済みケースを重複実施せず、対応がつかない必須境界のみを追加する。
- **導入・更新:** V18と既存の自動試験を照合し、試験専用Windowsユーザーの設定や認証情報へ開発担当側からアクセスしない。受入側でのみ必要となる未実施ケースは、対象・操作・期待結果を具体的に依頼する。
- **Skill選択:** V07は正式認識、適用条件、実手順、非適用時の規程維持を要求する。自動意図判定の独立合格条件は仕様・試験設計で確認されていない。既存の明示選択試験結果を保持し、Reviewer変更に影響する`independent-review`のみ再試験する。

## リリース工程

- 候補`02b8e44566822914c2eb1bc3d88b35253c08ff56`はCI Run 50475669256の27/27成功とGPT-6 Luna High独立レビュー承認を確認済み。T01/T02/T05/T06/T09/T10/T11の未完了受入試験が残るためT12へ移行しない。
- T12 Sol High、T13 Astra High、T14正式リリースは未実施。T01〜T11の必須条件、候補SHA一致の証拠、適切な承認が揃うまで移行しない。master変更、PR、タグ、GitHub Releaseは未許可。
