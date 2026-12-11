# OneSDK（OC1）
domains/oneComme.mdを併読。OneSDK必須、開始時の最新正式わんコメ版を最低対応とし無断引上禁止。対象版公式資料、専用初期化、公式購読/解除、SDK型→業務モデル、コメント受信と業務分離。プラットフォーム差・識別子は公式仕様、表示名識別原則禁止。必要時重複防止、接続障害復旧、わんコメ停止影響分離、接続先必要時外部化、データ規約・privacy遵守、AI外部送信許諾確認。独自代替事前承認、仕様推測禁止、mock/実機区別、レビューも公式資料必須。

実装はJavaScript/TypeScriptに限定し、policies/streamingTools.mdを適用。

他言語からの利用はJavaScript/TypeScript製わんコメプラグインを必ずサーバーとし、他言語側はクライアントとして接続する。直接接続・わんコメ固有通信の独自実装禁止。policies/streamingTools.md適用。
