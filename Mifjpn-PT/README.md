# Mifjpn-PT-Clouds-Refurbish — Multi-Stage HDR Denoise & 3D Weather Edition

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](https://github.com/mifjpn/mifjpn-pt-clouds-refurbish/blob/main/LICENSE)
[![Minecraft](https://img.shields.io/badge/Minecraft-1.20%20--%2026.x-brightgreen.svg)](https://www.minecraft.net/)
[![Iris + Sodium](https://img.shields.io/badge/Iris%20%2B%20Sodium-Required-orange.svg)](https://irisshaders.dev/)
[![LabPBR](https://img.shields.io/badge/Material-LabPBR%201.3-purple.svg)](https://shaderlabs.org/wiki/LabPBR_Material_Standard)

> **Edition Scope — Multi-Stage HDR Denoise & 3D Weather Integrated Edition (`High-Throughput GPU Tier`)**
> Flagship edition engineered for high-bandwidth GPUs on default `HIGH` – `RTX_MAX` (with automatic denoiser, 3D-cloud, and 3D-rain bypass on `POTATO`). Integrates 32 km evolving convective clouds with 4-tap 3D cloud shadows, 2-stage edge-preserving denoising, and 3D storm/snowflake optics with **zero extra `colortex` allocations**.

## Mifjpn-PT Series Comparison

Each edition compiles a distinct GLSL program topology and texture-fetch budget matched to its target hardware tier:

| Edition | Target Tier & Design Goal | Cloud & Sky Architecture | Denoiser & Weather Pipeline |
| :--- | :--- | :--- | :--- |
| **[`Mifjpn-PT`](https://github.com/mifjpn/mifjpn-pt)** | **Standard Single-Layer**<br>Entry to Midrange GPUs | 9 km planar 3D volumetric cloud slab (`192m`) + Chapman Rayleigh/Mie/ozone sky | Variance-guided temporal SSPT GI + 3D DDA raindrops & wet puddles |
| **[`Mifjpn-PT-Clouds`](https://github.com/mifjpn/mifjpn-pt-clouds)** | **Lightweight Dual-Layer Clouds**<br>Midrange GPUs | 22 km spherical cumulus (`320m`) + Cirrus/Cirrocumulus (`2400m`) + cobalt ozone sky | Lightweight temporal SSPT GI (zero extra spatial bilateral passes) |
| **`Mifjpn-PT-Clouds-Refurbish`** *(This Pack)* | **Multi-Stage HDR Denoise & 3D Storm**<br>High-Throughput GPUs | 32 km convective cumulus (`1024m`) + ±20-chunk 4-tap 3D cloud raycast shadows | 2-stage edge-preserving denoiser + 3D storm rain & protected snow pass |

---

## Key Architectural Additions (vs. `Mifjpn-PT-Clouds`)

- **32 km Evolving Convective Cumulus & 4-Tap 3D Cloud Shadows**: Dynamic convective parcel lifecycle (`CLOUD_MORPH`, `CLOUD_SCALE`, base `1024m` that lowers and thickens during rain/thunderstorms), adjustable upper Cirrus/Cirrocumulus deck (`CLOUD_HIGH_ALTITUDE = 2000`), and exact 4-tap 3D volumetric cloud shadow raycasting within ±20 chunks (`320m`).
- **Two-Stage Edge-Preserving Path-Trace Denoiser (`NOISE_REDUCTION`)**: Combines albedo-demodulated 2×2 quad-plane irradiance outlier clamping and distant firefly suppression in `deferred2` with a 9-tap depth & log-luminance bilateral filter in `final`, suppressing dark-interior Monte Carlo grain while keeping sign text and fine PBR details sharp.
- **3D Refractive Storm Curtains & Protected Snowflake Pipeline**: Replaces flat vanilla rain sheets with 3-layer DDA refractive rain curtains (`RAIN_DENSITY`, `RAIN_OPACITY`, `RAIN_THICKNESS`) that slant with `thunderStrength` and respect indoor/glass roofs. Snowflakes are routed through a dedicated post-deferred pass (`particles_weather` via `colortex12`/`13`) so white crystal flakes remain crisp against sky, clouds, water, foliage, and dark terrain without denoiser clamping or black shadow-map artifacts.
- **Night Contrast & Entity Saturation Controls**: Dedicated sliders for deep night shadow contrast vs. warm torchlight (`NIGHT_DARKNESS`), balanced mob/sign saturation (`ENTITY_SATURATION`), and `POTATO` preset auto-bypass (`NOISE_REDUCTION=0.00`, 2D cloud shadow fallback, vanilla weather fallback).

## Requirements & Verified Compatibility

- **Required Core**: Minecraft Java Edition `1.20` – `26.x` + **Sodium** + **Iris Shaders** *(including Reversed-Z player/entity shadows; OptiFine and Canvas are not supported)*.
- **Verified Mod & Pack Compatibility**:
  - **Physics Mod**: Verified with `PHYSICS_OCEAN_V3` waves, dynamic snow meshes, and snow particles *(Note for MC 26.3: if terrain or entity shadows disappear, set `Options -> Physics Settings -> Smoke` to `Off`)*.
  - **RealisticSeasons**: Verified with `SEASON_WEATHER_MODE` (`Auto` / `Force Rain` / `Force Snow`), seasonal transitions, rain, rain-thunderstorms, snowfall, and snow-thunderstorms.
  - **PBR Formats**: Tested with **LabPBR 1.3** (128x+) and **OldPBR (Legacy)** resource packs.

## Installation & Known Limitations

1. Place `Mifjpn-PT-Clouds-Refurbish.zip` into `.minecraft/shaderpacks/` *(do not unzip)* and select it in **Options → Video Settings → Shader Packs** *(when updating an existing ZIP while the game is running, switch Shaders to `Off` once and re-select the pack)*.
2. **Snowfall Under Transparent Ceilings (Glass / Skylights)**: Vanilla Minecraft and weather mods/plugins (Physics Mod, RealisticSeasons) evaluate spaces directly beneath glass blocks as open to Sky Light and spawn snow particles before the shader pipeline. Snowfall particle culling is intentionally delegated to vanilla/installed mods to avoid screen-space occlusion artifacts and FPS overhead.

## License

Distributed under the [MIT License](https://github.com/mifjpn/mifjpn-pt-clouds-refurbish/blob/main/LICENSE).

---

# Mifjpn-PT-Clouds-Refurbish — 多段HDRデノイズ＋3D天候統合版（日本語ドキュメント）

> **エディション位置付け：多段HDRデノイズ＋3D天候統合版（広帯域GPU向け最上位パイプライン）**
> 広帯域GPUでの標準運用（`HIGH`〜`RTX_MAX`）を主眼としつつ、`POTATO` プロファイル選択時には9タップデノイズ・4タップ3D雲影・3層DDA雨カーテンを自動バイパスして軽量化する最上位エディションです。追加 `colortex` バッファゼロで多段ノイズ抑制と3D気象光学を統合しています。

## シリーズ3エディションの比較

| エディション | 設計目的・対象GPU帯 | 雲・大気散乱アーキテクチャ | デノイズ・天候パイプライン |
| :--- | :--- | :--- | :--- |
| **[`Mifjpn-PT`](https://github.com/mifjpn/mifjpn-pt)** | **単層標準版**<br>エントリー〜ミドル帯GPU | 9km平面3Dボリューム雲（高度`192m`）＋ チャップマン球面大気 | 時間軸分散クランプSSPT GI ＋ 3D空間DDA雨滴・水たまり |
| **[`Mifjpn-PT-Clouds`](https://github.com/mifjpn/mifjpn-pt-clouds)** | **軽量2層球殻雲版**<br>ミドル帯GPU | 22km球殻積雲（高度`320m`）＋ 高層巻雲・うろこ雲（`2400m`）＋ 低濁度オゾン青空 | 軽量時間軸SSPT GI（重負荷な空間バイラテラル処理を省略） |
| **`Mifjpn-PT-Clouds-Refurbish`** *(本パック)* | **多段HDRデノイズ＋3D天候統合版**<br>広帯域GPU向け | 32km球殻対流雲（高度`1024m`）＋ ±20チャンク精密4タップ3D雲影 | 2段階エッジ保存デノイズ ＋ 3層DDA屈折雨カーテン＆雪結晶保護パス |

## 本エディション固有の技術機能・実機確認済みMod

- **32km球殻対流雲 ＆ 精密3D雲影**: 時間とともに湧き上がり変化する積雲セル（`CLOUD_MORPH` / `CLOUD_SCALE`、悪天候時の雲底低下・雲層肥大連動）、高度可変の高層巻雲・うろこ雲（`CLOUD_HIGH_ALTITUDE`）、および周囲±20チャンク（`320m`）の4タップ3Dレイキャスト雲影を搭載。
- **2段階エッジ保存デノイザー（`NOISE_REDUCTION`）**: `deferred2` のアルベド正規化2×2クワッド外れ値クランプと `final` の9タップ深度・対数輝度バイラテラルフィルタを組み合わせ、128x等のPBRテクスチャや看板文字の輪郭を保ったまま暗所のパストレース粒子ノイズを抑制。
- **3層DDA屈折雨カーテン ＆ 雪結晶フレーク保護パイプライン**: 雷雨（`thunderStrength`）で傾斜・加速し屋根・ガラス遮蔽に対応する3D雨筋と、雲・水面・デノイザーの上書きから白い六角雪結晶フレークを保護する専用粒子パス（`colortex12` / `13` 活用）を統合。
- **実機確認済み環境・Mod**: **Sodium + Iris**（MC `1.20` – `26.x` Reversed-Z・自キャラ影対応）、**Physics Mod**（`Ocean v3` 波浪・積雪メッシュ・降雪粒子）、**RealisticSeasons**（四季・雨・雨雷・雪・雪雷）、**LabPBR 1.3 / 旧PBR形式（OldPBR）**。

## 注意事項・ライセンス

- **ガラス天井直下の降雪について**: バニラおよび天候系Mod（Physics Mod / RealisticSeasons）の仕様上、ガラス等の透過ブロック直下は空光源（Sky Light）が貫通するためシェーダー前段で雪パーティクルがスポーンします。画面空間カリングによるアーティファクトや負荷増大を避けるため、降雪粒子の発生制御はゲーム本体および導入Mod側の仕様に委任しています。
- **Physics Mod 併用時（MC 26.3）**: 地形やエンティティの影が消える場合は `Options -> Physics Settings -> Smoke` を `Off` に設定してください。またゲーム起動中にZIPを上書き更新した場合は、一度シェーダーを `Off` にしてから再選択してください。
- **ライセンス**: [MIT License](https://github.com/mifjpn/mifjpn-pt-clouds-refurbish/blob/main/LICENSE)
