# .NETからのAIサービス利用（CAI1改訂）
AI開発はPythonのみ。C#ではPython製AIサービスのクライアント連携のみ許容する。学習・推論・LLM制御・RAG・Embedding・AIエージェント・モデル評価をC#で実装しない。ML.NET、C#版ONNX Runtime、LLamaSharp、Semantic Kernel等によるAI実装は標準採用対象外。IPC/REST/gRPC等を要件で選択、責務分離、入力出力schema検証、timeout/cancel、障害分離、認証認可、明示承認なし外部送信・クラウドfallback禁止。Python側はdomains/ai.mdを適用。
