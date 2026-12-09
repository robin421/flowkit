# Design System: Flowkit (Quantumult X & Apple Native Aesthetic)

## 1. Visual Theme & Atmosphere
Inspired directly by Quantumult X, Surge, and native Apple iOS/macOS Pro apps (Settings, Control Center, Apple Welcome Sheets). The atmosphere is ultra-clean, crisp, restrained, and authentically native—never like a web dashboard or SaaS admin panel. It achieves luxury through surgical clarity, generous breathing room, pure neutral surfaces with zero muddy blue-gray tint, crisp iOS-style rounded colored icon squares with white glyphs, clean inset-grouped cards, tactile toggle tiles, and effortless typographic rhythm.

## 2. Color Palette & Semantic Roles

### Pure Light Mode (Primary Signature Aesthetic — Crisp, Airy, Native)
- **System Grouped Canvas** (`#F2F2F7`) — Pure cool-neutral Apple grouped background; never muddy or beige
- **Pure Ceramic Card** (`#FFFFFF`) — Clean borderless inset-grouped cards and elevated tiles with ultra-soft ambient lift (`0 1px 3px rgba(0,0,0,0.04)`)—no harsh grey borders around cards
- **Frosted Translucent Chrome** (`rgba(249, 249, 251, 0.82)`) — macOS sidebar, navigation bar, and iOS bottom tab bar with `backdrop-filter: blur(24px) saturate(180%)`
- **Hairline Inset Separator** (`rgba(60, 60, 67, 0.12)`) — Razor-thin `0.5px` inset divider between list rows only
- **Primary Ink** (`#1C1C1E`) — Crisp near-black titles and primary labels
- **Secondary Ink** (`#6E6E73`) — Calm gray for hostnames, subtitles, and metadata (`#8E8E93` is only 3.3:1 on white and fails body-text contrast; dark mode keeps `#8E8E93`)
- **Tertiary Ink** (`#AEAEB2`) — Chevrons, timestamps, and subtle hints
- **Apple System Blue Accent** (`#007AFF`) — Clean, unmistakable primary action accent, active tabs, and selection tint

### Pure Dark Mode Companion (True Neutral OLED Obsidian — Zero Muddy Blue Tint)
- **True Obsidian Canvas** (`#0B0B0D`) — Deep pure neutral dark backdrop (never muddy `#0a1421` navy-blue!)
- **Neutral Graphite Card** (`#1C1C1E`) — Crisp neutral dark grouped cards and control tiles
- **Elevated Graphite** (`#2C2C2E`) — Popovers, active pills, and secondary buttons
- **Dark Hairline** (`rgba(255, 255, 255, 0.09)`) — Subtle inset separators
- **Pure White Ink** (`#FFFFFF`) and **Muted Gray Ink** (`#8E8E93`)

### Signature Colored App-Style Icon Squares & Telemetry Accents (Quantumult X DNA)
Each functional module is anchored by a `28px–32px` rounded-square (`border-radius: 7px–8px`) solid/subtle-gradient icon tile containing a crisp centered white vector glyph:
- **System Green (`#34C759`)** — Active capture toggle, MitM trusted, HTTP `2xx`, `POST`
- **System Blue (`#007AFF`)** — Proxy / Network, HTTP `3xx`, `GET`
- **System Indigo (`#5856D6`)** — Rewrite rules & Map Remote
- **System Teal (`#30B0C7`)** — Local Mock (Map Local) & Phone Pairing
- **System Orange (`#FF9500`)** — Breakpoints, HTTP `4xx`, `PUT/PATCH`, Attention needed
- **System Red (`#FF3B30`)** — Errors, HTTP `5xx`, `DELETE`, Stop capture

## 3. Typography Rules
- **UI Font:** `-apple-system, SF Pro Display, SF Pro Text, PingFang SC` — Clean Apple native hierarchy: bold generous page titles (`22px–28px`, tracking `-0.02em`), crisp `14px–15px` row titles (weight `500–600`), calm `12px–13px` secondary captions
- **Monospace Telemetry:** `SF Mono, JetBrains Mono` with mandatory `tabular-nums` for status codes, latency (`ms`), payload size, URL paths, IP addresses, and JSON bodies
- **Banned:** Heavy condensed fonts, uppercase tracked web-dashboard labels, decorative fonts

