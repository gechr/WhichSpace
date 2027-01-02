---
title: macOS compatibility
linkTitle: Compatibility
searchTitle: Feature compatibility by macOS version
description: Check which features work on your version of macOS and what access they need.
weight: 5
icon: table
searchWords: [matrix, requirements, supported, unsupported, versions, minimum, missing, Sonoma, Sequoia, Tahoe, Golden Gate]
---

WhichSpace requires **macOS 14 (Sonoma) or later**. Check your version in <mac-ui>About This Mac</mac-ui>.

On every supported version you can:

- [Show Spaces across Displays](spaces.md)
- [Customize menu bar icons and labels](appearance.md)
- [Switch Spaces](switching.md)
- [Close a Desktop](mouse.md#close-a-space)

## Features by version {#matrix}

<div class="compatibility" role="region" aria-label="Feature support by macOS version" tabindex="0">

| macOS                                | [Move windows](#move-windows) | [Reorder Spaces](#reorder-spaces) | [Mission Control labels](#mission-control) | [Permissions](#permissions)                       |
| ------------------------------------ | ----------------------------- | --------------------------------- | ------------------------------------------ | ------------------------------------------------- |
| 14 <span>(Sonoma)</span>             | **Yes**                       | _No_                              | _No_                                       | <span class="accessibility">Accessibility</span>  |
| 15 <span>(Sequoia)</span>            | _No_                          | _No_                              | _No_                                       | <span class="accessibility">Accessibility</span>  |
| 26.0-26.3 <span>(Tahoe)</span>       | _No_                          | _No_                              | _No_                                       | <span class="accessibility">Accessibility</span>  |
| 26.4+ <span>(Tahoe)</span>           | **Yes**                       | _No_                              | _No_                                       | <span class="accessibility">Accessibility</span>  |
| 27.0-27.2 <span>(Golden Gate)</span> | **Yes**                       | **Yes**                           | **Yes**                                    | <span class="accessibility">Device Control</span> |
| 27.3+ <span>(Golden Gate)</span>     | **Yes**                       | **Yes**                           | **Yes**                                    | <span class="system-wide">System-wide</span>      |

</div>

The same limits apply when you use [keyboard shortcuts](keybinds.md), [Shortcuts](shortcuts.md), [AppleScript](applescript.md) or [URL commands](url-scheme.md).

## Permissions {#permissions}

You can view and customize Spaces in the menu bar without granting access. To switch, close or reorder Spaces, or show labels in [<mac-ui>Mission Control</mac-ui>](https://support.apple.com/guide/mac-help/mh35798/mac), give WhichSpace access under <mac-ui>System Settings → Privacy & Security</mac-ui>.

- **Up to macOS 26**, open <mac-ui>Accessibility</mac-ui> and turn on WhichSpace.
- **From macOS 27.0 up to 27.2**, open <mac-ui>Device Control and Data Access</mac-ui> and turn on WhichSpace.
- **On macOS 27.3 and later**, follow the [system-wide access instructions](permissions.md#how-do-i-enable-switching). <mac-ui class="dialog">Choose Apps</mac-ui> only grants control of individual apps.

## Instant switching {#instant-switching}

On macOS 27 and later, [instant switching](switching.md) also needs <mac-ui>Swipe between full-screen applications</mac-ui> enabled in Trackpad settings. To keep that gesture off, use [Classic switching](switching.md#classic-switching).

## Move windows {#move-windows macos="14, 26.4+"}

[Send and Move](keybinds.md#window) work on Sonoma 14 and Tahoe 26.4 or later. They are unavailable on Sequoia 15 and Tahoe 26.0-26.3, even with Accessibility enabled. Apple disabled the old way to move windows in Sequoia, and only added a new one in Tahoe 26.4.

On macOS 27.3 and later, both actions need [system-wide access](permissions.md) and work between Desktops on the same Display. <app-ui>Send</app-ui> briefly shows the destination before switching back.

If the app has no other windows to move and no Desktop [assigned in the Dock](https://support.apple.com/guide/mac-help/mh14112/mac), <app-ui>Send</app-ui> can stay on the current Space instead, and both actions can work between Displays.

## Reorder Spaces {#reorder-spaces macos="27+"}

Turn on <app-ui to="menubar/show-all-spaces">Menu Bar → Spaces → Show every Space</app-ui> to [drag Spaces in the menu bar](mouse.md#reorder-spaces). You need at least two visible Desktops on the same Display. A full-screen app or [Split View](https://support.apple.com/guide/mac-help/mchl4fbe2921/mac) on that Display prevents reordering, even if its icon is hidden.

Each Display has its own group. Dragging past the divider stops at the edge of the original group.

## Mission Control labels {#mission-control macos="27+"}

[Menu bar labels](appearance.md#labels) work on every supported version. On macOS 27 and later, they also appear in Mission Control.

<app-ui to="extras/mission-control-labels" needs="macos=27&amp;version=1.7.0">Extras → Mission Control → Show labels in Mission Control</app-ui> switches between your labels and the macOS titles.

A Space without a [custom label, symbol or emoji](appearance.md#mission-control) shows its number instead.
