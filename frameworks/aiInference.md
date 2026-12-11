# AI推論サービス・モデル管理（AI18・19）
## AI18 運用
必要時FastAPI等独立推論service、REST/gRPC/IPC要件別、起動時/遅延load、必要時warm-up/queue、queue容量上限、device/memoryで並行数制限、過負荷待機/拒否明確、timeout必須、可能時cancel、health/readiness区別、load失敗時受付停止、モデル更新検証承認、必要時rollback/hot swap、モデル/device/時間log、prompt/推論内容log原則無効（必要性・情報管理確認）、回数/成功率/時間metrics、graceful shutdown、業務障害分離。
## AI19 モデル
専用保存dir・外部設定、大容量Git直格納原則禁止、manifest、一意ID/版/hash SHA-256等/license/必要な学習データ出典条件/runtime/必要memory実測または推定明示/評価結果。ユーザー管理モデル削除承認、必要時旧モデル保持、再配布条件確認、外部公開承認、自動更新明示指示なし禁止、自動取得は明示指示・承認範囲内。
