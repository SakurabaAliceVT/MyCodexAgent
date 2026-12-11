# Shell Script（SH1〜5・SE2・SA2・SC1・SLOG1）
Bash標準、導入済み最新安定版基本、POSIX移植性必要時、dash/ash環境制約、Zsh/fish明示要件時。Bash Shebang #!/bin/bash基本、移植性必要時 #!/usr/bin/env bash 可、対象配置/最低版確認、POSIX #!/bin/sh、特権実行は信頼絶対path。Linux主、macOS/WSL必要時、Windows native PowerShell優先。導入更新/login shell変更/既存対応shell変更承認。AI開発Pythonのみ、サービス連携のみ。
関数/変数/定数/file lowerCamelCase、独自env UPPER_SNAKE_CASE・必要時製品prefix、標準env維持、.sh、dir共通、4spaces/120目安/LF/UTF-8 BOMなし、日本語コメント、K&R、if ...; then/for ...; do/while ...; do、semicolon必要箇所、ユーザー既存indent維持。
初期化、Bash local、readonly、global可変回避、変数展開原則double quote、境界${name}、非展開single quote、$(...)・backtick原則禁止、Bash array/assoc対応版、POSIX Bash拡張禁止、算術標準、未設定default/必須検証、意図しないword splitting/glob禁止、IFS範囲限定、eval原則禁止、外部入力検証。
Bash [[ ]]、POSIX [ ]/test、case、数値/文字比較・regex/file test適切、for安全展開、read -r/while read、ls出力解析原則禁止、find/NUL区切り対応環境、任意filename対応、無限loop終了管理/busy loop禁止。
関数 name()、単一責務、引数検証し意味変数へ、return終了status/stdoutデータ/stderr log、main積極、共通関数分離、source信頼元限定・読込副作用最小、global依存回避、不要抽象化禁止、複雑業務Python等適切言語。
0成功/非0失敗、外部結果確認、$?直後、Bash set -euo pipefail基本候補、POSIX対応optionのみ、strict過信禁止、意図非0明示、握り潰し禁止、|| true合理性、trap EXIT/ERR対応時/INT/TERM、cleanupと終了code保持、原因記録、有限retry一時障害のみ、部分失敗復旧報告。
getopts/long option安全解析/getopt OS互換、必須・未知・不足検証、"$@"、$*限定、help/version CLI、dry-run状態変更積極、force影響明示、非対話自動化、対話必要時、秘密CLI回避。
外部設定/env永続変更承認、.env安全解析・非信頼source禁止、jq/yq必要時、複雑CSV/XMLはPython等、sed/awk/grep適切、構造化データ文字置換依存禁止、locale再現性、時刻共通、UTF-8、起動時検証。
stdout結果/stderr診断、printf優先/echo単純時、必要log level/JSON、秘密禁止、時刻共通、journald、log保存権限/rotation、成功失敗skip区別。関連frameworks併読。
