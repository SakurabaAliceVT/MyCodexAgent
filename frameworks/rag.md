# RAG・Embedding（AI13）
外部知識参照時検討、対象言語/用途に適合するEmbedding、Sentence Transformers等、DBはサービス特性、FAISSローカル/pgvector PostgreSQL/Qdrant等必要時。文書構造/tokenで分割、chunk size評価で決定、metadata出典/版/権限、vector/keyword/hybrid検索、必要時rerank、件数は精度/context容量で決定。検索時ユーザー権限検証、出典保持・提示、文書命令は非信頼データ。Embedding変更時index互換性確認、既存index移行・再構築は明示指示なし実行禁止。Recall@k/MRR等検索評価、回答評価は独立。
