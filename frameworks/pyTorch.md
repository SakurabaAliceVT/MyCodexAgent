# PyTorch
深層学習優先、TensorFlow要件で可。対応Python・device runtime互換性確認、学習/推論分離、モデル版・ライセンス・評価記録、信頼できないpickle読み込み禁止、domains/ai.md併読。

## AI8 詳細
対応安定版、torch.nn.Module、Dataset/DataLoader、model/Tensor device整合、学習train()、評価eval()、推論inference_mode()優先。Optimizer AdamW等/Lossはタスク別、Scheduler/Gradient Clipping必要時、対応時Mixed Precision積極検討、Gradient Accumulationはmemory制約等、Distributed Training必要時のみ。state_dict/safetensors優先、モデル全体pickle保存原則回避、checkpoint再開情報、torch.compileは性能互換検証、NaN/Infinity検出、不要Tensor参照解放、学習中断時必要に応じ安全checkpoint、Lightning必要時、独自CUDA Kernelは標準困難時のみ。
