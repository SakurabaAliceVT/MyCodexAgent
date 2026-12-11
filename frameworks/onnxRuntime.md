# ONNX Runtime
推論で積極検討。対象モデルopset・runtime・Execution Provider互換確認、NPU→GPU→CPU優先、実デバイス確認、fallback記録、精度・速度・memory評価。domains/ai.md併読。

## AI10 詳細
複数言語環境にONNX積極利用、対応runtime/deviceでopset選択、公式exporter、ONNX Checker、変換前後推論一致/許容誤差検証。InferenceSession再利用、毎request生成原則禁止、EP環境別選定、NPU→GPU→CPU、実演算配置確認、暗黙CPU fallback検出記録。Graph Optimization対応時、Dynamic Shape必要時、Static Shapeはaccelerator要件、I/O Binding性能必要時、CPU負荷でthread数設定、量子化精度性能検証、profiling積極利用、session資源解放、変換失敗で元モデル無断変更禁止。

AI開発言語制限により、独自推論コンポーネントの実装はPythonのみ。他言語からはPython製AIサービスを利用する。ONNXの形式互換性・移植性は他言語でのAI実装許可を意味しない。
