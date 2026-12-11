# HTML（HT1〜5・HS1）
HTML Living Standard、DOCTYPE html、UTF-8 BOMなし、lang明示、日本語ja、viewportレスポンシブ時、XHTML制約時のみ、非推奨要素原則禁止。HTML/CSS/JS原則分離、inline CSS/JS/event属性原則禁止、framework標準構文・template生成可、日本語コメント、構文検証。
semantic HTML積極、header/footer/main/nav/article/section/aside意味別、div/span適切な要素なし時、h1〜6階層・h1原則1、ul/ol/li/dl/dt/dd、tableデータのみ・layout禁止、button操作/a遷移、div代替原則禁止、意味機能優先、不要DOM階層回避。
tag/属性小文字、属性値double quote、id/class lowerCamelCase、data属性kebab-case、ARIA標準、custom elementハイフン必須、id重複禁止、意味命名、4spaces/120目安/CRLF、void要素不要slashなし、終了tag原則明示、外部class名維持、既存ユーザーindent維持。
form/input type、label原則必須・関連付け、placeholder代用禁止、required/maxlength/min/max/autocomplete/inputmode適切、button type明示、fieldset/legend、error関連付け・色のみ禁止、二重送信防止、標準/client validation UX、server検証必須、秘密URL不要格納禁止、破壊操作確認。
img alt必須・装飾空alt、width/height等領域、picture/srcset、画面外lazy・主要画像不適切lazy回避、SVG積極/inline必要時/外部信頼検証、audio/video標準、音声付きautoplay原則禁止、iframe必要時sandbox最小、HTTPS、cdnjs優先・版固定・SRI、必要時fallback、ローカル完結は不要外部依存禁止。
外部入力escape、非信頼innerHTML直接禁止、DOMPurify等sanitize必要時、外部入力任意CSS生成禁止、不要CSS外部送信禁止、CSP積極・無断緩和禁止、inline event原則禁止、URL scheme検証、target blank noopener等必要時、外部font license/privacy、埋込権限通信先確認、秘密HTML格納禁止、非表示保護・client認可代用禁止、WAF共通。既存OBS/わんコメ固有規程を維持。

HT5-12: OBS・わんコメ表示用途に適したHTML構造を許容し、操作UIと視聴専用表示を区別する。共通セキュリティ規程維持。frameworks/obsBrowserSource.md併読。
