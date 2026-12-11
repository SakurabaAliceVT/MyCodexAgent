# Lua（LU1〜22）
## 実行環境
単独実行は導入済み最新安定版を基本とし、組み込み時はホスト指定のLua/LuaJIT/API対応版を優先。既存指定維持、導入更新・既存対応版変更承認、x64基本、対象OS/CPU/数値表現/標準ライブラリ互換性確認。LuaJITは必要性・性能・対象環境で選定。AI開発Pythonのみ、LuaはPython製AIサービス連携のみ。
## 命名・形式
関数/method/変数/定数/table field/module/file lowerCamelCase、クラス相当型UpperCamelCase、標準/外部/host API・必須callback/file名維持。4spaces/120目安/CRLF（対象環境必要時LF）、UTF-8 BOMなし、日本語コメント、Lua標準block構文、既存ユーザーindent維持。不要semicolon回避。
## 型・Table・状態
local原則、global可変原則禁止・host必須callback例外、scope最小、nil/false区別、truthiness（0/空文字をfalse扱いしない）、type/入力実行時検証、tonumber等失敗処理、整数浮動・精度・対象版差、金額は適切固定小数等。table配列原則1起点、疎配列長演算注意、pairs順序非保証、ipairs停止条件、table共有参照・copy必要性、不要allocation回避。Metatable/Metamethod必要時、クラス相当table・composition、__index、colon/dotのself契約、不要継承抽象化回避、weak table必要時。文字列不変・大量連結table.concat、UTF-8 byte/文字区別・対応API。
## 関数・Module
単一責務、local function、明示引数検証、複数戻り値・nil/error契約、vararg必要時、closure寿命、requireと戻り値table、公開最小、module初期化副作用最小、循環依存禁止、package.path/cpath無断global変更禁止、外部入力由来module名検証。LuaRocks対応環境のみ。
## エラー・並行
error/assertは用途別、pcall/xpcall障害境界、原因・traceback保持、握り潰し禁止、通常失敗は明示戻り値、機密log禁止、file/handle解放、対象版__close等必要時、GC強制原則回避。coroutine.create/resume/yield/status等、resume成功確認、協調実行、終了/cancel/timeout管理、busy loop/無制限生成禁止、host event loopをblockしない。外部通信timeout・有限retry、障害分離。
## 品質・配布
Busted優先/LuaUnit可、LuaCov等計測可能指標100%目標、Luacheck/StyLua、対応Lua/hostで構文と動作検証、未検証報告。LuaJIT/LuaRocks/FFI/host固有規程併読。データ移行明示指示なし禁止。
