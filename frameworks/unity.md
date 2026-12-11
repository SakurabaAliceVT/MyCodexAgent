# Unity（UN1〜3・UN5）
採用指定/承認、Editor版は毎回ユーザー指定、未指定確認、指定版未導入報告・導入承認、別版無断代替禁止、更新は明示指示のみ、対象C#/API compatibility、Mono/IL2CPP要件、対象arch、UPM、NuGet必要時互換確認、manifest/lock/ProjectSettings/.meta追跡、Force Text、Library/Temp/Logs除外、LFS必要時、asset/license確認・有償承認。
component指向、MonoBehaviour連携主体・純C#game logic分離、composition、SerializeField/public field回避、ScriptableObject設定・意図しないasset変更禁止、asmdef、手動DI/Factory/VContainer必要時、singleton限定、scene状態専用管理、event/UnityEvent、標準lifecycle、Editor分離、DOTS/ECS必要時、Jobs/Burst検討、対象版公式資料必須。
Awake自初期化/Start連携/OnEnable OnDisable購読解除/OnDestroy解放、Update必要時/FixedUpdate物理/LateUpdate順序、毎frame全検索禁止、GetComponent cache、不要allocation回避、pool、Coroutine、async/await/Awaitable/UniTask互換、Unity API原則main thread、block禁止、非同期I/O、object/scene寿命、deltaTime、Profiler/Memory Profiler、Deep Profile必要時、配布build性能。
Scene責務、Prefab/Variant、async/additive必要時、Addressables必要時、Resources大量回避、asset解放、GUID/.meta無断再生成変更禁止、save専用component/persistentDataPath、PlayerPrefs非機密小設定、秘密禁止、save版管理・移行明示指示なし禁止、破損検出復旧/保存失敗処理、設定ScriptableObject外部設定、Localization、license。関連unityRendering/Networking/Testing併読。

## UN8・UN9
ProjectVersion.txt管理、指定Editor対応Package/C#/API/backend/arch、Hub必要時、Build Support無断導入禁止、template要件別、実験原則禁止、SDK互換、license遵守、有償承認。Assets自作/外部分離、Packages manifest/lock、ProjectSettings/.meta/GUID追跡、asmdef、Editor/Runtime・EditMode/PlayMode分離、Library/Temp/Logs除外、LFS必要時、Force Text、既存構成無断再編禁止。Unity必須特殊名維持。unityArchitecture〜unityPackagingの該当規程併読。
