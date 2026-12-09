# Graph Report - App Maker Sticker  (2026-12-09)

## Corpus Check
- Corpus is ~35,205 words - fits in a single context window. You may not need a graph.

## Summary
- 878 nodes · 1206 edges · 38 communities (27 shown, 11 thin omitted)
- Extraction: 99% EXTRACTED · 1% INFERRED · 0% AMBIGUOUS · INFERRED: 11 edges (avg confidence: 0.93)
- Token cost: 0 input · 0 output

## Community Hubs (Navigation)
- Editor Tool Panels UI
- Editor Screen & Controls
- Design System & Docs
- Sticker Canvas & Snap Guides
- Editor Layer & Document Models
- AppTheme Tokens & ThemeService
- Finalize Sticker Screen
- Sticker Canvas & Snap Guides
- Home Screen & Quick Create
- AppTheme Tokens & ThemeService
- Audio Recording & Playback
- MainActivity MethodChannel
- Splash Screen & Reduced Motion
- Native Video & MP4 Muxer
- Pack Detail & Preview Modal
- WhatsApp Sticker Provider
- StickerPack Model & Schema
- Sticker Renderer & Motion
- StickerItem Model & JSON
- Sticker & Tool Enum Types
- Unit & Widget Test Suite
- AppTheme Tokens & ThemeService
- Flutter Native Bridge Service
- Media Source Sheet UI
- Background Cutout & Magic Wand
- Editor Tool Panels UI
- StickerPack Model & Schema
- Checkerboard Transparency Painter
- Sticker Canvas & Snap Guides
- Android Launcher Icon (xhdpi)
- Android Launcher Icon (hdpi)
- Android Launcher Icon (mdpi)
- Android Launcher Icon (xxhdpi)
- Android Launcher Icon (xxxhdpi)

## God Nodes (most connected - your core abstractions)
1. `StickerContentProvider` - 13 edges
2. `VideoMediaHelper` - 12 edges
3. `Bug Log, Lessons & Prevention Rules (docs/bugs-and-lessons.md)` - 11 edges
4. `WebpEncoder` - 10 edges
5. `StikerKu Documentation Index & Directory Map (docs/README.md)` - 10 edges
6. `MainActivity` - 9 edges
7. `StikerKu Workspace Agent Guide (AGENTS.md)` - 9 edges
8. `StikerKu Project README (README.md)` - 9 edges
9. `StikerKu Core Architectural Invariants` - 8 edges
10. `Editor & Media Pipeline Documentation (docs/editor-and-media-pipeline.md)` - 8 edges

## Surprising Connections (you probably didn't know these)
- `StikerKu Core Architectural Invariants` --references--> `BUG-003: Release Build Uses Debug Signing Config (Open Pre-Release Blocker)`  [INFERRED]
  AGENTS.md → docs/bugs-and-lessons.md
- `Flutter Quick Verification Commands (pub get, analyze, test)` --conceptually_related_to--> `StikerKu Test Suite Coverage (test/widget_test.dart)`  [INFERRED]
  README.md → docs/development-and-testing.md
- `StikerKu Core Architectural Invariants` --references--> `BUG-001: android/local.properties Linux Devbox Paths on Windows (Open)`  [INFERRED]
  AGENTS.md → docs/bugs-and-lessons.md
- `StikerKu Project README (README.md)` --references--> `Four WhatsApp Sticker Modes (No Audio, With Audio MP4, Bergerak WebP, Bergerak + Audio)`  [EXTRACTED]
  README.md → docs/README.md
- `Normalized 512x512 Canvas, Center Snap Guides (+/-8px) & Dark Studio Well` --references--> `Dark Studio & Light Mode Color Tokens + Permanent Dark Studio Well (#0D141B)`  [INFERRED]
  docs/editor-and-media-pipeline.md → design-system/stikerku/MASTER.md

## Import Cycles
- None detected.

## Hyperedges (group relationships)
- **Dart-to-Kotlin Native Media & WhatsApp Export Bridge** — docs_native_android_and_whatsapp_nativebridgeservice, docs_native_android_and_whatsapp_mainactivity, docs_native_android_and_whatsapp_webpencoder, docs_native_android_and_whatsapp_videomediahelper, docs_native_android_and_whatsapp_stickercontentprovider [EXTRACTED 1.00]
- **StikerKu Living Documentation & Knowledge Sync Hub** — agents_stikerku_workspace_agent_guide, agents_living_documentation_protocol, docs_readme_documentation_index, docs_bugs_and_lessons_doc, docs_development_and_testing_doc, docs_readme_graphify_knowledge_graph [EXTRACTED 1.00]
- **512x512 Canvas Editor, Cutout, Motion Rendering & Storage Pipeline** — docs_architecture_editordocument, docs_editor_and_media_pipeline_canvas_512, docs_editor_and_media_pipeline_eight_tools, docs_editor_and_media_pipeline_segmentationservice, docs_editor_and_media_pipeline_stickerrenderer, docs_architecture_finalizestickerscreen, docs_architecture_storageservice [EXTRACTED 1.00]
- **StikerKu Design System, Bundled Fonts & Dark Studio Well Alignment** — design_system_stikerku_master_emerald_studio, design_system_stikerku_master_color_tokens, design_system_stikerku_master_typography, docs_architecture_material_ui_convention, docs_architecture_themecontroller, pubspec_bundled_fonts [EXTRACTED 1.00]
- **StikerKu Verification, Build Toolchain & Bug Prevention Loop** — docs_development_and_testing_doc, docs_development_and_testing_toolchain, docs_development_and_testing_widget_test, docs_bugs_and_lessons_doc, docs_bugs_and_lessons_bug_001, docs_bugs_and_lessons_bug_005 [EXTRACTED 1.00]

