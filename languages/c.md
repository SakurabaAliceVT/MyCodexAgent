# C 開発規程
C++規程のうち適用可能なコンパイラ・x64限定・警告・CMake・vcpkg・CRT・Windows Unicode API・ビルド・フォーマット・性能・ライブラリABI規程を継承する。C++専用構文やライブラリは適用しない。ゲームはdomains/game.mdを参照。
## 言語
C17を基本、C23は処理系対応確認。.c/.h、pragma once。固有拡張・VLAは原則禁止。旧K&R形式関数宣言・暗黙関数宣言禁止。Cを安易にC++としてコンパイルしない。
## メモリ
malloc/calloc/realloc/free、失敗処理・確実な解放・所有権明確化、reallocで元ポインターを直接上書きしない。二重解放・解放後アクセス禁止。合理的なgoto cleanup許容。初期化/破棄関数の対、動的配列の要素数/容量管理、確保サイズのオーバーフロー検証、malloc戻り値の不要キャスト禁止、alloca原則禁止。
## 型
stdbool.h bool、NULL、stdint.h固定幅型、size_t、ptrdiff_t、const、保証できる場合restrict、volatile同期禁止。typedef struct UserData {...} UserData; を基本、型名UpperCamelCase。unionの有効型管理、移植データ形式のビットフィールド原則回避、指定初期化子、必要時_Generic/void*/uintptr_t。1宣言1変数。
## 文字列
char*/const char*、UTF-8、終端・容量管理。gets禁止、strcpy/strcat/sprintf/vsprintf原則禁止、snprintf/vsnprintf優先、strncpyの終端に注意、memcpyの領域サイズ検証、重複はmemmove。書式と型の一致、外部入力を書式として使わない。ワイド文字列は境界、_s系はWindows専用等に限定。バイトと文字数区別。
## モジュール
公開ヘッダー/ソース分離、公開関数はモジュール名接頭辞のlowerCamelCase（userServiceCreate等）。内部関数・変数はstatic、グローバル原則禁止。不透明型、関数ポインター、構造体と関数によるカプセル化。引数なしはvoid明示、可変引数は必要時のみ。inlineリンケージに注意、ヘッダー実装は原則static inline等。
## エラー・マクロ
戻り値・列挙型エラーコード（成功0、失敗は統一）、出力引数/結果構造体、errnoはAPI仕様に従う。エラー無視禁止。setjmp/longjmpは理由付き事前承認、assertは内部不変条件、abortは回復不能時、ライブラリのexit禁止。必要時詳細情報。列挙値衝突回避の接頭辞。
マクロは代替不能な場合のみ、static inline優先、括弧保護・多重評価回避、複数文はdo {...} while (0)。条件コンパイルは機能差等に限定。typedef優先。マクロ名lowerCamelCase、コンパイル時設定はUPPER_SNAKE_CASE許容。
## 並行処理
対応時threads.h、非対応時Windows/POSIX等を抽象化。mtx_t、stdatomic.h、条件変数、join、必要時TLS、原則デフォルトメモリオーダー、全経路のロック解放。detachは理由付き事前承認、強制終了原則禁止。
## ライブラリ候補
libcurl、CivetWeb/GNU libmicrohttpd、libwebsockets、libuv、OpenSSL/libsodium、libssh2、nghttp2、yyjson/cJSON、LibYAML、libxml2、protobuf-c、SQLite3/libpq/MySQL C API/hiredis/ODBC API、zlog、argtable3、GTK/Win32、SDL、stb/libpng/libjpeg-turbo、FFmpeg、PortAudio、libzip/libarchive/zlib/LZ4/Zstandard、ICU、PCRE2、OpenBLAS/LAPACK、GMP、ONNX Runtime C API、hwloc、uthash。必要なものだけ導入し標準ライブラリ優先。
## 品質・相互運用
cmocka/Unity Test Framework、cmockaモック/CMock、C APIのiutest/GoogleTest検証も可。CTest、clang-tidy/Cppcheck、ASan/UBSan/TSan/LeakSanitizer/Valgrind等。境界、確保失敗、NULL、整数演算、必要時外部データのファジング。
公開ヘッダーはextern "C"ガードによりC/C++双方でコンパイル確認。ABI、構造体レイアウト、エクスポートマクロ、呼出規約・コールバック生存期間、確保/解放元責任、必要時専用解放関数。C++例外をC境界へ伝播させない。

## 関連技術の詳細規程
CMakeの最低対応版は4.0.0。frameworks/cmake.md、vcpkg.md、cTesting.md、clangFormat.md、clangTidy.md、cppcheck.md、sanitizers.mdを適用し、使用する関連技術の個別規程も併読する。C++固有機能は適用しない。

WindowsサービスはWindowsサービスAPIを使用しWinSW禁止、実行アカウントはユーザー指定。frameworks/winSw.mdの共通サービス規程適用。
