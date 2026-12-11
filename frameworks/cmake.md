# CMake（CM1）
新規開発時点の最新安定版を基本とし、最低対応バージョンは4.0.0とする。cmake_minimum_required(VERSION 4.0.0) を基本とし、それより新しい機能が必要な場合は必要最低版を明記する。既存プロジェクトの無断更新は禁止。
Modern CMake、WindowsはVisual Studio、その他はNinja優先。x64、ソース外ビルド、CMakePresets.json原則必須、CMakeUserPresets.jsonはGit対象外。Debug/Release必須、必要時RelWithDebInfo/MinSizeRel。
実行ファイル・ライブラリ・テストを分離。target_compile_options、target_include_directories、target_link_libraries、target_compile_definitionsを利用し、PUBLIC/PRIVATE/INTERFACEを適切に区別。グローバル設定回避。ソース明示列挙、file(GLOB)は合理的理由がある場合のみ。find_package優先、vcpkg等で取得不能なら固定版FetchContent可。CTest、install、必要時CPack、公開ライブラリはfind_package対応推奨。対応ジェネレーターでcompile_commands.json生成。非推奨Policy依存回避、コンパイラ別設定、新規警告原則解消。
