# WinCare interface design

> **Black and red.** `mockup.html` and the pictures 01 to 17 show the design, `built/` shows the Blood window. Pictures
> use invented data. Method: unslop by Damir Sokolovsky (@heydamir), CC BY 4.0.
>
> - **Direction.** Shows what can go from a Windows PC and removes only what is ticked. Bare, cold, exact. Black night,
>   snow-white text, one red mark.
> - **Name.** Always written `wincare` in the app, lowercase, also at the start of a sentence.
> - **The rule for red.** Red = it leaves the PC if you go on, the main action, or where you are. Red sizes add up to
>   the red figure. When an item is gone its red turns grey; what failed or is left over stays red. Warnings are white
>   with an icon and words, never amber.
> - **Colours.** bg 000000 · button 1C1C1C · strip rest 2E2E2E · checkbox edge 707070 · text FAFAFA / A6A6A6 / 858585 ·
>   red E8152D. Contrast: red on black 4.58, white on red 4.59, text on black 20.12 / 8.63 / 5.69, edge on black 4.24.
>   Red text only on black, never on a raised surface.
> - **Type.** Figure 72 and headline 48 in FACE_LIGHT, body 14, notes 13, caption 12. Tabular digits.
> - **No lines, no cards, no rail fill, no bottom bar, no gradient, no shadow.** Space does the grouping.
> - **Frame.** Window 960x640, minimum 720x440. Rail 184 wide, text only. Title bar black. Headline left, actions top right, one sentence below.
> - **Clean is the first screen.** The strip has one block per measured item, as wide as its size (3 pt at least).
> - **Rows** 36 high. The arrow opens the explanation in place. Warnings are always visible.
> - **Title bar.** `ui.app.Toolbar.Unified`: black, no title text, no icon, only the host's own window buttons. The top
>   32 pt must stay clear of controls, except where the host is told otherwise.
> - **Corners.** Window corners have radius 16, smooth, in the app and the installer. Square when maximized.
> - **Tick all.** Right end of the sub-tab row, and above the Startup list. Ticks everything on the open list that can
>   run, across its pages, also the permanent items: the two confirmations still protect those. Power plans exclude each
>   other, so it ticks none and leaves a ticked one alone. Says "Untick all" when nothing more can be ticked.
> - **First launch.** One page, before Clean: "What is this PC for?" It only sets the start ticks and the order of the
>   Health list. It never ticks an item that has a warning. "A bit of everything" is preselected.
>   Games: default ticks without `shader`, plus `trim`; Health starts with hags, gamemode, windowedgames.
>   Work: default ticks without `browser` and `thumbs`, plus `trim`; Health starts with diskhealth, memory, restorespace.
>   A bit of everything, and Skip: the default ticks. Warnings still come first in Health.
>   The answer is saved as one word in `HKCU\Software\wincare`, value `Use` (games, work, all). Any other value
>   counts as not answered. The rail foot shows "Set for games" and so on: a click opens the page again.
> - **Installer.** Screens 15 to 17. Window 560x480, fixed look, same black frame. One folder field with Change, one
>   checkbox, one wide red button with radius 12.
> - **Confirmations are whole pages.** Cancel has focus. The Yes button is never where the button before it was, so a
>   double-click cannot confirm.

## Blood facts this design rests on

Paths are relative to `blood-src/pkg/ui`.

| Need | Call | Where |
|---|---|---|
| Layout | `v.row`, `v.col`, `v.stack`, `v.scroll` | view.blood:757, 777, 794, 811 |
| Text, wraps when narrower | `v.text(key, text, style)` | view.blood:1482 |
| Measure text for paging | `v.measure_text(text, font)` | view.blood:376 |
| Window size that redraws on resize | `v.width()`, `v.height()` — **not** `v.vp()`, which does not redraw on resize | view.blood:215-227 (vp: 200-204) |
| Any clickable shape | `v.button_box(key, label, w, h, style, msg)` | view.blood:1546 |
| Rectangle (accent bar, divider) | `v.rect(key, box)` | view.blood:3090 |
| Icons (Segoe Fluent Icons, MDL2 fallback) | `v.system_symbol(key, name, box, size, face, tint)` | view.blood:3305; win/text_win.c:932-993; map in win/shell_win.c from 4557 |
| Spinner, turns on the GPU | `ui.kit.spinner(mut v, key, size, color)` | kit/progress.blood:92-101 |
| Style: radius, border, bg, hover_bg, pressed_bg, color, font, opacity, overlay, blocks_input, fade_enter, focus_for | `ui.Style`, `v.style` | style.blood:254-350; view.blood:2929 |
| Box: w, h, gap, min/max, align, justify, pad | `ui.Box` | style.blood:497-520 |
| Fonts, weights, line height | `ui.Font`, `ui.Font.sized`, faces | style.blood:637-651, 742; abi.blood:263-270 |
| Checked state for screen readers | `v.describe_switch`, `v.describe_label`, `v.describe(flags, value)` | view.blood:3446, 3544, 3570 |
| Decorative (not read, not clicked) | `v.decorative()` | view.blood:3424 |
| Dialog semantics | `v.describe_dialog()` | window/surface.blood:348 |
| Keys | `v.key(.Escape / .PageUp / .PageDown, ui.Mods {}, msg)` | view.blood:3334; step.blood:46 |
| Tab / Shift+Tab, Enter / Space | built in | step.blood:4866-4895 |
| Focus ring (1.5 pt, outset 3.5 pt, theme text colour, keyboard only) | built in | gpu/encode/surface.blood:298, 365-400; routing/projection.blood:1485-1580 |
| Move focus | `cmds.focus(key)` | app.blood:12 |
| Minimum window size | `ui.app.Runner` + `WindowKind.Standard { initial_size, min }` | app/spec.blood:9-17, 40-45; app/sinks.blood:130; app/runner.blood:446, 2614 |
| Enforced on Windows, scaled by DPI (per monitor) | | win/shell_win.c:333, 2223-2254 |
| Dark native title bar, rounded corners | automatic | win/shell_win.c:1281-1284 |

Checked in a throw-away package with `blood check` and `blood test` (headless, not a real window): the
`Runner` loop with `min`, the custom checkbox, the spinner, the dialog overlay, `cmds.focus` on the dialog's
Cancel button, Tab staying inside the overlay, and Escape.

### The limit that shapes the layout: the keyboard cannot scroll

In a headless test of a 400×300 window with 30 rows in `v.scroll`, 60 Tab presses never focused a row past the
7th. Tab cycles only through visible controls (step.blood:4866 says "visible enabled buttons"), focus does not
scroll, and `cmds.animate(id, .Scroll, …)` did not move a `v.scroll`. So **every list is paged** (section 6.6).
The present app has the same gap: rows below the fold cannot be reached by keyboard.

