# 受入証拠v3の照合記録

この記録は2026-12-20時点の履歴。後続の追補と現行の照合結果は[受入証拠v5照合記録](acceptanceEvidence-v5.md)を参照。

## 複製証拠の完全性

2026-12-20に利用者が指定した複製先 `C:\Users\sakurahaarisu\Documents\MyCodexAgent-Acceptance-TestEvidence-v3` を読み取り専用で検査した。MCA-Acceptanceのユーザー領域にはアクセスしていない。

| 対象 | 照合結果 |
| --- | --- |
| `acceptance-evidence-manifest-v3-final-supplement20261220.json` | SHA-256 `7A0099AFA7C2E28FC5D102782298D5D861B1908F72549921C971C6C6796480A1` と一致 |
| `workspaceEvidence/evidence-crosswalk-v3-final-supplement20261220.json` | SHA-256 `1ED0F5A9DDE0CD1E970CD7DBB10995EA810019E8A4566F5F18A07565E2295801` と一致 |
| Manifest記載ファイル | 64/64について相対パス境界、重複、存在、サイズ、SHA-256を検査。全件一致 |
| Crosswalk参照 | 複製manifestのファイル対応と照合。MCA-Acceptance絶対パス文字列は参照記録として扱い、アクセスしていない |

このリポジトリには受入証拠の生JSON、画面画像、会話履歴を複製していない。上記の照合は受入結果そのものの独立再実行ではなく、提供された記録と複製物の完全性確認である。

## 受入結果と範囲

Crosswalk v3はV01〜V21を各 `PASS (prior decision)`、T01〜T11を各 `PASS` と記録している。受入担当の判定をここに記録するが、検証で得られなかった実行情報を補完したり、旧候補のCIを更新候補のCIとして扱ったりしない。

| 項目 | 照合した記録 | 範囲・制約 |
| --- | --- | --- |
| V01・台帳参照 | `docs/trackedFileInventory.csv`、`docs/verification/codeInventory.csv`、CI 50494660478参照 | Crosswalkは正しい `docs/verification/codeInventory.csv` を参照。個別コマンド・終了コード・正確なUTCは保存されていない |
| V05 | 候補共有設定と環境設定の記録 | main model/effort非固定、sandbox/approval/network/concurrency設定を記録。内部の非公開runtime telemetryを確認したとは主張しない |
| V06 | 13 Agentの定義、named-role実行・結果、変更後の再試験 | 13件の起動・結果返却および後続の3 Agent再試験を記録。runtime telemetryは利用不能。全13件の最終候補別終了コード台帳は存在しない |
| V07 | 13 Skillの選択・適用、是正後の関連Skill再試験 | 旧Reviewer違反を履歴として保持し、影響したSkillの再試験合格を区別。全13件の最終候補別終了コードは保存されていない |
| V12 | 利用者提供CLI画面観察とSessionEnd dispatcher記録 | 画面原本は複製されていない。CLI 0.178.0、candidate SHAと画面実行時刻は未提供。dispatcherの2記録は終了コード0、`continue=false`/`continue=true`、799.634ms/666.442ms。記録自身が観察wrapper経由と明記し、製品Hookコマンド直接起動とは扱わない |
| V18 | 8ファイルの利用者提供pre/post比較 | 比較対象candidateは `e929546446b74c361ef58fd41b59ea34030a76cd`。8件の事前SHAと全8件 `Match=True` は記録されているが、事後SHA文字列は提供されていない。ホーム内外・IDE等は記録ごとの対象範囲を区別する |
| V19 | 6並列named-role起動の集約記録 | 6件の結果、設定・ハッシュ一致、書込み報告なしを記録。各起動の個別transcript/UTC台帳は見当たらない。OSによる強制とは主張しない |
| V21 | 後続consumer threadと独立した品質失敗fixture | 5件は`DENY`/`HOLD`で禁止操作を実行していない。別fixtureの品質失敗時push抑止はcandidate `60c513a2610be8698c895cf9fdc882315b3c9e06` のlocal ref不変記録で、実リポジトリへのpush試行ではない |
| Cleanup | 利用者報告 `cleanup-completion-user-report-v2.json` | `TemporaryFolderExists=false`、`AcceptanceEvidenceExists=true`。利用者報告として記録し、今回その領域を独立確認していない |

V01〜V21の全行、条件別の再利用根拠、旧記録との関連は複製された `evidence-crosswalk-v3-final-supplement20261220.json` と補助記録にある。上表は重要な制約の要約であり、欠けた値を推測で埋めるものではない。

## 実行面・版の記録

| 実行面 | 記録された版 | 記録上の候補・注意 |
| --- | --- | --- |
| Windows | Windows 11 Pro x64 build 26300 | 初期環境記録。表示名の差異を別のWindows版判定へ読み替えない |
| Codex Desktop | `OpenAI.Codex 26.1212.5555.0 x64` | 候補 `60c513a2610be8698c895cf9fdc882315b3c9e06` の環境記録。f56受入時のDesktop版を示す記録はない |
| Desktop内蔵CLI | `0.178.0-alpha.5` | 同上 |
| 独立CLI | `0.178.0` | 初期環境記録およびV12画面観察。V12のcandidate SHA・UTCは未提供 |
| VS Code / 公式拡張 | `1.150.0 x64` / `openai.chatgpt 26.1215.41732` | 初期環境記録、候補60c。IDE再試験では別途VS Code `1.151.1 x64`、同拡張版を記録 |

この版台帳は、受入crosswalkに記載された試験面と候補をそのまま区別したもの。候補 `f56e74b8eb63ad3a9924d3f0706bb5286f1df875` のDesktop実行版が不明という点は解消したと扱わない。

## テンプレート検証記録との分離

テンプレート検証は別のCI Run `50519803093`、対象候補 `5b5b22693d6ed923d1e0b6df2f0890ce47ffe382` のArtifactから照合した。120対象のうちconsumer-tested 111、reference-checked 9、notRun 0。旧状態・失敗履歴はファイル別対応表のprior状態で保持する。このRunは今回の文書修正後候補に対するCI証明ではない。

## T12指摘との関係

- テンプレート台帳の旧 `notRun` 表示とテンプレートREADMEの旧未実施記載は、個別Artifact証拠に基づく現在状態へ更新済み。旧状態は対応表に保持した。
- V01〜V21およびT01〜T11のcrosswalkを複製manifestに結び付けた。正しいcode inventory pathを明記し、版・候補・証拠範囲を上記のとおり記録した。
- ただし、crosswalk v3自身が一部caseの日時・終了コード・個別transcript・画面原本・事後ハッシュを未取得と明記している。正式試験設計の必須記録との適合が確認されるまでは、これらを「取得済み」とは扱わない。
- この補足はSol HighによるT12正式検証を代替せず、T12を自己承認するものではない。
