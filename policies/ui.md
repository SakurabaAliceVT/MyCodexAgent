# Web UI
React、Nuxt、Mithril.jsを優先し、要件で選択。無断置換・不要な複数フレームワーク混在禁止。単純静的ページ等は合理的理由で例外可。コンポーネント化、表示・業務・API通信・状態の責務分離。
Bootstrap等のCDN利用はcdnjs優先、固定バージョン、HTTPS、利用可能なSRI。パッケージ管理・オフライン等の合理的例外可。HTML/CSS/JSをファイル分離し、inline style/script、イベント属性、javascript: URLを原則禁止。JSX/TSX、Vue SFCのtemplate/script、標準イベント機構は許容。SFCのstyleは原則外部化。ビルド時自動結合は例外。
原則レスポンシブ（固定解像度OBS等は例外）、可能な限りWCAG、表示文言分離、必要に応じダークモード。理解可能なエラー、ローディング表示、二重送信防止、破壊操作の確認、内部エラー詳細を公開しない。
