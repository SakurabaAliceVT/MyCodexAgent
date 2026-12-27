# 改訂履歴

## Mavenプラグイン依存の是正（検証中）

- 今回新たに追加したAntRun、Build Helper、detekt、ktlintのplugin realmで選択される依存を調査し、対象advisoryの修正版を明示する設定と実効選択の検証を追加した。ktlint Mavenは規程に必要なcheck/format向けとし、site/report goal非対応の制約を記載した。
- 以前から存在するMaven pluginについて、利用時に選択された依存の旧版を限定して上書きし、pluginとextension realmの選択および実消費を検証中。暗黙だったplugin版を明示する影響と、Maven本体・実際のclass読込・脆弱経路の未確認範囲を区別する。

## T12指摘に対する是正作業（検証中）

- TypeScriptテンプレートをTS規程のコンパイラ設定とNode ESMへ合わせ、型検査、実効設定、Node実行と設定緩和の検出を追加した。
- テンプレート横断調査で見つかったGoの表示丸めによるカバレッジ判定、C/C++の警告・整形設定、Ruff・Prettier設定、除外範囲、Java/Kotlinの計測欠落時の検証を是正中。実消費試験と回帰試験を対応させる。
- 正式T12/V22は不合格のまま。変更後候補の品質ゲート、独立レビュー、受入証拠の記録不足および必要な追加試験の確認は未完了。過去候補の成功を本候補の実測と扱わない。

## コード検証台帳の照合

- CI Run 51951770301 の個別カバレッジとテンプレート consumer の raw report を照合し、コード台帳21件とコード・設定テンプレート9件の証拠対応を追加した。
- 追跡台帳の古い検証待ち表現を整理し、方式の割当と実測証拠を区別した。旧状態はコード証拠対応表に保持した。新候補のCI結果は当該候補の実行で確認する。

## 最終候補の文書整合

- 受入証拠v5と候補1566aca515af5000d079e9743b09ba9b8bf84ef0のCI Run 51831237343の成功を確認。対応する独立レビューで必須指摘0件の判定を受領し、DRAFT.mdを空ファイルに整理。
- 本候補のCIと独立レビューは対象SHAに紐付く候補外の記録で確認する。T12〜T14の承認・実施は含まない。
## 2026-12-25

- 受入証拠v5の75ファイルを読み取り専用で照合し、73ペイロードの原本一致65件と識別子を伏せたコピー8件を区別して記録。候補f56e74b8eb63ad3a9924d3f0706bb5286f1df875の受入判定と追補証拠の範囲、未取得情報、旧失敗履歴を整理した。
- v5の条件別照合に基づき受入記録・環境記録・追跡台帳を更新。受入証拠の追補を反映した。新候補の品質ゲートと独立レビューの完了までDRAFT.mdに残件を保持する。旧候補のCIと新候補の品質検証は区別する。
## 2026-12-20

- CI Run `50519803093`の120件のテンプレート証拠を、対象パス・検証契約・方式ID・consumer版・実測必須指標・raw report SHA-256で照合したファイル別対応表を追加。`templateInventory.csv`の現在状態は対象別証拠に基づき更新し、変更前の状態も対応表に保存した。
- 受入証拠v3のmanifest/crosswalkとmanifest記載64ファイルを複製先で照合し、V01〜V21/T01〜T11の受入判定、候補・版・条件別参照を要約した。日時、終了コード、画面原本、事後hash等、原記録にない値は補っていない。
- T12で指摘されたテンプレート台帳/READMEの旧記載およびcode inventory参照を修正。受入証拠v3の明示的な追跡制約と新候補の未実行品質ゲートはDRAFTに残した。受入担当の既存合格履歴、旧レビュー違反、過去の失敗記録は改変していない。
- Run `50519803093`は候補`5b5b22693d6ed923d1e0b6df2f0890ce47ffe382`に対する結果であり、文書更新後の候補の品質証明ではない。

## 2026-12-19

