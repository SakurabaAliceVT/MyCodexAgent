# AI評価・テスト（AI16・17）
## AI16 モデル評価
要件時指標、学習調整前に合格基準。分類Accuracy/Precision/Recall/F1等、不均衡Accuracyのみ禁止、Confusion Matrix、誤検知/見逃し個別評価。回帰MAE/RMSE等、LLMタスク成功/正確性・必要時hallucination、構造化出力適合率、平均/P50/P95等latency、RAM/VRAM、必要時起動、軽量化前後・更新時旧モデル比較、異常入力、人間評価必要時、LLM評価補助。未達理由・改善案・残存risk報告。モデル精度に一律100%を強制しない。
## AI17 テスト
pytest等、製品コード最終coverage100%目標・未達報告。業務単体推論mock可、結合実モデル必須、load正常異常、前後処理単体必須、NPU/GPU/CPU選択・fallback正常異常、利用可能対象実機検証、未搭載は未検証報告。AI停止分離、破損、必要時OOM注入、timeout必須、並行対応時、LLM prompt injection、不正出力、数値誤差/非決定性考慮、モデル評価とコードテスト結果分離、要件基準性能検証。mockを実機検証扱いしない。
