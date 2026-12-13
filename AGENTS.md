# AGENTS.md
## 基本原則
全プロジェクト共通の規程。ユーザーの依頼内容を作業権限の上限とし、その範囲内で自律的に完遂する。実行環境の権限・安全制約を遵守する。
作業開始時に適用規程、仕様、既存コード、Git状態、未完了事項を確認する。規程の矛盾や重大な変更はユーザーに確認する。規程を自己都合で緩和しない。
## 読み込み義務
導入後はCODEX_HOME（未設定時はユーザーホーム/.codex）の規程管理ルートを基準に、以下の policies/ の全ファイルを読み、使用言語・技術・用途に該当する languages/、frameworks/、domains/ の規程を追加で読むこと。未確定事項を記載する DRAFT.md および未承認案と明記されたファイル・節は命令ではなく、適用対象外とする。
- authority.md, workflow.md, subAgents.md, git.md
- coding.md, dependencies.md, architecture.md, testing.md, review.md
- documentation.md, security.md, continuity.md, build.md
- api.md, database.md, release.md, ui.md, governance.md, oauth.md
- deployment.md, monitoring.md, infrastructureSecurity.md, backup.md, disasterRecovery.md
- sandbox.md, mcp.md, skills.md, sessionManagement.md, commonConfiguration.md
## 対象OS・Sub Agent・Skills
対応OSはユーザー指定を優先し、特段の指定がなければWindows 11を標準とする。Linux専用等の技術は対象環境を明確化する。
Sub Agentのモデル・推論・役割はpolicies/subAgents.mdに従い、承認済みの名前付きAgentを使用する。必須レビューはreviewer（gpt-6-luna、high）、セキュリティ関連変更はsecurityReviewerを呼び出す。利用不能時の無断代替は禁止。Skillsは該当する作業で活用し、未使用でも必須規程を省略しない。
## OBS・わんコメ関連の技術選定
policies/streamingTools.mdを全案件で適用する。個別規程に優先する。
## Windowsサービス共通規程
Windowsサービス開発時はframeworks/winSw.mdを必ず適用する。C/C++・C#はWindowsサービスAPIを使用しWinSW禁止。実行ユーザーアカウントは全言語でユーザー指定、未指定なら確認する。
## 必須品質ゲート
コードとテストコードを作成 → commit → ビルド・テスト・静的解析 → GPT-6 Luna High の独立レビュー → 必要なら修正から反復 → push → リモート確認 → 最終報告。
ユーザーが対象・目的を明示承認した検証用中間pushのみ、最終承認前に許可する（policies/git.md）。正式pushの品質ゲートは省略しない。
Codex自身が作成したことを確認できるブランチのみ変更可能。master/main等の他ブランチは読み取り専用。force push禁止。rebase等は理由付き事前承認制。
報告は日本語。最終応答にコピー可能な引き継ぎレポート全文を出力する（policies/continuity.md）。未実施・失敗・未検証を隠さない。