## Communities (38 total, 11 thin omitted)

### Community 0 - "Editor Tool Panels UI"
Cohesion: 0.03
Nodes (55): activeTool, bgColor, brushColor, brushSize, build, _buildAudioPanel, _buildBrushPanel, _buildCropPanel (+47 more)

### Community 1 - "Editor Screen & Controls"
Cohesion: 0.04
Nodes (51): _activeFrameIndex, _activeTool, _addEmoji, _addOrEditText, _audioService, _brushColor, _brushSize, build (+43 more)

### Community 2 - "Design System & Docs"
Cohesion: 0.07
Nodes (52): StikerKu Workspace Agent Guide (AGENTS.md), Dark Studio & Light Mode Color Tokens + Permanent Dark Studio Well (#0D141B), StikerKu Design System Master (Refined WhatsApp Emerald Studio), Mobile Accessibility & Pre-Delivery Rules (48dp Targets, Reduced Motion, Semantics, SafeArea), 4/8dp Spacing Grid, Radius & Motion Rhythm (AppSpacing, AppRadius, AppMotion), Offline Fontshare Typography (Cabinet Grotesk & Plus Jakarta Sans, >= 12px), HTML Preview Button States, Card, Form Validation & Reduced Motion CSS, StikerKu Design System HTML Preview (preview.html) (+44 more)

### Community 3 - "Sticker Canvas & Snap Guides"
Cohesion: 0.04
Nodes (49): activeBaseImage, activeTool, _applyCenterSnap, baseImage, brushColor, brushSize, build, color (+41 more)

### Community 4 - "Editor Layer & Document Models"
Cohesion: 0.04
Nodes (49): addMoreToPackId, audioDurationMs, audioPath, audioTitle, backgroundColor, BrushStroke, brushStrokes, color (+41 more)

### Community 5 - "AppTheme Tokens & ThemeService"
Cohesion: 0.04
Nodes (43): animatedViolet, AppMotion, AppRadius, AppSpacing, AppTheme, audioAmber, bgDark, bodyFont (+35 more)

### Community 6 - "Finalize Sticker Screen"
Cohesion: 0.05
Nodes (40): _addSavedPackToWhatsApp, _audioService, _authorCtrl, build, _buildFormSection, _buildSavedSection, color, _compatiblePacks (+32 more)

### Community 7 - "Sticker Canvas & Snap Guides"
Cohesion: 0.06
Nodes (33): StikerKuApp, _StikerKuAppState, EditorScreen, _EditorScreenState, FinalizeStickerScreen, _FinalizeStickerScreenState, OpeningSplashScreen, _OpeningSplashScreenState (+25 more)

### Community 8 - "Home Screen & Quick Create"
Cohesion: 0.05
Nodes (32): _activeFilter, _audioService, build, _buildEmptyState, _buildPackCard, _buildQuickCreateStrip, color, createState (+24 more)

### Community 9 - "AppTheme Tokens & ThemeService"
Cohesion: 0.06
Nodes (25): deletePack, deleteStickerFromPack, fillPlaceholdersForWhatsApp, getAudioDir, getExportsDir, getLastAuthor, getPackDir, getRootDir (+17 more)

### Community 10 - "Audio Recording & Playback"
Cohesion: 0.06
Nodes (23): AudioPickResult, AudioService, _currentRecordingPath, dispose, durationMs, _ensurePlayer, _ensureRecorder, _isRecording (+15 more)

### Community 12 - "Splash Screen & Reduced Motion"
Cohesion: 0.06
Nodes (25): alignment, build, color, createState, didChangeDependencies, dispose, duration, _entryController (+17 more)

### Community 14 - "Pack Detail & Preview Modal"
Cohesion: 0.08
Nodes (21): _audioService, build, color, createState, _deletePack, _deleteSticker, dispose, _handleAddToWhatsApp (+13 more)

### Community 16 - "StickerPack Model & Schema"
Cohesion: 0.08
Nodes (20): author, copyWith, createdAtMs, createSafeIdentifier, fromJson, hasAudioStickers, hasPlaceholders, identifier (+12 more)

### Community 17 - "Sticker Renderer & Motion"
Cohesion: 0.09
Nodes (19): buildCropClipPath, canvasSize, computeMotionTransform, decodeUiImage, drawBrushStrokes, drawEmojiLayer, _drawPolyline, drawSilhouetteOutline (+11 more)

### Community 18 - "StickerItem Model & JSON"
Cohesion: 0.10
Nodes (18): audioDurationMs, audioPath, createdAtMs, emojis, frameDurationMs, fromJson, hasAudio, id (+10 more)

### Community 19 - "Sticker & Tool Enum Types"
Cohesion: 0.10
Nodes (13): animated, animatedWithAudio, audio, blinkText, CropShape, EditorTool, fromFlags, fromName (+5 more)

### Community 20 - "Unit & Widget Test Suite"
Cohesion: 0.11
Nodes (4): _createTestPngBytes, fromList, image, main

### Community 21 - "AppTheme Tokens & ThemeService"
Cohesion: 0.13
Nodes (10): build, createState, dispose, initState, loadSavedMode, main, _ownsController, splashDuration (+2 more)

### Community 22 - "Flutter Native Bridge Service"
Cohesion: 0.12
Nodes (12): addStickerPackToWhatsApp, _channel, checkWhatsAppInstalled, createLoopingMp4WithAudio, createTrayIcon, encodeAnimatedWebP, encodeStaticWebP, extractAudioFromVideo (+4 more)

### Community 23 - "Media Source Sheet UI"
Cohesion: 0.15
Nodes (9): accent, build, icon, MediaSourceChoice, onTap, show, subtitle, targetPackName (+1 more)

### Community 24 - "Background Cutout & Magic Wand"
Cohesion: 0.17
Nodes (3): autoCutoutPortrait, magicWandCutout, SegmentationService

### Community 25 - "Editor Tool Panels UI"
Cohesion: 0.17
Nodes (11): _FinalizeStepIndicator, _TypePill, _CapabilityBadge, _FloatingBadge, _PeelingStickerLogo, _InfoTag, _ColorDotRow, EditorToolPanel (+3 more)

### Community 26 - "StickerPack Model & Schema"
Cohesion: 0.22
Nodes (4): StickerPack, ShortPackAction, _showShortPackDialog, WhatsAppExportHelper

### Community 27 - "Checkerboard Transparency Painter"
Cohesion: 0.22
Nodes (6): cellSize, darkColor, forTokens, lightColor, paint, shouldRepaint

### Community 28 - "Sticker Canvas & Snap Guides"
Cohesion: 0.50
Nodes (3): _StickerEmblemPainter, CheckerboardPainter, _StickerCanvasPainter

### Community 29 - "Android Launcher Icon (xhdpi)"
Cohesion: 0.67
Nodes (3): Android xhdpi Mipmap Launcher Resource, Android xhdpi Launcher Icon (Flutter Logo), Default Flutter Ribbon Logo

## Knowledge Gaps
- **547 isolated node(s):** `themeController`, `splashDuration`, `_ownsController`, `main`, `loadSavedMode` (+542 more)
  These have ≤1 connection - possible missing edges or undocumented components. (Counts symbols only; 643 node(s) total have ≤1 connection when file, concept and rationale nodes are included.)
- **11 thin communities (<3 nodes) omitted from report** — run `graphify query` to explore isolated nodes.

## Suggested Questions
_Questions this graph is uniquely positioned to answer:_

- **Why does `WebpEncoder` connect `MainActivity MethodChannel` to `Native Video & MP4 Muxer`?**
  _High betweenness centrality (0.021) - this node is a cross-community bridge._
- **What connects `themeController`, `splashDuration`, `_ownsController` to the rest of the system?**
  _547 weakly-connected nodes found - possible documentation gaps or missing edges._
- **Should `Editor Tool Panels UI` be split into smaller, more focused modules?**
  _Cohesion score 0.034482758620689655 - nodes in this community are weakly interconnected._
- **Why does `EditorTool` connect `Sticker & Tool Enum Types` to `Editor Tool Panels UI`, `Editor Screen & Controls`, `Sticker Canvas & Snap Guides`?**
  _High betweenness centrality (0.016) - this node is a cross-community bridge._
- **Should `Editor Screen & Controls` be split into smaller, more focused modules?**
  _Cohesion score 0.03571428571428571 - nodes in this community are weakly interconnected._
- **Should `Design System & Docs` be split into smaller, more focused modules?**
  _Cohesion score 0.06801346801346801 - nodes in this community are weakly interconnected._
- **Should `Sticker Canvas & Snap Guides` be split into smaller, more focused modules?**
  _Cohesion score 0.03773584905660377 - nodes in this community are weakly interconnected._