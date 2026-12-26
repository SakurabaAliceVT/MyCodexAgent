# MyCodexAgent

全プロジェクト向けのCodex共通開発規程・Sub Agent・Skills・設定テンプレートをGitで管理するリポジトリです。

## 対象環境

- Windows 11を標準とします。その他OSは個別指定時に対応します。
- ローカルCodex（CLI・IDE拡張・デスクトップアプリの対応機能）が対象です。クラウド環境で同じ設定が有効になるとは限りません。
- インストーラー、自動インストール・更新・アンインストール機構は本リポジトリの作成対象外です。
- 既存Codexと必要な開発ツールはユーザーが準備します。正式対応版は対象PCで確認してください。

## ディレクトリ構成

| パス | 内容 |
| --- | --- |
| AGENTS.md | グローバル規程の入口 |
| policies/ | 全案件共通規程 |
| languages/ | 言語別規程 |
| frameworks/ | 技術別規程 |
| domains/ | 用途別規程 |
| config.toml | 既存設定への手動マージ用テンプレート |
| agents/ | 承認済み13種のSub Agent定義 |
| skills/ | 承認済み13種のSKILL.md |
| templates/ | 共通・言語・技術別・作業状態のテンプレート |
| DRAFT.md | 残件・未検証事項。指示として使用しない |
| CHANGELOG.md | 変更履歴 |

## 手動導入（Windows 11）

1. Gitで本リポジトリを任意の管理用ディレクトリにcloneします。既存cloneがある場合は変更を確認して利用します。
2. Codexを終了し、対象PCのCODEX_HOMEを確認します。未設定時は通常、ユーザーホーム配下の .codex です。既存設定・規程・Agent・Skillsは必要に応じてバックアップしてください。
3. AGENTS.md、policies/、languages/、frameworks/、domains/、templates/をCODEX_HOMEに手動配置・統合します。既存同名ファイルは内容を比較し、無断で上書きしません。
4. agents/の13個のTOMLをユーザー共通Agentディレクトリ（通常CODEX_HOME/agents/）に配置します。
5. skills/の各ディレクトリをユーザー共通Skillsディレクトリ（現行仕様はユーザーホーム/.agents/skills/）に配置します。同名Skillがある場合は競合を確認します。
6. config.tomlは丸ごと置換せず、既存のCODEX_HOME/config.tomlへ承認済み設定だけを手動マージします。既存の認証・MCP・モデル指定・プロファイル等を保全します。メインAgentのmodel/model_reasoning_effortは本共通設定で指定しません。
7. AGENTS.override.mdが存在する場合はグローバルAGENTS.mdの読み込みが変わるため、適用される指示を確認します。勝手に削除・変更しません。
8. Codexを再起動し、以下の導入確認を行います。

認証情報、既存セッション、個人設定を本リポジトリにコピー・commitしないでください。規程管理ルートは導入後のCODEX_HOMEです。個別MarkdownはAGENTS.mdから明示的に読み込む指示であり、Codexによる自動再帰読み込みを保証するものではありません。

### 作業状態Hookの手動導入

`hooks/hooks.json`は、Hookを使用する各対象リポジトリの`.codex/hooks.json`へ手動で配置・統合します。このHookは対象リポジトリ内の`scripts/Invoke-StateHook.ps1`をGitルートから呼び出すため、ユーザー共通の`CODEX_HOME/hooks.json`には配置しないでください。対象repoの`.gitignore`に`.codex/state/`があることを確認し、既存の`.codex`設定は内容を比較して保全します。

対象プロジェクトをCodexで信頼した後、CLIの`/hooks`でイベント、Windows用コマンド、実行時間を確認し、Hook定義の内容を確認してから手動で信頼します。CodexのHook trustは変更された定義を再確認させる仕組みです。未確認のHookを自動信頼する操作は行いません。PowerShell 7 (`pwsh`) とGitが利用できる必要があります。

## 共通設定

config.tomlではworkspace-write、on-request、ネットワーク許可、Sub Agent最大同時6、公式OpenAI Docs MCPを指定します。メインモデルはユーザーが選びます。Sub Agentはgpt-6-lunaと担当別low/medium/highを個別TOMLで指定します。

現行CodexではSub AgentのSandbox・承認は親の設定を継承します。個別TOMLで別のread-only Sandboxを強制することはできません。reviewer/securityReviewer/researcher等には書き込み禁止の指示を設定し、統括が対象commitや変更の有無を確認します。指示による制約はOSレベルの技術的な強制ではありません。厳密な強制が必要な案件で実現できなければ、未検証事項として報告し無断で必須検証を省略しません。再委譲禁止もAgent指示による制約です。

設定キーの対応状況、Windows Sandboxの実装選択、モデル利用権限等はインストール済みCodex版と端末環境に依存します。未対応設定を無断で代替・緩和しないでください。

## 導入確認

CLIが使用可能な場合の例:

```powershell
codex --version
codex mcp list
```

