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

## Pick a Space from a list

{{< picker-demo >}}

When the menu bar shows only the Space you're on, left-click it to list every Space on that Display. Click the one you want, or press its keyboard shortcut (shown on the right-hand side).

Each Space shows its menu bar icon, including any label, then the icons of the apps open on it. You can change what the list shows:

- <app-ui to="menubar/space-picker-style">Menu Bar → Space Picker → Style</app-ui> adds app icons, the macOS Desktop name, both or neither
- <app-ui to="menubar/space-picker-icons">Menu Bar → Space Picker → App icons</app-ui> sets how many app icons to show for each Space
- <app-ui to="menubar/space-picker-empty-indicator" needs="version=1.8.1">Menu Bar → Space Picker → Empty Space indicator</app-ui> marks an empty Space with `(empty)`, a dash or nothing

## Hide a Space

If you won't need a Space for a while, hide it from the menu bar without closing it:

1. Turn on <app-ui to="menubar/show-all-spaces">Menu Bar → Spaces → Show every Space</app-ui>
2. Right-click the Space in the menu bar
3. Choose <app-ui>Hide Space</app-ui>, or press <kbd>⌘H</kbd>

To bring it back, right-click the menu bar icon, open <app-ui>Hidden Spaces</app-ui> and choose the Space. If you've hidden more than one, <app-ui>Show All</app-ui> brings them all back.

Windows on a hidden Space stay open, and the other Spaces keep their numbers. The Space you're on always shows in the menu bar, so a hidden one appears when you go to it and disappears when you leave. To keep it there, right-click it and choose <app-ui>Show Space</app-ui>.

When you [scroll](mouse.md#scrolling) or use the **Left** and **Right** [shortcuts](keybinds.md#switch), WhichSpace skips hidden Spaces. To go to one anyway, use its [**Desktop** shortcut](keybinds.md#jump).

> [!NOTE]
> This only hides the Space in WhichSpace. You still see it in [<mac-ui>Mission Control</mac-ui>](https://support.apple.com/guide/mac-help/mh35798/mac), and when you swipe between Spaces on a trackpad.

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

- <app-ui>Across Displays</app-ui> carries on from one Display to the next
- <app-ui>Screen order</app-ui> does the same, but counts Displays in the order macOS lists them - try it if your numbers don't match [<mac-ui>Mission Control</mac-ui>](https://support.apple.com/guide/mac-help/mh35798/mac)
- <app-ui>Per Display</app-ui> starts again at 1 on each Display

In this example, each color is the same Space:

{{< numbering-demo >}}
