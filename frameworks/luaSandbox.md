# Luaサンドボックス
信頼境界明示、非信頼scriptに環境/API allowlist、最小権限、io/os/debug/package/load/dofile/native/FFI等不要公開禁止、host API引数認可検証、file/network対象制限、CPU時間・命令数・memory・出力・再帰等上限を実行基盤で制御、必要時独立process/OS隔離。Lua環境tableのみで完全隔離と判断しない。untrusted bytecode原則禁止、動的code実行必要時のみ、秘密非公開、障害停止・監査・escape/DoS検証。
