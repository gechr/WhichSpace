---
title: Spaces and Displays
searchTitle: Show macOS Spaces in the menu bar
description: Show one Space or all of them, switch from the menu bar, and include every Display.
weight: 10
icon: monitor
searchWords: [monitor, screen, virtual desktop, workspace]
---

## Show only the active Space, or every Space

<app-ui to="menubar/show-all-spaces">Menu Bar → Spaces → Show every Space</app-ui> gives each Space its own icon in the menu bar. With it off, you see only the one you're on.

{{< modes-demo >}}

> [!TIP]
> <app-ui to="menubar/dim-inactive-spaces">Menu Bar → Spaces → Inactive Space opacity</app-ui> sets how dim inactive Spaces are.

## Hide empty Spaces

<app-ui to="menubar/hide-empty-spaces">Menu Bar → Spaces → Hide empty Spaces</app-ui> removes a Space from the menu bar when it has no open windows. It comes back when you open a window there.

{{< empty-demo >}}

> [!NOTE]
> The other Spaces keep their numbers, and the one you're on always stays visible, even if it's empty.

## Click on a Space to switch to it

{{< click-demo >}}

You can also [drag Spaces to reorder them](mouse.md#reorder-spaces), [scroll through Spaces](mouse.md#scrolling) or [close one with a click](mouse.md#close-a-space).

> [!IMPORTANT]
> On macOS 27.3 and later, switching Spaces requires system-wide control.
>
> Visit [Permissions](permissions.md) to learn why, and what the permission warnings mean.

## Include Spaces from other Displays

<app-ui to="menubar/show-all-displays">Menu Bar → Spaces → Show Spaces from other Displays</app-ui> adds the Spaces on your other Displays. With it off, you see only the current Display's.

{{< displays-demo >}}

> [!NOTE]
> macOS allows an app only one menu bar item, mirrored on every Display, so WhichSpace cannot show a different number on each Display. This setting draws every Display's Spaces into that one item.

> [!TIP]
> <app-ui to="menubar/separator-style">Menu Bar → Spaces → Separator style</app-ui> changes the vertical separator between Displays.

> [!TIP]
> <app-ui to="menubar/hide-fullscreen-apps">Menu Bar → Spaces → Hide full-screen applications</app-ui> hides full-screen apps, which are otherwise shown as their app icon (or `F`).

## Choose how Displays are numbered

With more than one Display, <app-ui to="menubar/local-space-numbers">Menu Bar → Appearance → Numbering</app-ui> offers three ways to number your Spaces:

- <mac-ui class="dialog">Across Displays</mac-ui> carries on from one Display to the next
- <mac-ui class="dialog">Screen order</mac-ui> does the same, but counts Displays in the order macOS lists them - try it if your numbers don't match [<mac-ui>Mission Control</mac-ui>](https://support.apple.com/guide/mac-help/mh35798/mac)
- <mac-ui class="dialog">Per Display</mac-ui> starts again at 1 on each Display

In this example, each color is the same Space:

{{< numbering-demo >}}
