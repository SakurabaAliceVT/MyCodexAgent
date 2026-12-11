# TypeScript・JavaScript共通規程（TS1〜9）
## TS1 言語・環境
新規はTypeScript標準、JSは小規模・既存・制約時許容。TS最新安定版、ES2022以上を実行環境に合わせる。Node.jsはコンピューターにインストール済み（バージョン管理ツール配下含む）の最新LTSを選択。無断インストール・更新禁止、LTSなしなら確認。既存指定版維持。Deno/Bunは指定または事前承認。ESM標準、CommonJSは既存・互換性上必要時。ブラウザー対応は要件、非推奨原則禁止、実験機能・既存版変更事前承認。
## TS2 パッケージ
npm標準、pnpm必要時、Yarn既存・要件時、混在禁止。lockfile追跡、npm ci優先、公式registry優先。dependencies/devDependencies/peerDependenciesを用途別管理。global install原則回避、node_modules除外、engines明示、必要時workspaces、npm audit、audit fix --force無断禁止、管理ツール変更事前承認。
## TS3 コンパイラ
strict/noImplicitAny/strictNullChecks/strictFunctionTypes/strictPropertyInitialization/useUnknownInCatchVariables/noUncheckedIndexedAccess/exactOptionalPropertyTypes/noImplicitReturns/noFallthroughCasesInSwitch/noUnusedLocals/noUnusedParameters/noImplicitOverride/forceConsistentCasingInFileNames/noEmitOnErrorはtrue。allowJs原則false、混在時checkJs積極利用、skipLibCheck原則false（外部型問題等に限定し緩和）。isolatedModulesは要件、verbatimModuleSyntax対応時推奨。sourceMap開発有効・本番公開範囲考慮、ライブラリdeclaration、moduleResolution実行環境に合わせる。独立型チェック必須。フレームワーク必須設定を維持。
## TS4 型
any原則禁止、unknown優先、型assert最小限、二重assert原則禁止、非null assertionは安全保証時のみ。interface契約、type Union/Intersection/型変換、generics/union/discriminated union/utility types/readonly/as const/satisfies/型ガード積極利用。import type、enum可、const enum互換確認、namespace原則回避、ts-ignore原則禁止、ts-expect-error理由必須、公式型/DefinitelyTyped優先、外部入力実行時検証必須（Ajv優先、利用不能時Zod）。
## TS5 実装
const優先、再代入let、var新規禁止、===/!==、暗黙変換回避。arrow/functionはthis等で選択、分割代入/spread/optional chaining/nullish coalescing/template literals適切利用。クラスは責務・状態のカプセル化、メンバー原則private、コンポジション優先、公開関数戻り値型原則明示、内部は明確なら推論。eval禁止、new Function原則禁止（信頼済みライブラリの内部生成はCSP等考慮）、global原則禁止、不変設計の直接変更禁止、map/filter/reduce適切利用。
## TS6 非同期
Promise/async-await標準、callback必要時のみ、未処理Promise禁止、all/allSettled適切利用、AbortController等で中断、通信timeout必須。Error派生、文字列・数値throw禁止、catch unknown、握り潰し禁止、原因保持、独自Error必要時。timer/listener解放、多重実行制御、CPU負荷Worker検討、race残存処理cancel考慮。
## TS7 構成
.ts/.tsx/.js/.jsx、必要時.mts/.cts/.mjs/.cjs、.d.ts。共通命名、Reactコンポーネント/型UpperCamelCase、定数変数関数lowerCamelCase、Hook use接頭辞。import標準/外部/内部、alias実行環境整合、barrel循環注意、default export必須箇所・主要責務可、汎用named優先、公開API等JSDoc/TSDoc。
## TS8 ライブラリ候補
React/Nuxt/Mithril.js、Express、Fetch/Undici、ws、Ajv（利用不能時Zod）、標準JSON、yaml、fast-xml-parser、csv-parse/Papa Parse、Prisma、pg、better-sqlite3、node-redis、amqplib、Pino、Commander.js、標準日時/date-fns、decimal.js、標準Crypto UUID、jose、Argon2/bcrypt、Web Crypto/node:crypto、JSZip/fflate、sharp、FFmpeg連携、Electron/Tauri採用事前承認、i18next/標準i18n、OpenTelemetry、Jest、Playwright。標準ライブラリ優先。
## TS9 品質
tsc、Vite優先・フレームワーク標準優先、Webpack必要時。ESLint/typescript-eslint Flat Config、Prettier、4スペース/120/セミコロン必須/シングルクォート基本/対応時trailing comma/CRLF。既存ユーザーファイルインデント維持。警告抑制理由・最小限、ファイル全体disable原則回避、新規警告解消、成果物除外。型チェック/Lint/テスト個別scripts。関連frameworks規程を併読。
