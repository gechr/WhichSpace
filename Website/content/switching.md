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

Instant switching is enabled by default. It works however you switch:

- Click a Space in the menu bar, or [scroll over the icon](mouse.md#scrolling)
- Press a [keyboard shortcut](keybinds.md)
- [Swipe on the trackpad](#swipes), on macOS 27 and later
- Run an action from [Shortcuts](shortcuts.md), [AppleScript](applescript.md) or a [`whichspace://` link](url-scheme.md)

> [!IMPORTANT]
> Switching Spaces needs permission from macOS. Visit [Permissions](permissions.md) to learn why.

## Trackpad swipes {#swipes macos="27+"}

Swiping between Spaces on the trackpad is instant too. To get the macOS slide back, turn off <app-ui to="extras/instant-swipes" needs="macos=27&amp;version=1.9.1">Extras → Trackpad → Instant swipes</app-ui>.

- At the first or last Space, you still see the macOS bounce
- In [<mac-ui>Mission Control</mac-ui>](https://support.apple.com/guide/mac-help/mh35798/mac), and while you drag a window, swipes work as they do in macOS
- One swipe moves one Space, however far you swipe

## How it works

WhichSpace sends macOS the same signal as a very fast swipe on the trackpad, too fast for the slide to be drawn. It works with any number of Spaces and needs no other tools.

> [!IMPORTANT]
> On macOS 27, instant switching requires <mac-ui>Swipe between full-screen applications</mac-ui> in Trackpad settings. If it's off, WhichSpace offers to turn it on for you.

## Classic switching

<app-ui to="mouse/classic-switching">Mouse → Behavior → Classic switching</app-ui> brings back the animation, if you prefer it or have problems with instant switching. It uses the [<mac-ui>Mission Control</mac-ui>](https://support.apple.com/guide/mac-help/mh35798/mac) keyboard shortcuts instead, which are slower.

WhichSpace also uses classic switching while you are dragging a window, so that the window comes with you.
