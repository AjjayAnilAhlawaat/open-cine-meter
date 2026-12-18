# Open Cine Meter — Design & Motion Specification

## 1. Visual Direction
A dark matte cinema instrument laid over a full-bleed live camera viewfinder. High-contrast numeric telemetry, 1px hairline borders, stepped charcoal surfaces, and optical spectrum scales (Kelvin warm-to-cool and Green-to-Magenta tint). Zero decorative gradients or glowing shadows outside the functional optical bars.

## 2. Three-Tier Token System

### Tier 1 — Primitives (`CinePrimitives`)
- `neutral950`: `#0D0D0E` (viewfinder / demo canvas fallback)
- `neutral900`: `#1E1E20` (instrument card base)
- `neutral850`: `#262629` (sheet background)
- `neutral800`: `#2A2A2D` (elevated picker tray / interactive chip)
- `neutral750`: `#343438` (pressed / active surface)
- `neutral700`: `#38383C` (1px hairline border)
- `neutral400`: `#6E6E73` (muted tick & metadata ink)
- `neutral300`: `#9A9AA0` (secondary label ink)
- `neutral50`:  `#F5F5F7` (primary readout & icon ink)
- `pureWhite`:  `#FFFFFF` (shutter ring, thumb indicator, pure neutral midpoint)
- `kelvin2000`: `#FF6B1A`
- `kelvin3500`: `#FFA74F`
- `kelvin5200`: `#FFFFFF`
- `kelvin6200`: `#8EC5FF`
- `kelvin7000`: `#2D7FF9`
- `tintGreen`:  `#8FF0A4`
- `tintMid`:    `#FFFFFF`
- `tintMagenta`: `#E88CE8`
- `statusAlert`: `#FF453A`
- `statusMatch`: `#30D158`

### Tier 2 — Semantic (`CineColors`)
- `canvas`: `neutral950`
- `instrumentSurface`: `neutral900` @ 94% alpha
- `sheetSurface`: `neutral850`
- `traySurface`: `neutral800`
- `activeSurface`: `neutral750`
- `hairline`: `neutral700`
- `textPrimary`: `neutral50`
- `textSecondary`: `neutral300`
- `textMuted`: `neutral400`
- `shutterFill`: `pureWhite`
- `holdAccent`: `statusAlert`
- `matchAccent`: `statusMatch`

### Tier 3 — Component Tokens (`CineRadii`, `CineSpacing`, `CineTypography`, `CineMotion`)
- Instrument card corner radius: `20px`
- Sheet corner radius: `24px`
- Picker chip radius: `10px`
- Minimum interactive hit target: `44x44px`
- Mandatory `FontFeature.tabularFigures()` on every numeric telemetry readout, exposure parameter, ND readout, and delta strip so live updates never jitter horizontally.
- Hero Kelvin readout: `52px`, weight `600`, letter-spacing `-1.5` (`-0.03em`), height `1.04`.

## 3. Motion Choreography
- Curves: `Curves.easeOutCubic` (no ease-in entrances, no spring overshoot).
- Tactile press scale (`0.95` on shutter, `0.97` on action buttons): `120ms` (`<= 160ms`).
- Inline parameter picker tray reveal/collapse: `180ms` (`<= 200ms`).
- Bottom sheet transitions: `260ms` (`<= 300ms`).
- Spot reticle fade/settle: `180ms`.
- Respect `MediaQuery.disableAnimationsOf(context)` everywhere by collapsing durations to `Duration.zero`.

## 4. Accessibility & States
- All icon-only controls carry descriptive `Semantics(label: ...)` descriptions (`Hold reading`, `Shot history`, `Switch camera`, `Quick compare`, `Capture shot`, `Cycle lens zoom`, `Sensor diagnostics`, `Calibration and settings`).
- Explicit UI states: live hardware metering, camera permission denied (with Demo Mode fallback CTA), hold/frozen state, compare active delta state, and empty shot history state.
