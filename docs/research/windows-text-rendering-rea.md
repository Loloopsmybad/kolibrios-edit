# Windows text rendering — REA learning notes (scope: learning only)

## Target

`C:\Windows\System32\DWrite.dll` (DirectWrite), SHA-256
`1f22d09dcbdd4248ff73414991c5f84cbef92bb30f463f73def31682a75e1d8d`,
analysed with REA 7.2.0 + Ghidra 12.2. Evidence:
`rea-dwrite-evidence.json`.

REA inventory: **8,112 procedures**, **1,460 strings** (Ghidra-defined
objects; not a claim of complete discovery).

## What REA showed

- Text shaping entry points are imported from `TEXTSHAPING.DLL`:
  `ShapingGetGlyphs`, `ShapingGetGlyphPositions`, plus their delay-load
  thunks. So Windows separates **shaping** (which glyphs, where) from
  **rasterisation** (turning a glyph outline into pixels).
- A `ClearTypeLevel` string is present — Windows renders glyph edges with
  subpixel antialiasing, not hard on/off pixels.
- DWrite itself exposes no simple "draw bitmap glyph" procedure; the
  rasteriser is a separate component behind COM interfaces.

## Why our graphics text looks blocky

Hardware text mode (the 16-bit stage) has a VGA character generator: a
ROM font with fixed 8x16 glyphs drawn by dedicated hardware. In graphics
mode there is no such hardware — **we must rasterise every pixel
ourselves**. Our current renderer writes a hard foreground pixel when a
font bit is set, background otherwise. With a window that scales the
800x600 framebuffer by a non-integer factor, those hard edges produce the
"stretched / lines between text" look you reported.

## Actionable lesson

Windows achieves smooth text with **coverage-based antialiasing**: edges
are blended between foreground and background instead of being binary.
A simple version we can implement: sample each font glyph at 2x resolution
(16x32 for an 8x16 font), average each 2x2 block into a coverage value
0..4, and blend fg/bg accordingly. That gives 5 grey levels at glyph edges
and noticeably smoother text without any font engine.

## KolibriOS note

Our repo is named `kolibrios-edit` but contains the DemonCore OS; there is
no KolibriOS image in the repo to analyse. KolibriOS is open source — if
you want, point me at an image/source URL and I can use REA on it too.
