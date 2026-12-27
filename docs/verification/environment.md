# T01 実装環境・仕様確認記録

## コード検証台帳のファイル別照合

候補 1bd9a9698ed1218a6f20ce41c75773c72dbe9f91 の CI Run 51951770301、attempt 1 の Artifact を照合した。26/26 ZIP の SHA-256 が GitHub の digest と一致した。[コード証拠対応表](codeEvidence-51951770301.csv)は製品21件の PowerShell 18件の命令・行・メソッドと Python 3件の文・分岐を、個別レポートのパス、選択キー、ハッシュに対応付ける。PowerShell は Pester 6.3.0、Python は coverage.py 7.18.0 の実測値を使用した。

実行可能・設定テンプレート9件は同じ Artifact の個別 raw report と検証契約を照合した。application-quality 4件は試験と対象指標、consumer-configuration 5件は構文・consumer 読込・アサーションを確認した。後者の excluded は製品ソースカバレッジの対象外を表し、consumer 検証の免除を意味しない。旧状態と旧説明は対応表の prior 欄に保持する。

この対応表の対象 SHA と Run は過去候補のもの。文書変更後の候補の品質判定は、その候補自身の CI と Artifact を参照する。追跡台帳の assigned は検証方式の割当を表し、単独では実行成功を意味しない。

## 受入証拠v5の照合（2026-12-25）

候補 f56e74b8eb63ad3a9924d3f0706bb5286f1df875 のV01〜V21およびT01〜T11は、受入担当記録で21/21、11/11 PASS。指定複製先の75ファイル、73ペイロードを読み取り専用で照合した。原本一致65件と識別子を伏せた引き渡しコピー8件を区別する。版、イベント、証拠の制約と候補差分は[受入証拠v5照合記録](acceptanceEvidence-v5.md)を参照する。

受入の追補によってv3で未確定だった版・イベントの対応を確認した。旧記録は以下に履歴として保持する。候補ae87de6fa45f1924e7f7b3ed6c9072db7091f785のCI Run 50651531358は27/27成功、Pester 471/471、Python 69/69、計測可能カバレッジ100%、テンプレート120/120、静的解析Warning/Error 0。その後の候補1566aca515af5000d079e9743b09ba9b8bf84ef0のCI Run 51831237343は27/27成功、Pester 471/471、Python 69/69、計測可能カバレッジ100%、テンプレート120/120、静的解析Warning/Error 0。DRAFT空化を含む次候補の品質証明は新しいCIで取得する。

## 受入証拠v3の補足照合（2026-12-20、履歴）

受入証拠の複製先でmanifest指定64ファイルを読み取り専用で照合した結果と、原記録の追跡制約を[受入証拠v3照合記録](acceptanceEvidence-v3.md)にまとめた。manifest SHA-256は`7A0099AFA7C2E28FC5D102782298D5D861B1908F72549921C971C6C6796480A1`、workspaceEvidence内crosswalk SHA-256は`1ED0F5A9DDE0CD1E970CD7DBB10995EA810019E8A4566F5F18A07565E2295801`で、いずれも期待値と一致した。64/64ファイルについてパス境界、重複、存在、サイズ、SHA-256が一致した。MCA-Acceptanceのユーザー領域にはアクセスしていない。

Crosswalk v3はV01〜V21 21/21、T01〜T11 11/11をPASS（受入担当の既存判定）と記録する。一方、同じ記録が一部の正確なUTC、case別終了コード、個別transcript、画面原本、V18事後SHA文字列、f56時のDesktop版等は未取得と明記する。受入判定と追跡制約を併記し、欠けた値は補完しない。テンプレートRun `50519803093`の120件の検証は候補`5b5b22693d6ed923d1e0b6df2f0890ce47ffe382`に紐付く過去CIであり、この文書変更後候補の結果ではない。

## 以前に受領した受入報告（v2、履歴）

### 当時報告された候補 `f56e74b8eb63ad3a9924d3f0706bb5286f1df875`

受入担当から、候補 `f56e74b8eb63ad3a9924d3f0706bb5286f1df875` に対してV01〜V21が21/21 PASS、T01〜T11が11/11 PASSとの最終報告を受領した。これは独立受入担当の結果であり、下記に残る過去候補の試験記録を遡及的に合格へ変更するものではない。

