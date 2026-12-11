# 未承認案（指示として適用しない）
ユーザー承認まで以下を規程として適用してはならない。承認済みUN1〜7とEditor指定・共通言語制限のみ適用。

# unityLifecycle
UN11: Awake自身初期化、Start連携、OnEnable購読/OnDisable解除、OnDestroy解放、Update必要時/FixedUpdate物理/LateUpdate後続、暗黙順序依存回避、Execution Order必要時、RequireComponent/DisallowMultipleComponent、GetComponent cache/TryGetComponent、毎frame検索禁止、Find限定、DontDestroyOnLoad必要時/重複防止、破棄済Unity null、Domain Reload無効時static初期化・購読解除検証。標準callback名維持。
