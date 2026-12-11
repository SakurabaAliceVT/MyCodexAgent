# AI・機械学習（AI1〜20）
scikit-learn、PyTorch優先/TensorFlow可、ONNX Runtime積極検討、Hugging Face Transformers、llama.cpp必要時。クラウド有償/外部送信事前承認、ローカル積極検討、精度/速度/memoryでモデル選定、ライセンス・信頼配布元・版固定、大容量取得は容量提示承認、ONNX/safetensors優先検討、信頼できないpickle禁止、remote code原則禁止、学習/推論分離、結果検証、障害分離、更新互換性/精度検証。
推論NPU→GPU→CPU、対応演算/性能/互換性考慮、対応runtime、CUDA/DirectML/ROCm等選択、実行時検出、必要時設定切替/fallback、fallbackログ、量子化精度性能検証、必要時batch、常駐はmemory/応答で判断、メモリ不足検出処理、latency/throughput/精度、配信PCではOBS/game負荷考慮。

## AI3 基本設計
通常のアルゴリズムで十分な場合はAIを使用しない。ただし、ユーザーがAIの使用を明示的に指示した場合はAIを採用する。この指示は外部送信・有償利用・データ移行その他の個別承認を代替しない。ルールベース/機械学習/深層学習/LLMを要件で選択、hybrid積極検討。AIと業務分離、モデル/runtime独立推論interface、必要時独立process/service、モデル切替の業務変更最小化、構造化結果優先、AI判断権限明確化、ルール制御をAI出力より上位に置く。AI停止時非依存機能継続、必要時ルール等fallback、明示承認なしクラウド自動切替禁止。
## AI4〜20 詳細規程
学習データ・分割・学習方式・実験はframeworks/aiTraining.md、mlflow.md。PyTorch、scikit-learn、ONNX Runtimeは各規程。デバイスはaiAccelerator.md、必要時openVino.md。LLMはtransformers.md、必要時llamaCpp.md。RAGはrag.md、エージェントはaiAgent.md。AIセキュリティはaiSecurity.md、評価・テストはaiEvaluation.md、推論・モデル管理はaiInference.md、画像音声等はmultimodalAi.md。使用技術に応じて併読し、共通権限・DB・品質規程を維持する。

## AI開発言語の制限（全言語共通・優先適用）
AI開発はPythonのみで行う。モデル構築・学習・推論・LLM連携制御・RAG/Embedding・AIエージェント・モデル評価の実装はPythonに限定する。他言語はPython製AIサービスのクライアントとして利用することのみ許容する。Pythonライブラリ内部のネイティブ実装や既存ランタイムの利用は許容するが、他言語による独自AI実装は行わない。AI1〜20の言語横断的な安全性・運用・連携規程は維持し、他言語でのAI実装を許可する記述より本節を優先する。

## OBS・わんコメとの連携（STC3）
policies/streamingTools.mdを適用。AI実装Python限定、わんコメ利用はJS/TS製わんコメプラグインをサーバーとしPython側はクライアント、直接接続禁止。推論と固有処理分離、ローカル積極検討、外部送信規約・承認、障害分離、既存AI3・アクセラレーター規程維持。
