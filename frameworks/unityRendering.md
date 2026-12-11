# Unity描画・音声・入力（UN4）
Built-in/URP/HDRP要件別、一般3D URP積極、高品質HDRP検討、pipeline変更承認。標準描画、Windows対応時D3D12優先、他OS対応API、software rendering明示指示なし禁止。Shader Graph/HLSL、Material共有/instance、標準Audio/AudioMixer、Master/BGM/SE/Voice、読込容量、Input System優先/旧必要時、key割当、Physics/Physics2D、Animator、UI Toolkit/uGUI、標準text、解像度scale。標準基盤をnative APIで無断置換しない。

UN16〜22詳細規程を適用。Windows D3D12優先/D3D11互換時、Linux Vulkan優先、Apple Metal、Android Vulkan等、Web対象版対応API。fallback許可hardware API限定、GPU非対応は未検証報告。独自SRP必要時のみ。