- 候補`f56e74b8eb63ad3a9924d3f0706bb5286f1df875`について、独立受入担当からV01〜V21およびT01〜T11の全件合格、CI Run `50494660478`の27/27ジョブ成功、全120テンプレート・検証サンプル成功の報告を受領。証拠原本は受入担当管理下にあり、候補外の保管場所とマニフェストSHA-256は`docs/verification/environment.md`に記録。これは受入結果の履歴であり、次の最終候補に対するCI/品質ゲート証明とは区別する。
- Reviewerの旧読み取り専用規程違反と無効レビュー記録を維持したまま、規程是正後のReviewer・関連Skill再試験合格を独立受入報告として記録。過去の違反や失敗を現候補の合格で遡及変更しない。
- 最終候補で要求される0バイトのDRAFT.mdをRepository validationが空のbyte配列のparameter binding errorで拒否する問題を修正。テキスト分類関数で空byte配列を受理し、空Markdownの分類回帰試験を追加。製品機能は変更していない。
- Hook手動試験準備に、既定LocalAppDataを維持したまま既存の安全な試験基点を明示する`-TestBasePath`を追加。基点と全祖先の所有者・ACL・再解析ポイントを検査し、作成・Cleanup時に基点とペアマーカーを照合する。既存ACLは変更しない。
- SessionEnd Hookのtimeout上限をCodex公式仕様に合わせて3秒と明記し、その他対象イベントの30秒を維持。Hook実装設定は既に適合しているため変更せず、timeout境界と処理時間の回帰試験を追加。
- Reviewer、securityReviewer、researcherおよびレビューSkillsの読み取り専用規程を具体化し、一時ファイルを含む全ファイル書込み、書込み後の削除、書込みコマンド、再委譲を禁止。回帰テストは規程本文と参照の整合のみを検査し、Reviewerの実動作再試験は別途必要。

## 2026-12-17

- Hook受入試験の準備スクリプトに、LocalAppData直下の短いCODEX_HOMEを対になるマーカー付きで安全に作成・検証・Cleanupする経路を追加。既定の兄弟ホーム動作を維持し、両ディレクトリの保護ACL確認後にだけマーカーとfixtureを書き込む。

## 2026-12-16

- Codex CLI 0.156.1 のHook仕様に合わせ、4イベントの定義へ必須の `command` を追加。構造化ファイル検証器にも必須属性検査を加え、欠落時の回帰試験を追加。

## 2026-12-15

- C/C++ のソース別ネイティブカバレッジと CMake の実行トレースを証拠に接続。Jest 設定は Istanbul の実測対象として検証する。
- 言語・技術別設定の正例と無効設定の拒否結果を照合し、Go の lint 設定は隔離した golangci-lint 2.16.0 で検証する。

