# C++/CTest適用メモ

`CMakePresets.json` のWindows x64 Debug/Release presetを基準にします。`CMakeLists.txt` は `include(CTest)` と `add_subdirectory(tests)` を有効化し、テスト対象に製品コードをリンクしてから適用します。GoogleTest/iutest等のテスト基盤と版は案件の対応環境に基づいて選び、依存追加を承認の上で確定します。

検証コマンド: `cmake --preset windows-msvc-x64`、`cmake --build --preset windows-msvc-x64-debug`、`ctest --preset windows-msvc-x64-debug`。Debug/Releaseの両方を実行します。Windows/MSVCで利用可能なAddressSanitizer等は対応SDKで検証します。
