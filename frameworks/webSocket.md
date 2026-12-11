# WebSocket（WS1）
ブラウザー標準WebSocket、Node ws、Socket.IO必要時。JSON基本、必要時プロトコル版、種別識別、Ajv検証（利用不能時Zod）、必要な接続認証・メッセージ認可、ブラウザーOrigin検証。Heartbeat必要時、切断検知、必要時再接続・指数backoff+jitter・状態復元、冪等性/順序/ACK/queueは配信要件に応じる。Backpressure、メッセージ上限、必要時接続数制限、外部WSS標準、Nginx TLS終端可、SSE一方向・polling要件別、通信と業務分離、切断再接続重複異常入力テスト。
