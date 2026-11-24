# Horus pencil control options

![Three Horus pencil control options](horus-pencil-options.png)

A design comparison only: three aligned versions of the existing compact Horus window, with progressively stronger pencil texture inside black control fills.

- **01 Fine:** near-square controls and a restrained fine pencil grain.
- **02 Worked:** slightly softened square corners, visible dry-pencil streaks and white pores.
- **03 Raw:** square controls and the strongest crossed strokes and paper holes.

The same header, preview, circular untextured camera bubble, audio rows, and Record action are maintained throughout. White Record text and its icon remain legible over solid black quiet areas. The purple operating-system badge is omitted. No app, source, installed product, or resource changes were made.

## Generation and provenance

- Date: 2026-11-23.
- Tool: built-in `image_gen`, one call, using both local reference images.
- Model: the built-in tool did not expose a model identifier; no model name is assumed.
- Requested sheet size in the prompt: approximately 1920 × 1200 pixels.
- Delivered size: **1586 × 992 pixels**, preserved unchanged.
- Final asset: `horus-pencil-options.png`.
- Reference UI: [current Horus screenshot](../../screenshots/horus-minimal.png).
- Reference logo: [Horus mark](../../../Resources/Brand/horus-logo.png).
- Generated original: `/Users/darijan/.codex/generated_images/01a20a24-0578-7b60-9a1d-0491f99d4776/exec-6b170c08-e27e-4320-84d8-0b2020e31ee5.png`.

Visual review confirms three distinct texture strengths, coherent repeated layout, sharp monochrome logo, circular clean camera bubbles, and readable Record controls. This generated sheet illustrates the material direction; native typography and exact pixel measurements remain implementation details for a selected option.

Review recommendation: **02 Worked**. In a native implementation, protect white lettering with a mask that closely follows each glyph. The generated solid black rectangle behind Record is a mockup artifact and should not become a separate label patch.

## Exact prompt

Use case: ui-mockup / precise-object-edit. Make ONE high-resolution comparison contact sheet, about 1920 × 1200 pixels, on pure white, with THREE equally sized front-facing Horus macOS app windows in three neat columns. This is a design-options sheet only.
Input image 1 is the current native Horus UI screenshot: preserve its exact compact app layout, relative dimensions, spacing, wording, and San Francisco typography (14 pt semibold for Horus/Record; 12 pt regular body). Input image 2 is the exact Horus brand mark: reproduce it very faithfully, sharp solid black, empty almond with NO iris or pupil. Do not pencil-texture the logo.
Each column shows the SAME compact app at the SAME scale, aligned to identical baselines. Use generous clean margins with no decoration. Label each column OUTSIDE and ABOVE the app window, exactly: "01 Fine", "02 Worked", "03 Raw". No other comparison labels or headings. Only these three windows; no extra detail panels.
Within EVERY app preserve the reference layout: small Horus mark + "Horus" at upper left, "Ready" at upper right; the large blank desktop-preview region with "Enable camera" near its upper left; the same small circular black camera bubble at the preview's lower right containing the same white line camera icon; below, the Microphone row then Mac Audio row; bottom full-width black Record button with white outlined record symbol and "Record". Do not invent any face or avatar. The camera bubble remains a PERFECT CIRCLE, solid clean black and UNTEXTURED in all variants, never squared. Preview background remains clean white, with a fine black rectangular outline. All windows have the same fine monochrome outer window border. Ignore the source's purple OS sharing-status pill; omit it entirely. No colored traffic lights, gradients, shadows, marketing, sliders, extra controls, notebook backgrounds, paper clutter, sketch decorations, colored accents, or extra words.
Control geometry: make the preview, black Record button, and audio switches noticeably SQUARER than the rounded source while retaining the layout. Audio tracks are exactly 48 × 26 pt rectangles; white square On thumb is 22 × 22 pt, at right. Show Microphone ON (black track) and Mac Audio OFF (white track with fine black outline, white square outlined thumb at left) identically in all columns. No text inside switches. Only texture the BLACK FILLS of the Record button and the ON switch; everything else stays clean sharp monochrome. Protect the white Record word and record icon with a small SOLID BLACK quiet area immediately behind and around the glyphs, so no pinholes or streaks interfere with their readability.
01 Fine: 0–1 pt corner radii; exact thin 1 pt black outlines. Dense fine hand-colored pencil black fills, about 2 percent tiny white pores, subtle enough to look nearly solid at first glance. Very controlled edges.
02 Worked: 2 pt corner radii. Clearly visible but restrained black hand-colored graphite/pencil fill with 4–6 percent small white paper holes, roughly 0.8–1.8 pixels each at final sheet scale, plus sparse 2–5 pixel dry-pencil streaks slanting about 15 degrees. Slight hand-worked edge irregularity INSIDE the precise control boundaries. This is the balanced middle option.
03 Raw: 0 pt square corners. More worked pencil black fills with 8–11 percent white paper holes, roughly 1–2.4 pixels each at final sheet scale, crossed graphite strokes and rough INNER edges, always contained in the rectangular control silhouette. Stronger than Worked but still intentional and fully legible.
These must be THREE CLEARLY DISTINCT texture densities and subtly different square corners, while all content, scale, layout, font, logo, switch state, camera circle, and spacing remain identical. Flat straight-on native app presentation, pure white backdrop. Use only black, white and neutral edge antialiasing; material texture is confined to black control areas. Render large enough to inspect the pencil pores. Do not add texture to white background or camera bubble.