## 4. Signature Components (Quantumult X & Apple Pro Craft)
- **Inset-Grouped List Cards:** Borderless `#FFFFFF` (Light) or `#1C1C1E` (Dark) rounded containers (`14px` radius) with inset `0.5px` row dividers. Each row pairs a crisp colored icon square on the left, clean title in the middle, and right-aligned value, green iOS toggle switch, or disclosure chevron.
- **Control Center Module Tiles (2x2 / 4-up Bento Grid):** Quantumult X inspired tactile switch tiles for core modules (`HTTPS 解密`, `重写规则`, `本地 Mock`, `手机连接`). Each tile shows a vibrant icon circle/square, module name, concise live status (`已开启 · 3 条生效` / `未开启`), and a smooth toggle state—effortlessly scannable in one glance.
- **Clean Network Activity Rows (No Excel-Like Grid Tables):** Instead of cramped multi-column spreadsheets, traffic items render as spacious, airy rows with a soft method badge, clear bold path, subtle gray domain, right-aligned monospace status code + latency + size, and tiny crisp semantic tags (`改写`, `Mock`, `断点`).
- **Apple-Style Welcome & Setup Wizard:** Calm, spacious, single-focus modal with generous whitespace. Each step focuses on ONE concept only—never cramming multiple complex dashboards into a single modal. Uses a clean centered icon emblem, bold title, concise 3–4 row icon-list (like Apple onboarding sheets), and a single clean rounded primary CTA pill at the bottom.
- **Minimal Native Toolbar & Bottom Tab Bar:** Ultra-clean chrome with frosted glass blur, large primary power/capture toggle pill (Quantumult X style), and zero button clutter.

## 5. Layout Principles
- Extreme restraint and generous negative space: every screen feels calm, ordered, and effortless to understand in 2 seconds.
- Zero boxed borders around cards—rely on canvas-vs-card contrast (`#F2F2F7` vs `#FFFFFF` in light, `#0B0B0D` vs `#1C1C1E` in dark) and whisper-soft elevation.
- Mobile uses native 3-tab bottom bar (`活动`, `控制`, `规则`) with clean grouped cards; macOS uses native frosted sidebar, ultra-clean top bar, airy activity stream, and serene JSON inspector.

## 6. Anti-Patterns (Strictly Banned)
- NO muddy blue-gray dark themes (`#0a1421`, `#131c29`, `#17202d`, `#222a38`)
- NO cramped SaaS web-admin dashboards, boxed grid tables, or heavy card outlines
- NO cramming 6+ widgets or dual complex columns into an onboarding modal
- NO glowing neon buttons, AI purple gradients, or emojis
- NO UI demo-data buttons or marketing vanity numbers

## 7. Cross-Platform Consistency Contract (Mac · iOS · Android)
The three apps must read as one product. The Mac app is the reference; tokens live in `Apps/FlowkitMac/DesignTokens.swift`, `Apps/FlowkitIOS/IOSDesignTokens.swift` and `Apps/FlowkitAndroid/.../ui/Theme.kt`.

- **Semantic colors carry light/dark pairs everywhere**: green `#34C759/#30D158`, blue `#007AFF/#0A84FF`, orange `#FF9500/#FF9F0A`, red `#FF3B30/#FF453A`, indigo `#5856D6/#5E5CE6`, teal `#30B0C7/#40C8E0`. iOS uses the matching `UIColor.system*`.
- **Dark canvas** is `#0B0B0D` on Mac and Android; iOS uses `systemGroupedBackground`.
- **Status color**: 2xx green · 3xx blue · 4xx orange · 5xx red · in-flight and breakpoint orange · failed/dropped red. Never yellow (it fails contrast as text).
- **Method color**: GET blue · POST green · PUT/PATCH orange · DELETE red · CONNECT secondary ink · anything else indigo.
- **Flow badges** (same words, same colors): 断点 orange (mobile: 在 Mac 上等待断点) · 本地 Mock teal · 转发 indigo · 改写 indigo (only when not mapped) · 重放 blue · 未解密 secondary ink.
- **Favorites**: star and swipe action are orange.
- **Type filter order**: 全部 · JSON · 文档/网页 · 图片 · JS · CSS · WS · 媒体 · 其他.
- **Selection tint**: primary blue at 10% (light) / 18% (dark).
- **Card radius**: 14 on Mac, 16 on iOS and Android.
- **Accessibility floor** (ui-ux-pro-max checklist): icon-only controls have a spoken label, tap targets are at least 44pt (iOS) and 48dp (Android), selected chips expose a selected state, and state is never shown by color alone (status code text always sits next to its color).
