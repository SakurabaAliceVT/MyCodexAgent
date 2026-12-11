# OBS Lua
対象OBS版・組み込みLua環境・公式obs scripting API確認、script_description/defaults/properties/update/load/unload等対象版必須callback名維持、timer/event登録解除、OBS参照/資源適切解放、UI/main thread block禁止、外部障害配信波及防止、設定秘密保護、不要global禁止（host callback例外）。Codexは構文・純粋logic・API mock等まで、OBS Luaは通常browserで直接実行不可。OBS実機動作・配信負荷はユーザー確認、未検証明示、指摘時修正回帰test。frameworks/obs.mdの検証分担適用。
