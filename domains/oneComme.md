# わんコメ
開始時の最新正式リリースを最低対応バージョンとし仕様に明記。無断引き上げ禁止、理由・影響付き事前承認。連携はOneSDK必須、業務処理から分離。公式ドキュメントを設計・実装・修正・レビューで必ず参照しAPI・接続・イベント・データ・制約・規約・互換性を確認。独自通信代替は事前承認。新機能は機能検出等で最低版互換性維持。モックと実機検証を区別し未検証を報告。

OneSDKの詳細実装はframeworks/oneSdk.mdを併読する。OBS連携時はframeworks/obs.mdも適用する。

policies/streamingTools.mdの言語制限を適用。OneSDKはJavaScript/TypeScriptで使用する。

他言語からの利用はJavaScript/TypeScript製わんコメプラグインを必ずサーバーとし、他言語側はクライアントとして接続する。直接接続・わんコメ固有通信の独自実装禁止。policies/streamingTools.md適用。
