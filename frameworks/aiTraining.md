# AI学習（AI4〜7）
## AI4 データ
取得元・利用権限記録、無断収集禁止、個人情報最小・必要時匿名化、外部送信事前承認。dataset版・schema、欠損/重複/異常値品質確認、再現可能cleansing、原本無断変更禁止、前処理分離、label定義/品質、合成と実データ区別、大容量Git直格納原則回避、DVC必要時。既存データ移行明示指示なし禁止、本番学習データ利用事前承認、ユーザー入力の自動学習利用明示指示なし禁止。
## AI5 分割
Training/Validation/Test分離、80:10:10初期候補（要件調整）、特性に応じrandom/stratified、時系列順、必要時ユーザー単位等group分離、漏洩防止、Testで調整禁止、必要時cross validation、seedと分割記録、前処理fitはTrainingのみ（CV時は各fold訓練部分）、最終評価独立。
## AI6 学習
要件優先、単純baseline、学習済みモデル/transfer learning積極検討、必要時fine-tuning、対応時LoRA/QLoRA、scratchは必要性/資源、大規模学習資源提示承認、AutoML必要時、Optuna等探索、過学習対策、early stopping、必要時checkpoint・長時間再開。自動開始は明示作業範囲内、本番自動再学習明示指示なし禁止、学習結果の自動本番反映禁止。
## AI7 再現性
mlflow.md適用。
