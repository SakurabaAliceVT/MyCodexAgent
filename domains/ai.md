# AI・機械学習（AI1・AI2 基本規程）
scikit-learn、PyTorch優先/TensorFlow可、ONNX Runtime積極検討、Hugging Face Transformers、llama.cpp必要時。クラウド有償/外部送信事前承認、ローカル積極検討、精度/速度/memoryでモデル選定、ライセンス・信頼配布元・版固定、大容量取得は容量提示承認、ONNX/safetensors優先検討、信頼できないpickle禁止、remote code原則禁止、学習/推論分離、結果検証、障害分離、更新互換性/精度検証。
推論NPU→GPU→CPU、対応演算/性能/互換性考慮、対応runtime、CUDA/DirectML/ROCm等選択、実行時検出、必要時設定切替/fallback、fallbackログ、量子化精度性能検証、必要時batch、常駐はmemory/応答で判断、メモリ不足検出処理、latency/throughput/精度、配信PCではOBS/game負荷考慮。詳細規程は別途策定。
