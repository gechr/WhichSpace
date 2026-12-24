---
title: Appearance
searchTitle: Customize macOS Space icons, colors and labels
description: Give each Space its own icon, color, label, symbol, emoji, badge and font.
weight: 20
icon: palette
searchWords: [theme, style, customise, look, rename, name]
---

## Colors

<app-ui to="spaces/foreground-color">Spaces → Color</app-ui> sets the foreground and background, for one Space or for all of them.

{{< color-demo >}}

## Icons

Pick one of 16 shapes under <app-ui to="spaces/number-style">Spaces → Number</app-ui>. Each Space can have its own, or they can all match.

<img src="/images/SectionNumber.png" width="560" alt="Sixteen icon shapes, including square, circle, hexagon, pill and triangle">

## Symbols

Swap the number for a symbol under <app-ui to="spaces/symbol">Spaces → Glyph</app-ui>

<img src="/images/PickerSymbol.png" width="560" alt="The symbol picker">

The same section has every <app-ui to="spaces/emoji">Emoji</app-ui>, with a choice of skin tones.

<img src="/images/PickerEmoji.png" width="560" alt="The emoji picker, with a choice of skin tones">

## Badges

A badge is a single small character beside the Space number - add one under <app-ui to="spaces/badge">Spaces → Badge</app-ui>

{{< badge-examples >}}

<img src="/images/SectionBadge.png" width="560" alt="Badge settings">

> [!TIP]
> Use `#` as the badge character to insert the current Space number.

## Labels

Call a Space "Work" or "Mail" instead of 1 or 2 - type its name under <app-ui to="spaces/space-label">Spaces → Label</app-ui>

<img src="/images/SectionLabel.png" width="560" alt="Label settings">

> [!TIP]
> Use `{#}` in a label to insert the current Space number, e.g. `{#} - Work` → `3 - Work`.

> [!TIP]
> If your Spaces keep changing order by themselves, turn off <mac-ui>Automatically rearrange Spaces based on most recent use</mac-ui> under <mac-ui>System Settings → Desktop & Dock → Mission Control</mac-ui>
>
> With it on, macOS moves the Space you switch to towards the front on every switch.

## Labels in Mission Control {#mission-control macos="27+"}

Mission Control shows your labels in place of the Desktop titles. To see the macOS titles again, turn off <app-ui to="extras/mission-control-labels">Show labels in Mission Control</app-ui>.

Each label looks the way it does in the menu bar, with the same colors, symbols, emojis, badges and fonts. A Space without a label, symbol or emoji shows its number, as it does in the menu bar.

Check [which permission your macOS version needs](compatibility.md#permissions).

> [!NOTE]
> See-through colors are shown solid in Mission Control, so the title underneath stays hidden.

## Size

If the icons take up too much room, or are hard to read, change their size and padding under <app-ui to="menubar/icon-size">Menu Bar → Appearance</app-ui>

{{< size-demo >}}

## Fonts

Set the typeface for one Space, or for all of them, under <app-ui to="spaces/font">Spaces → Font</app-ui>

{{< font-demo >}}