Codexを対象案件の作業ディレクトリで起動し、読み込んだAGENTS.mdと共通・該当個別規程の一覧を報告させます。Skill一覧（CLIの場合 /skills）と13種のAgentが認識されること、指定モデル・推論が実際に適用されることを確認します。独立reviewerの試験は読み取り専用で、指定モデル・推論・対象commitと結果を記録します。既存ユーザーの作業やデータを変更しない隔離した試験案件で確認してください。

導入済みPCのCodex起動・権限・Agent実行・Skills発火・MCP接続、各種ツール設定の実検証は別途必要です。未確認の環境を検証済みとして扱いません。

## 共通テンプレート

templates/README.mdの手順に従い、案件の使用技術に必要なファイルだけを選択し、既存設定と統合します。@...@変数は案件開始時に解決します。各ビルド・テスト・静的解析の版・設定は選定した対象環境で確認します。全ファイルの一括上書き・自動整形は禁止です。

## Gitによる更新・管理

リポジトリの履歴・commitを版の基準とし、ユーザーが更新を判断します。別の自動更新機構やインストーラーは提供しません。更新時はGitで対象commitの差分を確認し、既存Codex設定を保全して必要な部分を手動反映します。必要なら旧commitのファイルを参照して個別に復旧します。履歴書換えや既存設定の無断削除は行いません。各開発案件のSemVer等の既確定規程は変更しません。

## 公式資料

- [AGENTS.md](https://developers.openai.com/codex/guides/agents-md)
- [Sub Agents](https://developers.openai.com/codex/subagents)
- [Configuration Reference](https://developers.openai.com/codex/config-reference)
- [Skills](https://developers.openai.com/codex/skills)
- [OpenAI Docs MCP](https://developers.openai.com/learn/docs-mcp)
- [GPT-6 Luna](https://developers.openai.com/api/docs/models/gpt-6-luna)

## 作成状況

規程、Agent、Skill、共通設定、言語・技術別テンプレートを管理しています。検証は
[試験設計](docs/testDesign.md)、[環境記録](docs/verification/environment.md)、
[実機試験手順](docs/verification/manualHookTest.md)を参照してください。
候補コミットの自動検証結果は対応する CI Artifact で確認してください。候補 `f56e74b8eb63ad3a9924d3f0706bb5286f1df875` の独立受入結果は[環境・受入記録](docs/verification/environment.md)に記録しています。DRAFT.mdは未完了事項を管理し、最終候補では空ファイルにします。T12以降の全規程整合性検証・最終レビュー・手動リリースは[タスク一覧](docs/tasks.md)および[リリース前チェックリスト](docs/releaseChecklist.md)に従います。

受入証拠v5の完全性、候補別の試験範囲、追跡制約は[受入証拠v5照合記録](docs/verification/acceptanceEvidence-v5.md)に記録しています。受入担当のPASS報告と、取得できなかった個別メタデータは区別しています。[v3照合記録](docs/verification/acceptanceEvidence-v3.md)は過去の記録です。

候補 `5b5b22693d6ed923d1e0b6df2f0890ce47ffe382` のCI Run `50519803093` で生成したテンプレート別証拠は[ファイル別証拠対応表](docs/verification/templateEvidence-50519803093.csv)に記録しています。対応表はこのCI候補の測定結果であり、後続の文書変更を含む候補の検証結果ではありません。
## 本リポジトリのリリース前検証

MyCodexAgent自体の全規程整合性検証はSol High、最終独立レビューはAstra Highが担当し、問題がないことをリリース条件とします。一般開発案件のLuna High独立レビュー規程は変更しません。残作業と検証条件は[リリース前チェックリスト](docs/releaseChecklist.md)を参照してください。

一般公開する成果物は未検証項目が1件でも残る場合リリース不可とします。非公開版では必須機能の未検証を認めず、任意機能のみ制約明記で許容します。実機検証はCodexが可能な範囲を担当し、手動操作が必要な部分はユーザーが担当します。

## 最終実装仕様

Windows 11 x64ネイティブのCodex CLI・デスクトップアプリを対象とし、IDE拡張は共通対応機能に限定します。候補 `f56e74b8eb63ad3a9924d3f0706bb5286f1df875` はWindows 11 Pro x64 build 26300、Codex CLI 0.178.0を含む受入環境で合格報告を受領しました。これは当該受入環境の記録であり、未試験のCodex版への互換性範囲を保証しません。正式対応・公開はT12/T13のレビューと利用者の手動リリース後です。WSLは個別指定時のみ、クラウドは保証外です。初回正式リリースはv1.0.0を予定し、GitタグとGitHub Releasesで管理します。詳細な承認済み仕様は[最終実装仕様](docs/finalImplementationSpec.md)を参照してください。

## 実装引き継ぎ（開発者向け）

残作業の実装は[タスク一覧](docs/tasks.md)、検証は[テスト設計](docs/testDesign.md)を参照してください。全規程整合性検証は[Sol High指示書](docs/consistencyReview.md)、最終独立レビューは[Astra High指示書](docs/finalReview.md)に従います。DRAFT.mdは未完了作業のみを管理し、承認済み仕様・変更履歴とは分離します。
