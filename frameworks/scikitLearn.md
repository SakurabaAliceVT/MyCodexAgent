# scikit-learn
機械学習標準候補。対応安定版、学習/推論分離、データ分割・再現性・評価、信頼できないpickle禁止、domains/ai.md併読。

## AI9 詳細
Pipeline積極利用、ColumnTransformer、モデル別scale、カテゴリencode、欠損明示処理、標準CV、GridSearchCV/RandomizedSearchCV、必要時Optuna、random_state明示。class不均衡は指標/weight等、必要時特徴量重要度/SHAP、保存ONNX/skops等検討、非信頼joblib/pickle読込禁止。学習済み前処理はモデルと一体で版管理。
