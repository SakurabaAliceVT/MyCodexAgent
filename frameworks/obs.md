# OBS（OB1）
開始時対象版確認、Browser Source HTML/CSS/JS/TS、対象CEF互換確認、指定解像度・固定UI可・必要時透過、CSS animation積極利用可・負荷配慮。WS共通規程、reload状態復元、scene切替/非表示のライフサイクル・負荷抑制、必要時独立custom dock。制御は公式obs-websocket、obs-websocket-js等優先、認証情報埋込禁止・公開最小。必要時表示queue/ACK、障害時配信を妨げない。通常ブラウザーとOBS実機を区別する。Codexの検証範囲は通常ブラウザー上の動作確認まで。対象CEF互換性は資料等で調査し、指定解像度・表示・操作・透過・animation・通信・状態復元等をブラウザーで可能な範囲で検証する。OBS実機（Browser Source、Custom Dock、scene切替、実配信負荷等）の検証はユーザーが担当する。CodexはOBS実機検証を必須品質ゲートとせず、ユーザー確認待ちを明記し、指摘時に修正・再テストする。ブラウザー合格をOBS実機合格と報告しない。

policies/streamingTools.mdを適用。通常ツールはHTML/CSS/JavaScript/TypeScriptのみ。OBS標準スクリプトはLua/Pythonのみ（構文・logic・mock検証、実機はユーザー）。

OBH1詳細はframeworks/obsBrowserSource.md、標準スクリプトはframeworks/obsLua.mdまたはframeworks/obsPython.mdを適用。
