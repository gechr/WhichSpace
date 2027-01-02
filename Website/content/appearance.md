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

<img src="/images/SectionNumber.png" width="560" height="273" loading="lazy" alt="Sixteen icon shapes, including square, circle, hexagon, pill and triangle">

## Symbols

Swap the number for a symbol under <app-ui to="spaces/symbol">Spaces → Glyph</app-ui>

<img src="/images/PickerSymbol.png" width="560" height="309" loading="lazy" alt="The symbol picker">

<app-ui to="spaces/emoji">Spaces → Glyph → Emoji</app-ui> has every emoji, with a choice of skin tones.

<img src="/images/PickerEmoji.png" width="560" height="369" loading="lazy" alt="The emoji picker, with a choice of skin tones">

## Badges

<app-ui to="spaces/badge">Spaces → Badge</app-ui> adds a single small character beside the Space number.

{{< badge-examples >}}

<img src="/images/SectionBadge.png" width="560" height="139" loading="lazy" alt="Badge settings">

> [!TIP]
> Use `#` as the badge character to insert the current Space number.

## Labels

<app-ui to="spaces/space-label">Spaces → Label</app-ui> replaces the number of a Space with any text you like, e.g. "Work" or "Mail".

<img src="/images/SectionLabel.png" width="560" height="220" loading="lazy" alt="Label settings">

> [!TIP]
> Use `{#}` in a label to insert the current Space number, e.g. `{#} - Work` → `3 - Work`.

> [!TIP]
> If your Spaces keep changing order by themselves, turn off <mac-ui>Automatically rearrange Spaces based on most recent use</mac-ui> under <mac-ui>System Settings → Desktop & Dock → Mission Control</mac-ui>
>
> With it on, macOS moves the Space you switch to towards the front on every switch.

## Labels in Mission Control {#mission-control macos="27+"}

[<mac-ui>Mission Control</mac-ui>](https://support.apple.com/guide/mac-help/mh35798/mac) shows your labels in place of the Desktop titles.

<app-ui to="extras/mission-control-labels" needs="macos=27&amp;version=1.7.0">Extras → Mission Control → Show labels in Mission Control</app-ui> switches between your labels and the macOS titles.

{{< mission-demo >}}

Each label looks the way it does in the menu bar, with the same colors, symbols, emojis, badges and fonts. A Space without a label, symbol or emoji shows its number, as it does in the menu bar.

Check [which permission your macOS version needs](compatibility.md#permissions).

> [!NOTE]
> See-through colors are shown solid in Mission Control, so the title underneath stays hidden.

## Size

<app-ui to="menubar/icon-size">Menu Bar → Appearance</app-ui> changes the size and padding of the icons, if they take up too much room or are hard to read.

{{< size-demo >}}

## Fonts

<app-ui to="spaces/font">Spaces → Font</app-ui> sets the typeface, for one Space or for all of them.

{{< font-demo >}}
