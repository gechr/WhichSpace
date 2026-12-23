---
title: Instant Switching
searchTitle: Switch macOS Spaces without the animation
description: Switch macOS Spaces without the slide animation, however many you jump across.
weight: 15
icon: zap
searchWords: [animation, fast, speed, slow, swipe, disable]
---

Spaces are the virtual desktops in macOS, and it slides from one to the next every time you switch. WhichSpace skips the animation, so the Space you picked appears straight away. Jumping across several Spaces is just as quick as moving to the one next door.

{{< race-demo >}}

## How to use it

There is nothing to turn on. Instant switching is the default, however you switch:

- Click a Space in the menu bar, or [scroll over the icon](mouse.md#scrolling)
- Press a [keyboard shortcut](keybinds.md)
- Run an action from [Shortcuts](shortcuts.md), [AppleScript](applescript.md) or a [`whichspace://` link](url-scheme.md)

> [!IMPORTANT]
> Switching Spaces needs permission from macOS. Visit [Permissions](permissions.md) to learn why.

## How it works

WhichSpace sends macOS the same signal as a very fast swipe on the trackpad, too fast for the slide to be drawn. It works with any number of Spaces and needs no other tools.

> [!IMPORTANT]
> On macOS 27, instant switching requires <mac-ui>Swipe between full-screen applications</mac-ui> in Trackpad settings. If it's off, WhichSpace offers to turn it on for you.

## Classic switching

If you prefer the animation, or have problems with instant switching, turn on <app-ui to="mouse/classic-switching">Classic switching</app-ui> under <app-ui to="mouse/behavior">Mouse → Behavior</app-ui> in WhichSpace settings. It uses the Mission Control keyboard shortcuts instead, which are slower.

WhichSpace also uses classic switching while you are dragging a window, so that the window comes with you.
