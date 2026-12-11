# Vulkan（VK1）
graphics.md併読。API版・SDK安定版は対応環境と必要機能で選択。C++ではVulkan-Hpp優先検討。Physical Device能力で選定、必要Extensionのみ、Debug時Validation Layers、VMA推奨、SPIR-V、GLSL/HLSL等。Descriptor専用管理、Pipeline必要時キャッシュ、Command Poolスレッド・用途別、Command Buffer再利用、Fence/Semaphore等で同期。対応時Timeline Semaphore/Dynamic Rendering/Synchronization2を積極検討・利用。適切なSwap Chain、SDL/GLFW、C++数学GLM、RenderDoc等、macOS MoltenVK等検討。明示指示なきソフトウェアVulkan禁止。