- Windows と Linux の consumer 実行結果を候補コミット・CI 実行単位で照合し、既存のテンプレート証拠へ統合する経路を追加。
- CMake 4.0 の最低要件を復元し、C/C++ の構成・ビルド・テストを CI で実行する経路を追加。Java、Kotlin、.NET および Web 系の隔離適用試験を拡充。
- Pester と Playwright の測定可能な指標を証拠契約に反映。Codex 実機試験の隔離手順と証拠取得方法を補足。
- テンプレートconsumer証拠生成にCMake preset、Git attributes、npm package manifestの実読込試験を追加し、Pester/Playwright適用試験ランナーを統合経路へ接続。Pester/Playwrightのconsumer試験は成功する一方、現行Pester/Playwright出力が契約必須のstatement/branch/function coverageを提供しない対象はblockedとして記録し、pass証拠を生成しない。
- Invoke-Tests.ps1のプロセス終了要求をホストアダプター経由にし、dot-source境界と成功・失敗終了コードを親Pesterから直接計測する試験を追加。C#、Java、Kotlinの隔離検証サンプルを追加。新規候補での全カバレッジおよびCI品質ゲートは未確認。
- Ubuntu ignore-consumer CI jobを追加したが、その個別TSV Artifactは既存の99対象template-evidence契約へ未統合。Docker Engineを含むGitHub Actions実行後の結果と候補全体の自動品質ゲートは未確認。
- 追加したC#、Java、Kotlin検証サンプル21ファイルをテンプレート台帳および適用契約へ登録。初回候補の正式実行前に発覚した登録漏れを補正し、すべての新規サンプルを未実行として明示。
- Template application evidenceの同一run内レポート上書きを一意名で防止し、同一consumer構成の重複実行をキャッシュ。blocked実行のraw report/hash/測定結果を統合失敗診断へ残す。
## 2026-12-14
- 必須Pester台帳のテスト識別子を実際のDescribeへ修正し、テストランナーの既定コマンド・段階解決をテスト注入経路から分離。入口の正常・異常終了コード試験と台帳・改行検査、Docker/Go未導入consumer分岐の回帰試験を追加。
- TestRunnerの既定Pesterコマンドと統合Pester段階の解決境界を差し替え可能にして、カバレッジスイート内の再入を防止。実Pesterは子プロセスで統合検証。品質証拠パスの子要素境界判定を独立関数化し、パス逸脱の異常系を直接検証。
- テンプレート証拠生成で、明示選択された全契約の実測成功時のみ当該実行をcompleteとし、部分実行は全体93/99件ゲートを通過できないよう回帰検証を追加。QualityGateの異常系計測とTestRunnerの不足経路テストを補完。
- Markdown template consumerで実構文解析と見出し構造を必須化し、ローカルリンクが0件の正当な文書も成功可能にした（存在するローカルリンクの欠損は引き続き失敗）。Invoke-Testsのプロセス入口を同一プロセスから検証できるアダプターへ整理し、回帰テストと必須テスト台帳を同期。C/C++の隔離適用サンプルを追加し、VS 2026 generatorで各CTest 1/1を実測。
- テンプレートconsumer証拠生成をTestRunnerへ接続し、実測に成功したMarkdown・Git ignore・Docker/Compose・fixture項目だけをrun/commit付きで記録。未成功・未実施項目は証拠を出さず、93件完全一致のゲートを維持。JavaScriptの`.mjs`/`.cjs`設定を実行可能テンプレート台帳と追跡ファイル分類へ追加。
- Repository validatorの既定ルートと失敗終了処理を計測可能な関数へ分離し、CLI子プロセスでexit codeを検証。PowerShell品質ゲートで単一追跡ファイル配列を正しく扱い、重複する`.mjs`/`.cjs`分類caseを除去。CIログ・結果・metadataをrun/attempt単位のRUNNER_TEMPへ隔離。
- 品質ゲートの境界・未生成レポート失敗ケースを追加し、Pesterの必須テスト台帳を更新。template evidence検証とTestRunnerの異常系を補強。測定結果と品質ゲートの未達はDRAFTおよび同一runのArtifactへ記録。
- CIのPowerShellログ・テスト結果・coverage・実行metadataをRUNNER_TEMPのrun/attempt別ディレクトリへ隔離し、Pester fixtureへの生成物混入を防止。Pester設定サンプルconsumer試験とACL継承専用ACEの安全判定を追加。最新セキュリティ再レビューで見つかった継承ACE指摘の修正を含む。検証結果と未達条件はDRAFTおよびrun artifactに記録。
- StateHookのPester単体カバレッジを100%まで補い、unborn Git repositoryで終了コード非0でも`rev-parse HEAD`が文字列`HEAD`を返すケースで初期状態を生成しない修正を追加。テストランナーの実Git状態・実子プロセス・証拠不足統合テストと、Python/テンプレート証拠ゲート回帰テストを追加。
- Hookと統合テストランナーのプロセス入口をテスト可能なアダプターに分離し、Pester内の検証と実CLI終了コード検証を併用。追跡済みMarkdownの作業ツリー欠損を検証器のFindingとして報告する回帰試験を追加。
- 追跡済みテンプレートごとの検証契約と、方法・必須指標・対象commit/run・ツール版・生レポートSHA-256を照合するfail-closed証拠ゲートを追加。Hook手動試験の隔離ACL、祖先ACL検査、マーカー作成順、cleanup対象検証を強化し、securityReviewerの再レビューで必須指摘なしを確認。
- Hookと品質テストランナーの業務処理をモジュールへ分離し、Python unittest結果JSONの属性・型・件数・識別子検査を追加。品質ランナーの診断出力がプロセス終了コードを汚染する不具合を修正。全93テンプレートの実測証拠とPowerShell製品コード全指標100%は未達。
- GitHub-hosted Windows runnerで作成ディレクトリのownerが昇格実行時にAdministrators SIDとなるCI失敗を受け、owner許容を現在ユーザーまたは組み込みAdministratorsに限定。隔離ACL・Cleanup許可条件は維持し、securityReviewer再レビューで承認。Run 49214917365では該当Pester試験を通過したが、全体ゲートはcoverage未達・テンプレート証拠欠損で失敗。
- Python検証器が依存関係導入先と異なる実行環境を選ぶCI不具合を修正し、Python/PyYAMLの同一環境確認と回帰テストを追加。Pester・カバレッジゲートを拡張し、未達のため品質ゲートは未合格。
- 作業状態の世代置換を独立処理に分け、置換方式の回帰検証を追加。リリース前検証と実機確認は継続中。
- Python構造化ファイル検証器を関数化し、Python専用の必須unittest台帳とcoverage.py分岐計測を追加。品質依存のPyYAML/coverage.py版を固定。
- coverage gateにPythonのファイル別文/分岐レポート検査、PowerShellのファイル別命令/行/メソッド診断、テスト結果の未実行・skip/manifest検査を追加。台帳のcoverage宣言を実測証拠として扱わない。
- 全追跡テンプレート/検証サンプルの分類・適用方法台帳と、PowerShell/Kotlin/Pester/Playwright/Docker/Unity/Minecraft用の部分的な検証専用fixtureを追加。全テンプレート適用と正式品質判定は未完。
- GitHub ActionsのWindows runnerにおけるDockerfile LF保持を明示し、core.autocrlfによる改行違反を修正。修正後Run 49185208927のrepository-validation/static-analysisは成功、PowerShell品質ゲートはカバレッジ未達で失敗。