- CI Run `50494660478`: 27/27ジョブ成功。Pester 471/471、PowerShell・Pythonの計測可能カバレッジ100%、静的解析Warning/Error 0件、テンプレート・検証サンプル120/120成功。
- 実機受入: 全13 Agent、全13 Skill、状態管理の基本10件・追加境界4件、V18のホーム内外導入/更新/競合/rollback試験が合格。V12 SessionEndは実Codex dispatcher経由で`continue=true`、終了コード0、666.442msと報告された。診断wrapperによる試験と製品コマンドによる試験は受入記録上で区別されている。
- 実行環境としてWindows 11 Pro x64 build 26300およびCodex CLI 0.178.0が報告されている。Desktopを含む実機試験は合格報告を受領したが、この記録作成時点でDesktop個別の実行版文字列は報告本文に含まれていない。未提示の版を推定しない。
- 受入担当が保管する証拠は`C:\Users\MCA-Acceptance\Documents\MyCodexAgent-Acceptance-TestEvidence`にあり、14ファイルの存在・サイズ・SHA-256を受入担当が確認済みとの報告を受領した。主要ファイルは`final-acceptance-f56e74b8.json`、`evidence-crosswalk-f56e74b8.json`、`acceptance-evidence-manifest-f56e74b8.json`。マニフェストSHA-256は`34EF71A69088228AA4314722C3D9EACC52D25FA1E37150A0D904553D0FF0F1D0`。受入ユーザー領域にはアクセスせず、原本の再ハッシュや各JSONの直接検査は実施していない。
- 受入担当は条件別対応表と候補差分を確認し、製品機能・設定・Agent/Skill・Hook・テンプレートに影響する差分がないため、今回の最終候補に追加の手動実機試験は不要と判定した。今回の`QualityGate.psm1`変更は、0バイトのDRAFTをRepository validationが受理できるようにする検証器修正であり、候補に対する自動品質ゲートは新commitで再実行する。受入済みの製品実動作証拠を再利用する理由は、製品対象のtreeが受入候補と同一であることと、受入担当の条件別対応表・差分判定に基づく。
- Reviewerの過去の読み取り専用規程違反と、その時点のレビュー無効判定は履歴として保持する。規程是正後のReviewerおよび関連Skillの再試験は、今回の受入報告で合格と区別して報告された。
- T12でV01〜V21の個別原記録、Desktop実行版、証拠対応表の更新を求められた。受入担当から更新証拠を受領するまでは不足値を推測しない。現行の受入まとめとマニフェスト情報は受領報告として保持し、原本未確認の注記も維持する。

以下の環境・測定記録は、特記がない限り過去の調査または過去候補に対する履歴であり、現在候補の実測値として再利用しない。

## 候補 `5b5b22693d6ed923d1e0b6df2f0890ce47ffe382` のCIテンプレート証拠（Run 50519803093）

- GitHub Actions Run `50519803093`: 27/27ジョブ成功。`repository-validation`、`static-analysis`、各Windows/Linux template consumer、`powershell-tests`、`required-checks`が成功した。
- `quality-50519803093-1-powershell-tests` Artifact内の`template-evidence.json`はschemaVersion 1、status `complete`、target commit `5b5b22693d6ed923d1e0b6df2f0890ce47ffe382`、runId `50519803093-1`、worktreeHead一致、cleanを記録。120/120対象が`pass`。
- 120件すべてを`templateInventory.csv`と`templateVerificationContracts.csv`のパス・method ID・必須指標に突合した。各raw JSONの存在、JSON解析、生レポートSHA-256も確認し、欠損・不一致は0件。実測値とArtifact内の生レポート参照は[ファイル別証拠対応表](templateEvidence-50519803093.csv)に保存した。
- 旧台帳の宣言状態は対応表の`prior_verification_status`列に保持した（事前状態: notRun 69、syntax-parsed 26、reference-checked 9、consumer-tested 16）。対象ごとの実測方式に従い、現在状態はreference-checked 9、consumer-tested 111とした。結果の一括置換ではなく、各行の契約とRun証拠を検証して更新した。
- PowerShell coverage: 命令6708/6708、行3130/3130、メソッド111/111。Python coverage.py 7.18.0: statements 757/757、branches 294/294。Pester 471/471、Python unittest 69/69。PSScriptAnalyzer 1.25.0は47ファイルでWarning/Error 0。Repository validationはpass（追跡ファイル543件、言語・テンプレート登録120件）。
- Run `50519803093`のArtifactは26件で、GitHub上の期限は2027-03-19。これは当該候補の証拠であり、この文書・台帳更新後の候補に対する再検証結果ではない。

