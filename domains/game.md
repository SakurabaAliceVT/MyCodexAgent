# ゲーム
ユーザー指定のUnity、Unreal Engine等を優先し標準機能・公式文書に従う。無断エンジン導入禁止（理由・代替・ライセンス・費用・影響付き承認）。指定なしのインストール型はWindows: Direct3D 12＋XAudio2、その他: Vulkan＋OpenALを基本とする。Webゲームは対象外。エンジン使用時はネイティブAPI直接利用不要。OS制約等の例外理由・代替を明示。クロスプラットフォームは描画・音声・入力とゲームロジックを分離。Windows専用は過剰抽象化不要。
WindowsはWin32/GameInput等、DirectXMath、HLSL。その他はSDL/GLFW等、GLM、SPIR-V対応言語を候補にする。macOS等のVulkan非ネイティブ環境は互換実装等を検討。
D3D12ではハードウェアGPU優先。明示指示なしのWARP、EnumWarpAdapter、自動フォールバック、ソフトウェアアダプター自動選択を禁止（テスト・CI含む）。対応GPUがなければエラー。高性能GPU優先・メーカー非依存、必要Feature Level確認、Debug Layer、必要時GPU validation、DXC優先、シェーダー分離、D3D12MA許容、Fence同期、デバイスロスト処理。
VSync・FPS制限・解像度変更、更新と描画分離、時間をFPSに依存させない。音量をマスター/BGM/SE/ボイスに分離、セーブの版管理・破損対策、アセット分離。
補助候補: Assimp、Jolt Physics/Bullet、EnTT、Dear ImGui、DirectXTex、VMA、libsndfile、Recast Navigation、FreeType、HarfBuzz。
