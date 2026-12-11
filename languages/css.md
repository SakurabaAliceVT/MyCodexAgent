# CSS（CSX1〜4）
対象browser正式対応標準CSS優先、実験機能原則禁止、prefix必要時、reset/Normalize必要時、border-box基本、Nesting/Layers/Container Queries/Logical Properties対応環境で利用。CSSで可能な表現はJSより優先、動的JS style必要時のみ。
class/id/custom property（--primaryColor等）/keyframes/file lowerCamelCase、標準property名維持、BEM原則不採用、外部命名維持、4spaces/CRLF/120目安/K&R、1行1宣言、末尾含めsemicolon、日本語comment、hex小文字、double quote、不要zero単位省略、小数先頭0、既存ユーザーindent維持。
class selector優先、id必要時、要素基本style、属性状態等、子孫/ネスト/詳細度最小、!important原則禁止・外部CSS上書き合理時許容・必要時理由comment、:is/:where/:has対応時、pseudo class状態・pseudo element装飾、重要情報pseudoのみ回避、z-indexレイヤー管理・極端値合理性、詳細度競争回避。
責務別file、共通style集約、component固有分離、token積極、色CSS変数、font/余白/角丸/shadow/z-index/breakpoint/animation時間共通設計、theme変数、dark mode要件/OS設定、重複回避、未使用削除影響確認、過剰分割回避。flex/grid/responsive、関連frameworks併読。

CSX3-8〜10: OBS・わんコメ表示用途で必要時背景透過、scrollbar非表示、意図しないoverflow防止。操作画面の必要なscrollを妨げない。frameworks/obsBrowserSource.md併読。
