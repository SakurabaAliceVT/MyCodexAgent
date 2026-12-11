# PowerShell（PS1〜5・PC1・PL2・PO1）
## 実行環境
PowerShell 7系、インストール済みサポート対象最新LTS、Windows PowerShell 5.1はWindows固有機能/互換性必要時、Preview原則禁止、x64基本、pwsh/powershell.exe区別、対象OS要件、#Requires等最低版明示、自動化NoProfile/NonInteractive積極、導入更新・既存対応版変更承認、管理者必要時のみ。AI開発Pythonのみ、PowerShellはPython製AIサービスとの連携のみ。
## PS2 命名・整形（共通命名の例外）
PowerShell標準コマンドレットに準拠。関数Verb-Noun、Get-Verb承認済み動詞優先、名詞UpperCamelCase原則単数形。変数・定数・パラメーター・class・class method・property・enum型/メンバー・独自オブジェクトpropertyは原則UpperCamelCase。操作スクリプトVerb-Noun.ps1、設定/型定義等は役割別UpperCamelCase、module UpperCamelCase、directory共通規程、外部/標準API・自動変数・必須ファイル命名維持。4spaces/120目安/CRLF/K&R、日本語コメント/help、Alias原則禁止、parameter名省略原則禁止、backtick行継続回避、ユーザー既存indent維持。
## 型・言語機能
公開param/重要変数型指定、暗黙変換注意、対応版指定Strict Mode、未初期化禁止、null判定は$null左辺、array @()/hashtable/ordered/PSCustomObject、generic collection必要時、class合理性、enum/scriptblock適切、展開不要single quote、here-string、splatting、object pipeline積極、global可変原則禁止/scope最小、Invoke-Expression原則禁止、外部入力実行時検証。
## Advanced Function
再利用関数Advanced Function優先、CmdletBinding/param、Mandatory/ValidateSet/Range/Pattern/NotNullOrEmpty/ValidateScript必要時、ParameterSet、SwitchParameter、pipeline入力・begin/process/end適切、OutputType積極、構造化object返却、不要pipeline出力禁止、Format-Table等最終表示限定。状態変更SupportsShouldProcess原則必須、WhatIf/Confirm/ConfirmImpact影響別。公開関数comment-based help原則必須・使用例積極。WhatIf対応は実行承認の代替ではない。
## エラー処理
try/catch/finally、terminating/non-terminating区別、必要時ErrorAction Stop、自動化ErrorActionPreference Stop基本候補・変更scope限定、SilentlyContinue合理時/Ignore回避、具体例外型、握り潰し禁止、throw原因保持、Write-Error/ThrowTerminatingError適切、ErrorRecord診断、finally解放、exit入口限定、終了code、部分失敗報告・復旧方針、一時障害のみ有限retry。外部processは個別規程。
## 文字コード・設定
PS7 UTF-8 BOMなし、5.1非ASCII含む場合UTF-8 BOM付き等互換例外、CRLF、encoding必要時明示、既存encoding無断変更禁止、外部command仕様、ConvertFrom/To-Json・Depth明示、Import/Export-Csv、標準XML、安全なYAML module必要時、JSON/PSD1設定、Import-PowerShellDataFile、env必要時/永続変更承認、外部秘密管理、起動時/利用前検証。
## ライブラリ・出力
Invoke-RestMethod/Invoke-WebRequest、標準JSON/CSV/ZIP Compress/Expand-Archive/Get-FileHash/.NET暗号、SecretManagement/SecretStore、ImportExcel必要時、標準Windows管理、Pester/PSScriptAnalyzer、小規模GUI WinForms/WPF・本格GUI C#等優先。HTTP timeout/TLS検証。管理自動化主体、不要外部module禁止。
Success結果/Error/Warning/Verbose/Debug/Information分離、Write-Host対話限定、Write-Output結果、Write-Verbose詳細、Write-Progress進捗、不要出力混入禁止、Transcript必要時・機密保護、構造化log必要時、時刻共通、成功失敗skip識別。関連frameworks併読。
