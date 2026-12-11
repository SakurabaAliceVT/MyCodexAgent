# Sanitizer・カバレッジ（SC1）
対応環境でASan/UBSan積極利用、並行処理TSan、対応時LSan、必要性・対応に応じMSan/Valgrind。必要時専用Preset、組合せ互換性確認、検出エラー原則解消、本番バイナリ原則非搭載。GCC gcov/gcovr、Clang llvm-cov/llvm-profdata、MSVC Visual Studio対応機能・外部計測ツール等。最終100%目標、未達箇所・理由・残存リスク報告、計測不能は未検証。policies/testing.md遵守。