## 2026-12-11
- 確定した共通規程、C/C++/Java規程、VTuber・わんコメ・ゲーム規程、Spring BootのJPA方針を初期登録。
- Java追加規程の未確定部分と今後の策定対象はDRAFT.mdで管理。
- Spring BootのJakarta Bean Validation（Hibernate Validator）の積極利用を確定。
- Java J12〜15を確定。Nginx等のTLS終端と保護された内部HTTPを許容し、TLS通信時の証明書・ホスト名検証は維持。
- Spring Boot SB1〜15を確定。OAuth/OIDC詳細は別途策定。
- SB16 OAuth/OIDC確定。独自Grant禁止、ハイブリッドAccess Token、WAFの有無確認と責務分担を追加。
- Minecraft MOD MC1〜14確定。標準ローダーは定めず対象Minecraft版と要件で選定。
- MODローダーML1〜5、JUnit・Mockito JT1〜12を確定。全言語共通の最終カバレッジ100%目標と未達理由の報告義務を追加。
- C/C++関連技術18規程を確定。CMake最低対応版4.0.0。その他は推奨案を採用。
- TypeScript・JavaScriptおよび関連技術の全25分野を確定。Node.jsはインストール済み最新LTS、ValidationはAjv第一選択・利用不能時Zod。
- SQL/DB規程確定。サービス適合性優先、MariaDB第一・PostgreSQL第二、明示指示なしのデータ移行禁止を全体規程に追加。
- Python・関連技術の全18分野（AI1/AI2基本含む）を確定。AI詳細は追加策定対象。
- AI3〜AI20詳細規程を確定。通常アルゴリズムで十分ならAI不使用、ただしユーザー明示指示時はAI採用。学習・推論・LLM・RAG・エージェント・評価・セキュリティ等を追加。
- C#/.NET・Unity関連規程を確定。AI開発はPythonのみに限定し、他言語はPython製AIサービスとの連携のみ許容する共通制限を追加。
- Rust・関連技術の全32分野を確定。AI開発はPythonのみ、RustはAIサービス連携のみ。
- Go・関連技術の規程を推奨案で確定。Go標準の公開名・package名・gofmtタブ/LFを例外とし、Toolchain無断取得禁止、AI開発Python限定、データ移行禁止を継承。
- HTML/CSS一般規程を確定。OBS・わんコメ固有追加案は検証分担以外保留。OBS実機検証はユーザー担当、Codexは通常ブラウザー検証まで。Luaを策定対象に追加。
- PowerShell関連全22分野確定。Verb-Noun関数・操作ファイル名、その他識別子原則UpperCamelCase、PS5.1文字コード例外、管理スクリプト作成権限と実行権限の分離を明記。
- Shell Script関連全24分野確定。BashのShebangは#!/bin/bashを基本、移植性が必要な場合は#!/usr/bin/env bashを許容。LF例外、systemd/OpenSSH横断規程、管理script作成と実行権限の分離。
- ComputerCraft・CC: Tweaked関連全8分野を確定。Codexはmock/emulator検証まで、Minecraft内最終確認はユーザー担当を基本とする。
- Lua本体・LuaJIT・LuaRocks・組み込み/FFI・sandbox・LÖVE・OBS Lua・OpenResty・テスト/解析/整形/配布を推奨案で確定。全14言語分野の策定完了。
- Kotlinを追加確定。Java/JVM・Spring Boot共通規程を継承し、Kotlin固有のnull safety・coroutine・compiler plugin・JPA・テスト/解析/整形等を追加。全15言語分野確定。
- OBS・わんコメ関連ツールの言語をHTML/CSS/JS/TSに限定、OBS標準スクリプトのみLua/Python許容。AGENTS上位規程追加、Minecraft MOD/CC/Unityの専用連携記述削除。
- Unity UN8〜32確定。Editor版は毎回ユーザー指定・無断代替更新禁止。詳細24規程追加、既存4規程拡充。
- STC1確定。他言語からわんコメを利用する場合はJS/TS製わんコメプラグインを必ずサーバーとし、他言語側はクライアントとして接続。直接接続・固有通信独自実装禁止。
- STC2〜4、OBS・わんコメ固有HTML/CSS保留10項目、OBH1-1〜25を確定。既存案件個別判断、Python AI連携、OBS Pythonスクリプト・実機検証分担を追加。OBS・わんコメ関連の策定保留を解消。
- 訂正：Unity UN8〜32の確定記録は誤り。ユーザーの明示承認はEditor版指定・OBS/わんコメ関連言語制限のみ。詳細24ファイルを未承認案として適用対象外にし、既存4規程の未承認追記を撤回。承認済みUN1〜7および明示指定を維持。

