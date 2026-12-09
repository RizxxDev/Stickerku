# Design System Master File — StikerKu

> **LOGIC:** Global source of truth for **StikerKu** UI/UX (`Refined WhatsApp Emerald Studio`).
> **Modes:** Dark Studio (default) + Light Mode, with permanent Dark Studio Well (`#0D141B`) behind the 512×512 sticker canvas.

---

**Project:** StikerKu (`com.stikerku.stikerku`)
**Curated:** 2026-12-09
**Category:** Mobile Photo & Animated Sticker Editor (Flutter + Native Android)
**Token file:** `tokens.json` (W3C Design Tokens Community Group JSON)

---

## Global Rules

### Color Palette (Contrast ≥ 4.5:1 Verified)

| Semantic Token | Dark Studio (Default) | Light Mode | Role |
| :--- | :--- | :--- | :--- |
| `surfaceBase` | `#0A0F14` | `#F4F7F5` | Page scaffold background |
| `surfaceCard` | `#121A22` | `#FFFFFF` | Cards, sheets, tool panels |
| `surfaceElevated` | `#1A2632` | `#EBF1ED` | Inputs, secondary tiles, chips |
| `studioCanvasBg` | `#0D141B` | `#0D141B` | Permanent dark canvas well for crisp white sticker outlines |
| `borderSubtle` | `#263642` | `#D2DDD6` | Borders & dividers |
| `emerald` (Primary) | `#25D366` | `#0F8A47` | Primary CTA & WhatsApp accent (`onPrimary`: `#052010` / `#FFFFFF`) |
| `emeraldBright` | `#34E87A` | `#0C7A3E` | Active text/icon highlights |
| `animatedViolet` | `#9D85FF` | `#6344E8` | Animated sticker (`Bergerak`) accent |
| `audioAmber` | `#FFB300` | `#B46900` | Audio sticker (`With Audio`) accent |
| `dangerCoral` | `#FF5C5C` | `#D32F2F` | Destructive actions & recording stop |
| `textPrimary` | `#F2F6F8` | `#0F1C15` | Primary headings & body (`>= 16:1`) |
| `textSecondary` | `#9FB3BF` | `#4A5F54` | Subtitles & metadata (`>= 6.3:1`) |
| `checkerLight` / `checkerDark` | `#1F2B34` / `#151E25` | `#DDE5E0` / `#CBD6CF` | Transparency checkerboard |

### Typography (Offline Bundled from Fontshare.com)

- **Display / Heading (`display*`, `headline*`, `titleLarge`)**: **Cabinet Grotesk** (`700 Bold`, `800 Extrabold`) — `assets/fonts/CabinetGrotesk-*.ttf`
- **Body / UI / Labels (`titleMedium`, `body*`, `label*`)**: **Plus Jakarta Sans** (`400 Regular`, `500 Medium`, `600 SemiBold`, `700 Bold`) — `assets/fonts/PlusJakartaSans-*.ttf`
- **Minimum Size Rule**: All readable UI labels and body text are **≥ 12px** (`bodySmall = 12`, `labelSmall = 12`, line-height `1.35–1.5`).

### Spacing, Radius & Motion Rhythm (4/8dp Grid)

| Token | Value | Usage |
| :--- | :--- | :--- |
| `AppSpacing.xs` | `4dp` | Tight badge/icon gaps |
| `AppSpacing.sm` | `8dp` | Minimum gap between adjacent touch targets |
| `AppSpacing.md` | `12dp` | Compact card padding / horizontal list gap |
| `AppSpacing.lg` | `16dp` | Standard screen & card padding |
| `AppSpacing.xl` | `20dp` | Sheet padding & section spacing |
| `AppSpacing.xxl` | `24dp` | Major vertical breaks |
| `AppRadius` | `sm 10` / `md 14` / `lg 20` / `xl 24` | Consistent rounded corners |
| `AppMotion` | `fast 120ms` / `normal 220ms` / `sheet 280ms` | Context-aware timings; skip/shorten under `disableAnimations` |

---

## Mobile App Pre-Delivery Rules (`pro-rules.md`)

- [x] Material / vector icons (`Icons.*`) for all structural UI; emojis reserved strictly for sticker content/tags.
- [x] Touch targets **≥ 48×48dp** on Android (`minimumSize: Size(48, 48)` on buttons/icon controls) with ≥ 8dp spacing.
- [x] Normal text contrast **≥ 4.5:1** and icon/border contrast **≥ 3:1** in both Dark and Light mode.
- [x] Respect `MediaQuery.disableAnimationsOf(context)` (*reduced motion*) in Splash and Editor motion previews.
- [x] Explicit `Semantics` labels on icon-only controls and meaningful interactive elements.
- [x] Safe-area compliance (`SafeArea`) on headers, sticky bottom CTAs, and editor toolbars.