このArtifact crosswalkの作成により`templateInventory.csv`に残っていた69件の`notRun`宣言を現行Runの証拠に合わせて更新した。過去の環境記録と失敗・未実施結果は変更せず、以降の「過去候補時点」節に履歴として保持する。

## 基準と対象

- 対象: `MyCodexAgent`、`origin` の GitHub リポジトリ
- 開始時 `origin/master`: `0826b75eb37d9a481e2c1771d9a09cce20020df5`
- 検証時作業ブランチ: `codex/v1.0.0-release-candidate`
- 追跡ファイル台帳: [trackedFileInventory.csv](../trackedFileInventory.csv)。全行は `git ls-files` から作成し、各ファイルに検査種別と未検証範囲を割り当てる。割当は意味検証の合格を主張しない。

## 過去調査時点のローカル環境とツール（履歴）

以下の表は最終CI/独立受入より前のローカル環境スナップショットである。当時のCI consumer版はRun `50519803093`の[ファイル別証拠対応表](templateEvidence-50519803093.csv)、Windows実機・Codex受入版は本書冒頭の受入報告を参照する。

| 項目 | 確認値 | 検証範囲・制約 |
| --- | --- | --- |
| Windows | Windows 11 Pro 26H2 x64、build 26300.9974 | `Get-CimInstance Win32_OperatingSystem`、`Get-ComputerInfo`、Codex doctor、レジストリ値を照合。`ProductName`単独では判定していない。根拠と不一致は下記に記録 |
| Codex CLI | 0.156.1 | 隔離CODEX_HOMEの設定読込と13 Skillのprompt-input認識を確認。Agent/MCP実行は401認証不足で未確認 |
| Codex Desktop | 26.1209.5187.0 x64 installed; not running | Appx情報とCodex doctor。Hook導入/実イベント実行は未検証 |
| PowerShell | 7.7.0 | Pester 6.3.0で統合174/174成功。PowerShell製品コード全計測指標100%は未達 |
| Python / PyYAML / coverage.py | Python 3.12.7 / PyYAML 6.0.4 / coverage.py 7.18.0 (temporary venv) | 統合unittest 6/6、`ParseFormats.py` 149/149 statement・92/92 branch |
| Node.js / npm / Playwright | 24.21.0 / 12.2.2 / @playwright/test 1.66.0 | 隔離E2Eサンプル1/1成功、Chromium 160.0.8195.19。全JavaScript/TypeScript/Webテンプレートの適用は未実施 |
| .NET SDK | 10.0.403 | C# template settingsを一時サンプルでrestore/build/run成功。Pester等のtest・coverageとHTTPS開発証明書副作用の来歴は未確定 |
| Java | 25.0.3 | `javac --release 21` probe compile/run成功。Gradle/Maven/Kotlin consumer適用は未実施 |
| CMake / MSVC | CMake 4.2.3 / MSVC 19.51.36260.0 (VS 18 2026) | C/C++ sample各configure/build/CTest 1/1。VS 17 2022 presetは対象IDE未導入で失敗 |
| Pester | 6.3.0（CurrentUser）、3.4.0（Windows PowerShell同梱） | PowerShell 7.7.0で統合61/61成功。quality runner全体はcoverage未達で不合格 |
| PSScriptAnalyzer | 1.25.0（CurrentUser） | PowerShell 7.7.0で`scripts/`・`tests/`のWarning/Errorを解析 |
| Go, Rust, Shell, Lua, Gradle | 対象版の実行環境を確認できず | 該当テンプレートのbuild/test/lint/coverageは未検証 |

### Windows OS識別根拠（F32）