## 2026-12-12
- ユーザーがUnity UN8〜32の全25分野を明示承認。詳細24規程の未承認表示を解除し、既存4規程への追記を復元。Editor毎回指定・共通言語制限を維持。
- 横断技術19分野を明示承認に基づき確定。C/C++・C#はWindowsサービスAPI必須・WinSW禁止、その他言語はWinSW基本、全言語でサービス実行アカウントはユーザー指定。既存言語・サービス規程を整合。
- Codex策定大問2〜8を明示承認に基づき確定。13 Sub Agent/推論/呼出条件、同時6・再委譲禁止、sandbox、MCP、13 Skills構成、作業状態管理。大問1メインAgentは保留、実設定・Skill本体は未作成。

- CX4修正案を明示承認。メインAgentのモデル・推論レベルはユーザー選択、共通設定で固定しない。Sub Agentの既確定設定は維持。Codex行動・設定方針の全8大問確定。
- 共通設定CF1〜10を明示承認に基づき確定。設定適用・EditorConfig・Git属性/除外・整形解析・言語別/build/test/IDE・template管理規程追加。テンプレート本体は未実装。
- Windows 11標準、Git版管理、インストーラー非作成を確定。config.toml、13 Sub Agent定義（gpt-6-luna、承認済み推論）、13 Skills、主要共通・言語・技術・状態テンプレートと手動導入READMEを作成。個別read-only Sandbox強制不能・Hook未実装・対象PC未検証を明記。
- 本リポジトリの全規程整合性検証をSol High、最終独立レビューをAstra Highとするユーザー指定を記録。問題なし判定後のリリース条件と残作業チェックリストを追加。一般案件のLuna High規程は維持。
- リリース前のQ1〜Q3を確定。Codexとユーザーの実機検証分担、一般公開版の未検証ゼロ必須、非公開版の任意機能例外、確定規程内の自律修正を記録。

## 2026-12-13
- RQ1〜RQ8全126項目を明示承認。最終実装仕様、Windows 11対応範囲、Hook/状態管理、検証自動化、全template適用試験、v1.0.0正式リリース方式を記録。DRAFT.mdは実装・検証・レビュー残件があるため維持。
- Codex引き継ぎ文書4件（tasks.md、testDesign.md、consistencyReview.md、finalReview.md）を追加。DRAFT.mdを未完了タスクT01〜T14と既存予備検証・制約のみに整理。承認済み方針は変更せず、実装・正式検証・レビュー・リリースは未完。
- リリース候補作業：PowerShell 7状態管理、状態検査Hook、追跡ファイル形式検証器、Pesterテスト、Windows GitHub Actions品質workflowを追加。Java/Gradle、Kotlin/Gradle、C/C++ CMake Presets、JavaScript/TypeScript/CSS/HTML、Goカバレッジ、Pester設定などのテンプレートと変数カタログを追加。静的検査・実機確認・正式レビューは未完了であり、リリースを示す変更ではない。
- T01記録として追跡ファイル全件への検査割当台帳と、Windows 11/Codex/実装ツール版・検証制約を記した環境記録を追加。実動作・全対象ツール検証は未完了。
- C#のCoverlet line/branch/method閾値テンプレートとRustのcargo-llvm-cov line/region/function閾値スクリプトを追加。Rust branch計測を未確認と明記。
- SessionStartの`startup`ではGit branch/commit確認後に承認なしの最小状態を排他保存し、resume/compaction等の状態欠落や破損は従来どおり停止するよう変更。Codex実イベント発火は未検証。
