# Design System Master File — StikerKu

> **LOGIC:** 3-Layer Source of Truth (`Primitive → Semantic → Component`) untuk **StikerKu** UI/UX (**Pro Creative Studio**).
> **Modes:** Dark Studio (default) + Light Mode, dengan *Dark Studio Well* (`#0D141B`) permanen di belakang kanvas stiker 512×512.

---

**Project:** StikerKu (`com.stikerku.stikerku`)
**Updated:** 2026-12-13
**Category:** Mobile Photo & Animated Sticker Studio (Flutter + Native Android)
**Token file:** `tokens.json` (W3C 3-Layer Design Tokens JSON)

---

## 1. Arsitektur Token 3-Layer

1. **Layer 1 — Primitives (`AppPrimitives`)**: Skala hex mentah (`slate950..slate100`, `mint50..mint350`, `emerald200..950`, `amber`, `violet`, `sky`, `coral`). Komponen UI **tidak boleh** menulis `Color(0xFF...)` langsung kecuali swatch pigmen kuas stiker.
2. **Layer 2 — Semantic (`StikerKuTokens`)**: Memetakan makna peran permukaan, border, teks, scrim, dan aksen fitur untuk tema Dark & Light.
3. **Layer 3 — Component (`AppTheme` + `stiker_ui.dart`)**: Mengatur state interaktif (`Default`, `Pressed`, `Selected`, `Focused`, `Disabled`) melalui `WidgetStateProperty` & `StudioPressable`.

### Layer 2 Semantic Palette (Contrast ≥ 4.5:1 Verified)

| Semantic Token | Dark Studio (Default) | Light Mode | Role |
| :--- | :--- | :--- | :--- |
| `surfaceBase` | `slate950` (`#0A0F14`) | `mint50` (`#F4F7F5`) | Page scaffold background |
| `surfaceCard` | `slate900` (`#121A22`) | `#FFFFFF` | Cards, sheets, tool panels |
| `surfaceElevated` | `slate800` (`#1A2632`) | `mint100` (`#EBF1ED`) | Secondary surfaces, menus, disabled fill |
| `surfaceGlass` | `slate850` (`#16212C`) | `mint75` (`#F6FAF7`) | Card top gradient & input fill |
| `surfaceInteractive` | `slate750` (`#1E2C3A`) | `mint150` (`#E2ECE6`) | Pressed / active container fill |
| `studioCanvasBg` | `slate925` (`#0D141B`) | `slate925` (`#0D141B`) | Permanent dark canvas well |
| `borderSubtle` | `slate700` (`#263642`) | `mint200` (`#D2DDD6`) | Hairline 1px borders & dividers |
| `borderHighlight` | `slate600` (`#334756`) | `mint300` (`#C2D4C9`) | Elevated card highlights & sheet handles |
| `borderActive` | `emerald500` (`#25D366`) | `emerald700` (`#0F8A47`) | Focus, selected chip/dock borders |
| `shadowColor` | `#66000000` | `#140F1C15` | Ambient elevation shadow |
| `scrimOverlay` | `#CC0A0F14` | `#A60F1C15` | Canvas AI processing overlay & scrim |
| `emerald` (Primary) | `#25D366` | `#0F8A47` | Primary CTA (`onEmerald`: `#052010` / `#FFFFFF`) |
| `emeraldBright` | `#34E87A` | `#0C7A3E` | Active highlights & links |
| `animatedViolet` | `#9D85FF` | `#6344E8` | Animated sticker (`Bergerak`) accent |
| `audioAmber` | `#FFB300` | `#B46900` | Audio sticker (`With Audio`) accent |
| `cameraSky` | `#38BDF8` | `#0277BD` | Camera source tile accent |
| `dangerCoral` | `#FF5C5C` | `#D32F2F` | Destructive actions & recording stop |
| `textPrimary` | `slate100` (`#F2F6F8`) | `forest950` (`#0F1C15`) | Primary headings & body (`>= 16:1`) |
| `textSecondary` | `slate400` (`#9FB3BF`) | `forest600` (`#4A5F54`) | Subtitles & metadata (`>= 6.3:1`) |
| `textMuted` | `slate500` (`#6E8290`) | `forest500` (`#6E8277`) | Disabled foreground & placeholders |

---

## 2. Layer 3 Component State Matrix

| Component | Default | Pressed | Selected / Focused | Disabled |
| :--- | :--- | :--- | :--- | :--- |
| **ElevatedButton** | `emerald` / `onEmerald` | `emeraldBright` (dark) / `emeraldDim` (light) | Focus border | `surfaceElevated` / `textMuted` |
| **OutlinedButton** | `transparent`, `borderHighlight` | `surfaceInteractive`, `borderActive` | `borderActive` (`1.4px`) | `borderSubtle` / `textMuted` |
| **ChoiceChip** | `surfaceGlass`, `borderSubtle` | Ripple | `emerald` tint (`0.22`/`0.16`), `borderActive` | Muted |
| **StudioDockTile** | `surfaceCard`, `borderSubtle` | Scale `0.97` (`120ms`) | Top emerald bar `2.5px`, active tint + border | — |
| **PopupMenuButton** | `surfaceElevated`, `borderHighlight`, radius `20` | Highlight | — | — |

---

## 3. Tipografi, Spacing, & Primitif Komponen (`stiker_ui.dart`)

- **Font**: **Cabinet Grotesk** (Display/Heading) & **Plus Jakarta Sans** (Body/UI, min `12px`), `>= 48×48dp` touch target, `MediaQuery.disableAnimationsOf` compliant.
- **Primitif UI**:
  - `StudioPressable`: Micro-interaction tekan (`AnimatedScale` `0.97`, skip saat reduced motion).
  - `StudioSurfaceCard`: Hairline gradient container ber-`StudioPressable` opsional.
  - `StudioSectionHeader`: Header bagian huruf kapital halus + opsional badge/trailing.
  - `StudioSkeletonList`: Kartu skeleton berdenyut lembut saat memuat daftar pack (`HomeScreen`).
  - `StudioProcessingOverlay`: Overlay buram elegan di atas kanvas saat Auto Cutout AI / Magic Wand berjalan.
  - `StudioDockTile`: Tile dock alat studio bawah dengan indikator garis aktif & titik fitur.
  - `TintedIconWell`, `StatusPill`, `SheetScaffoldHeader`, `WaReadinessBar`.