- 読み取り元 `HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion`: `ProductName=Windows 10 Pro`、`DisplayVersion=26H2`、`CurrentBuild=26300`、`UBR=9974`、`EditionID=Professional`。ProductNameと他の識別値が一致しないため、ProductNameだけからWindows 10/11を判定していない。
- `Get-CimInstance Win32_OperatingSystem`: `Caption=Microsoft Windows 11 Pro`、`Version=10.0.26300`、`BuildNumber=26300`、`OSArchitecture=64-bit`。
- `Get-ComputerInfo`: `OsName=Microsoft Windows 11 Pro`、`OsVersion=10.0.26300`、`OsBuildNumber=26300`、`OsArchitecture=64-bit`。この取得結果では`WindowsDisplayVersion`は空だったため、DisplayVersionは上記レジストリ値から別記録した。
- `codex doctor --json --summary`: OS詳細は`Windows 10.0.26300 (Windows 11 Professional) [64-bit]`。
- [Microsoft Windows 11 release information](https://learn.microsoft.com/en-us/windows/release-health/windows11-release-information) のVersion 26H2 (OS build 26300)表にはGeneral Availability Channelの2026-11 B build `26300.9974`が掲載されている。ローカルのbuild/UBRと一致する。
- 判定: 複数のOS APIとCodex doctorがWindows 11 Pro x64を示し、DisplayVersion/build/UBRもMicrosoftの26H2公開情報に一致するため、本端末をWindows 11 Pro 26H2 x64 build 26300.9974として記録する。残る不一致はレジストリProductNameがWindows 10 Proを示す点であり、その値の由来・更新理由は本調査では確定していない。これはOS版実機検証全体の完了を意味しない。

2026-12-14ローカル統合quality runner: Pester 6.3.0で174/174、Python unittest 6/6、ParseFormats.py statements 149/149・branches 92/92。対象commit `0d462eaba19138aa6a212df6d5a33363aa1ca230`、run `0b653185405b436eac50512859495bb9`。PowerShell全対象はinstructions 2,553/2,594、lines 1,258/1,267、methods 59/59。未カバーはInvoke-Tests.ps1 2 instructions、QualityGate.psm1 24 instructions/1 line、TemplateConsumerEvidence.psm1 2 instructions、TestRunner.psm1 13 instructions/11 lines。テンプレート証拠26/93、3失敗（Docker CLI 2、Go 1）、64未試行。統合品質ゲートはexit 1。

その後、C/C++サンプル6ファイルを追加したstaged worktreeでRepository validatorを実行し、490追跡ファイル、template inventory 99件の割当整合を確認。これは新しいコミットの証拠ではない。C/C++テンプレートのconsumer trialは隔離copyでVS 18 2026により各1/1成功したが、coverageと最終commitに結び付いたraw evidenceは未作成。PSScriptAnalyzer 1.25.0はscripts/tests 21 PowerShellファイル、Warning/Error 0、AST parse error 0。

coverage/PyYAML環境はPython 3.12.7のtemporary venv。Python launcherのAnaconda環境はPyYAML 6.0.1でcoverage未導入だったため、システム環境は変更せず、venv内へ要求既定版PyYAML 6.0.4とcoverage.py 7.18.0を導入して検証した。Java/.NETの一時consumer試験時に.NET HTTPS開発証明書のインストール表示が出たが、今回新規作成と確定できず、ユーザー証明書ストアはそれ以降変更・削除していない。

GitHub Actionsはこの作業候補commitではまだ実行していない。既存run `49250306840` は前候補の失敗であり、本候補の品質証拠に流用しない。

## 過去候補の部分適用試験（履歴）

以下は作業ツリー状態で実行した記録であり、コミット済み候補またはCI結果ではない。

- Pester 6.3.0: 統合61/61成功、失敗/skip/inconclusive/notRun各0。統合quality runnerはPowerShellカバレッジ未達でexit 1。
- Python unittest: 6/6成功。coverage.py 7.18.0: `scripts/ParseFormats.py` 149/149 statement、92/92 branch。
- PowerShell Pester coverage: ParserRuntime.psm1 命令101/101・行46/46・method3/3; StateStore.psm1 250/250・138/138・9/9; QualityGate.psm1 582/697・283/319・8/8; Test-Repository.ps1 209/257・125/142・1/2; Invoke-StateHook.ps1 0/92・0/52・0/2; Invoke-Tests.ps1 0/139・0/64・0/1。全PowerShell対象合計は命令1,142/1,536、行592/761、method21/25。全製品コード100%未達。
- Repository validator: 471追跡ファイル時点でpass。Python/PyYAML 3.12.7/6.0.4を選択し、tracked inventory、template inventory、parser検証を通過。
- Template inventory 93項目: consumer-tested宣言16、syntax-parsed宣言26、reference-checked宣言9、notRun宣言42。これらは台帳上の状態であり、各consumer試験の証拠は項目別残件と下記試験内容を参照。
- Pester template sample 2/2、PowerShell language sample 3/3、Playwright 1/1 (Chromium 160.0.8195.19)、Unity/Minecraft ignore fixtureは成功。Docker consumer試験はDocker Desktop Linux engine停止のため未実施。Kotlin Maven consumer testはMavenなしのため未実施。
- 今回候補に対するGitHub Actionsは未実施。前回Run 49177567236はこの変更後の証拠ではない。

## 過去候補時点の未完了記録（履歴）

- 次の製品コード修正後はPester、Python coverage、PSScriptAnalyzer、Repository validatorを再実行する。GitHub Actionsはpush後に結果を取得する。
- PowerShell全6製品ファイルの命令/行/method 100%を達成する。現在未計測扱いのHook/Invoke-Testsはカバレッジ0であり未検証として残る。
- 言語別・技術別テンプレートのconsumer試験を完成させる。台帳上の`notRun` 42件を合格として扱わない。
- ユーザーは[Hook実機試験手順](manualHookTest.md)に従い、作成済みの一時test repositoryでHookの内容を確認・信頼し、実際のCodex startup/compact/end発火を確認する。

## 2026-12-14 候補ブランチ部分検証

作業ツリーでの候補検証（ローカルHEAD `12629d1faa4e5937f58f2a19caac3fd435a72139`。最終的なcommit済みツリーとは一致しないため、以下は候補の品質証明ではない）:

- Pester 6.3.0: 96成功、0失敗、skip/inconclusive/notRun各0。
- Python unittest: 6成功、0失敗、skip 0。coverage.py 7.18.0: `scripts/ParseFormats.py` statements 149/149、branches 92/92。結果JSONのschemaVersion/commit/識別子/件数も直接検査。
- PowerShell Pester coverage: `Invoke-StateHook.ps1` instruction 0/8・line 0/4・method 0/1; `Invoke-Tests.ps1` 0/6・0/4・0/1; `ParserRuntime.psm1` 101/101・46/46・3/3; `QualityGate.psm1` 795/961・358/401・10/10; `StateHook.psm1` 55/97・37/65・4/4; `StateStore.psm1` 250/250・138/138・9/9; `Test-Repository.ps1` 209/257・125/142・1/2; `TestRunner.psm1` 214/294・136/181・8/8. PowerShell合計は命令1,624/1,974、行840/981、method35/38。製品コード全指標100%未達。
- Repository validation: 481追跡ファイル、9製品コード、93テンプレート/検証sampleを照合し、Python 3.12.7/PyYAML 6.0.4でローカルpass。
- PSScriptAnalyzer 1.25.0: `scripts/`、`tests/`、`docs/verification/`の24 PowerShellファイルを検査しWarning/Error 0。
- 品質ランナーは終了コード1。PowerShell未カバー箇所と、全テンプレート実測証拠がないことを理由にfail-closed。CI実行はpush後に別途確認する。

## 候補commit 929bbaa の再検証

`929bbaa48d33c7b4eb83814352da7d1f58e9b4a` のクリーン作業ツリーから実行。結果は一意な外部一時証拠ディレクトリに保存。

- Pester 6.3.0: 97成功、0失敗、skip/inconclusive/notRun各0。Python unittest: 6成功、0失敗、skip 0。Python coverage.py 7.18.0: `scripts/ParseFormats.py` statements 149/149、branches 92/92。
- PowerShell coverage: `Invoke-StateHook.ps1` instruction 0/8・line 0/4・method 0/1; `Invoke-Tests.ps1` 0/6・0/4・0/1; `ParserRuntime.psm1` 101/101・46/46・3/3; `QualityGate.psm1` 795/961・358/401・10/10; `StateHook.psm1` 55/97・37/65・4/4; `StateStore.psm1` 250/250・138/138・9/9; `Test-Repository.ps1` 209/257・125/142・1/2; `TestRunner.psm1` 245/335・147/197・9/9. 合計は命令1,655/2,015、行851/997、method36/39。全製品コード100%未達。
- 統合品質ランナーはexit 1。全テンプレート実測証拠がなく、PowerShell対象にも未カバー項目があるため不合格。ファイル別・指標別診断およびraw reportを保存。
- Python結果JSONを別途同じcommit `929bbaa48d33c7b4eb83814352da7d1f58e9b4a` で再読込し、必須試験6件、failure/error/skip 0、manifest error 0として検証pass。
- Repository validatorは481追跡ファイルpass。PSScriptAnalyzer 1.25.0は24ファイルWarning/Error 0。GitHub Actionsで同一commitを再検証する結果は未取得。

GitHub Actions Run 49214280421 (`4a69cc56d2ac9c47ae67d715b5556420090d752a`): `repository-validation` と `static-analysis` はsuccess。`powershell-tests` はHook manual-test preparationの新規ディレクトリownerがcurrent-user SIDと異なることを理由にfailし、`required-checks` とworkflow全体もfail。Windows hosted runnerの昇格実行ではownerがAdministrators SIDになるため、owner許容をcurrent userまたはbuilt-in Administratorsに限定する修正を入れた。securityReviewer再レビューapproved。修正commitのCI検証は未実施。

GitHub Actions Run 49214917365 (`ac60b6d935843fb57f3d84835607e4c6ad89d967`): `repository-validation` success、`static-analysis` success、`powershell-tests` failure、`required-checks` failure、workflow failure。Pester 97/97（skip/inconclusive/notRun各0）、Python unittest 6/6、ParseFormats.py statement 149/149・branch 92/92。Hook owner修正後、該当manual preparation testを含むPester全件は成功。品質ゲートはPowerShell未カバー項目と全テンプレート実測証拠欠損を正しく拒否。Artifact metadataは各jobのtargetCommit/runID/attemptに一致。

後続の未コミット作業ツリー検証: Pester 6.3.0で113/113成功、skip/inconclusive/notRun 0。実行された113ケースとrequiredPesterTests.txtの113識別子は完全一致。StateHook.psm1単体計測は104/104 commands。TestRunner.psm1 focused計測247/335 instructions、QualityGate.psm1 focused計測763/961 instructionsで、全製品コードcoverage 100%は未達。PSScriptAnalyzer 1.25.0はscripts/tests/docs/verification内24 PowerShellファイルを対象にWarning/Error 0。これらは未コミットworktreeの結果であり、最新候補SHAに対する統合品質証拠ではない。

## 公式仕様と範囲

- [Codex hooks](https://developers.openai.com/codex/hooks/)、[Codex configuration reference](https://developers.openai.com/codex/config-reference/)、[Codex subagents](https://developers.openai.com/codex/subagents/) を構成キー・Hookイベント・Agent定義の照合資料とする。構文解析と仕様照合は実イベントの発火や全Agentの実行証拠を代替しない。
- [Windows 11 release information](https://learn.microsoft.com/en-us/windows/release-health/windows11-release-information) でOS build系列を照合。
- 受入担当の報告ではT01が合格し、Windows 11 Pro x64 build 26300およびCodex CLI 0.178.0を含む条件で実機試験を完了した。これは受入候補で実証した環境の記録であり、未試験版を含む互換性範囲や正式公開を宣言するものではない。当時はDesktopの試験版文字列を特定していない。後続のv5限定追加試験の版は本書冒頭の照合記録を参照。

## 過去候補時点の未完了記録（履歴）

この記述は初期調査時点の残件記録であり、現候補の完了判定ではない。現候補のT01〜T11は、本書冒頭の独立受入結果を根拠として完了報告を受領した。

## interpreted SQL の CI 証拠契約（検証中）

interpreter consumer の SQL は Ubuntu CI の対象ステップで `TMPDIR=/tmp` を指定し、`/tmp/mycodexagent-consumer-<id>/database` の H2 一時 DB を migrate・validate・info の３操作で共有する。検証器は各操作の設定と DB パスの一致を確認する。これは CI Artifact 取込の対象条件であり、Windows やその他の一時領域から生成した SQL Artifact の互換性は未確認・現検証器では未サポートである。文字列としてのパス照合と TMPDIR 設定は、symlink の実体や Artifact 全体の真正性を証明するものではない。変更後の CI と独立レビュー結果は対象 commit に結び付けて別途記録する。
