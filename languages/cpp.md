# C++ 開発規程
## 言語・ビルド
C++23を基本とする。新しい標準は処理系対応確認、既存標準の更新は理由付き承認。全OSでx64のみ（特段の指示がある場合を除く）。クロスプラットフォームはMSVC/GCC/Clang全てでビルド可能にする。Windows専用はMSVCのみで可。MSVC /W4、GCC/Clang -Wall -Wextra -Wpedanticを基本とし、新規警告を解消。固有拡張は原則禁止。
Modern CMake、ソース外ビルド、Debug/Release、CMakePresets.jsonを基本とする。vcpkgを使用（Windowsの既存配置 E:\lib\vcpkg）。Manifest、builtin-baseline等で再現性を確保し、VCPKG_ROOTやローカル設定でパス指定。共有設定に絶対パスを埋め込まず、本体の無断更新・再インストール禁止。静的/動的リンクは配布・ライセンスに応じる。vcpkg未提供時はFetchContent等を許容。直接ソース取り込みは原則回避、外部ライブラリ改変・置換は理由付き事前承認。ヘッダーオンリー可。同用途の重複導入回避。公開APIへの外部型露出を抑え、ABI・CRT整合性を確保。
## メモリ・型
RAII、Rule of Zero、必要に応じコピー/ムーブ、スタック/ヒープを選択。直接new/deleteは原則禁止、malloc/freeはC API連携等に限定。単独所有unique_ptr、共有所有が必要な場合のみshared_ptr、循環参照対策weak_ptr。生ポインターは非所有参照。array/vector優先、デストラクターで確実に解放。
autoは型が明確または冗長な場合、const、constexpr、必要に応じconsteval/constinit、C++キャストを使用。Cキャスト原則禁止、reinterpret_castは必要最小限で理由記載。nullptr、enum class、using、必要時固定幅整数型、Concepts、nodiscard。定数・関数代替マクロ原則禁止。volatileによるスレッド同期禁止。
## 標準ライブラリ・文字列
内部std::string/UTF-8、wstringはWindows API等の境界のみ。string_view/spanは生存期間に注意。非推奨変換APIを避け共通化。C文字列は外部境界等に限定。format、filesystem::path、chrono、標準コンテナ/アルゴリズム/Ranges、optional、variant、expected、regex、random、mutex等を優先。
## ファイル・スタイル
.cpp/.hpp、pragma once、宣言と実装を原則分離、テンプレート等は必要に応じヘッダー。必要なヘッダーを直接include。using namespace stdは全ファイル禁止、ヘッダーのusing namespace禁止。メンバー原則private、コンポジション優先、override必須、初期化リスト・宣言時初期化、explicit、適切な前方宣言、Modulesは対応状況で選択。
Type* variable、Type& variable、const Type& variable。include順は対応ヘッダー、標準、外部、プロジェクト内。public/protected/private順、m_なし、this->は必要時のみ。プロジェクト名前空間・内部用無名名前空間、ラムダ明示キャプチャ優先、公開API等Doxygen、大きな読取専用引数はconst参照、後置戻り値型は必要時。初期化は型の性質に合わせる。共通スタイル・既存ユーザーファイルのインデント保護を遵守。
## エラー
例外的異常は適切な標準/独自例外、通常の失敗はstd::expectedを積極利用。const参照でcatch、catch(...)は最上位境界等のみ。保証できる場合noexcept。外部API等はエラーコード可。assertは内部不変条件のみ、入力検証の代用禁止。デストラクターから例外送出禁止。
## 並行処理
jthread優先、stop_token協調停止、標準同期、lock_guard/scoped_lock等、手動ロック原則禁止、atomicと原則デフォルトメモリオーダー（変更理由記録）。ロック順序・スレッドセーフ範囲を明確化。detachは理由、代替不能理由、生存期間、終了・リソース管理、リスクを添えた事前承認制。Coroutineは要件・実行基盤に応じる。ビジーループ原則禁止。
## Windows
Unicode W系API、UNICODE/_UNICODE、WRL ComPtr、ハンドルRAII、WindowsサービスAPI必須（WinSW禁止、実行アカウントはユーザー指定）、レジストリ/管理者権限は必要時のみ。SDK安定版と最低対応OSを決定。/MD・/MDd、NOMINMAX、HRESULT/GetLastError等を適切に処理、マニフェスト、GUIのPer-Monitor V2、スレッドごとのCOM初期化。
## ライブラリ開発
静的/動的は要件で選択、公開ヘッダー分離、必要なシンボルのみ公開、エクスポートマクロ、ABI互換性、必要時C ABI、異ABI間の例外伝播禁止、確保/解放責任明確化、必要時Pimpl、ヘッダーオンリー可、find_package対応、適切なインストール構成、安全なDLL検索・ロード。
## 品質・性能
iutestまたはGoogleTest、互換性確認のうえGoogleMock、CTest、clang-tidy、clang-format（IndentWidth 4、UseTab Never、BreakBeforeBraces Attach、ColumnLimit 120、短いif/loopの1行化禁止、CRLF、既存インデント保護）。利用可能なASan/UBSan/TSan・リーク検証。Debug/Release双方、未定義動作と整数オーバーフロー防止。3コンパイラ未検証なら明記。
計測に基づく最適化、不要コピー・高頻度確保回避、SIMD/CPU拡張命令は対応確認・必要時機能検出/代替。GPU計算、プール、キャッシュは要件で選択。Google Benchmark、プロファイリング、必要時Release LTO/IPO。不要ポーリングや安全性を犠牲にした最適化禁止。
## 外部ライブラリ候補
必要になった場合のみ採用。標準ライブラリ優先、Boostは必要部分のみ。標準外候補は選定理由を明示する。
- HTTPクライアント: libcurl/cpp-httplib、サーバー: cpp-httplib/Boost.Beast/Drogon、WebSocket: Boost.Beast、TCP/UDP: Boost.Asio、TLS: OpenSSL、SSH/SFTP: libssh2、HTTP/2: nghttp2、gRPC。
- JSON: nlohmann/json、速度重視: simdjson、YAML: yaml-cpp、XML: pugixml、TOML: toml++、バイナリ: Protocol Buffers、CSV: fast-cpp-csv-parser、Base64: 採用済みライブラリ。
- DB: SQLite3/libpqxx/MySQL Connector/C++/redis-plus-plus/nanodbc。
- ログ: spdlog、format代替: fmt、CLI: CLI11、UUID: Boost.UUID、設定は対応パーサー。
- GUI: Qt/Win32/WebView2/Dear ImGui、マルチメディア: SDL、画像: OpenCV/stb、音声動画: FFmpeg/PortAudio。
- 暗号: OpenSSL/libsodium/Argon2/jwt-cpp/Windows CNG。
- 圧縮: libzip/libarchive/zlib/LZ4/Zstandard。
- Unicode: ICU、正規表現: PCRE2、数値: Eigen/Boost.Multiprecision、並列: oneTBB、推論: ONNX Runtime、ハードウェア: hwloc。
ゲーム・Direct3D 12はdomains/game.mdも参照。

## 関連技術の詳細規程
CMakeの最低対応版は4.0.0。frameworks/cmake.md、vcpkg.md、cppTesting.md、clangFormat.md、clangTidy.md、cppcheck.md、sanitizers.mdを適用し、使用するグラフィックス・音声・OS・GUI・ゲームエンジンの個別規程も併読する。
