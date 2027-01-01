---
title: Troubleshooting
searchTitle: Fix common WhichSpace problems
description: What to do when the icon is missing, a click does nothing or the numbers look wrong.
weight: 90
icon: wrench
openContents: true
searchWords: [faq, help, problem, issue, bug, broken, fix, not working, disappeared, hidden]
---

## The menu bar icon is missing

macOS hides menu bar icons when it runs out of room. WhichSpace is still running, you just can't see it.

Open it from <mac-ui>Spotlight</mac-ui> or your <mac-ui class="dialog">Applications</mac-ui> folder to show its settings, then make the icon smaller:

- Turn on <app-ui to="menubar/shrink-to-fit">Menu Bar → Behavior → Shrink to fit</app-ui>
- Turn on <app-ui to="menubar/hide-empty-spaces">Menu Bar → Spaces → Hide empty Spaces</app-ui>
- Turn off <app-ui to="menubar/show-all-spaces">Menu Bar → Spaces → Show every Space</app-ui>

You can also [remove other icons](https://support.apple.com/guide/mac-help/mchlp1446/mac) to make room. If you use a menu bar manager such as Bartender or Ice, check that it isn't hiding WhichSpace.

## Every Display shows the same Space

macOS mirrors one WhichSpace icon on every Display, so it can't show a different Space on each. You can [include Spaces from other Displays](spaces.md#include-spaces-from-other-displays) in that icon instead.

## The numbers don't match Mission Control

If you have more than one Display, try <app-ui>Screen order</app-ui> when you [choose how Displays are numbered](spaces.md#choose-how-displays-are-numbered).

## Clicking a Space does nothing

- On macOS 27.3 and later, [enable switching](permissions.md#how-do-i-enable-switching)
- On earlier versions, [give WhichSpace access](compatibility.md#permissions)
- Set <app-ui to="mouse/left-click">Mouse → Click → Left-click</app-ui> to <app-ui>Switch to Space</app-ui>

## Spaces keep changing order

By default, macOS moves the Spaces you use most recently towards the front. To stop it, [turn off automatic rearranging](appearance.md#labels).

## Labels turn into numbers

<app-ui to="menubar/shrink-to-fit">Menu Bar → Behavior → Shrink to fit</app-ui> replaces labels with numbers when the menu bar is full. Turn it off to keep your labels, or make more room.

## Switching flickers or misbehaves

Try [Classic switching](switching.md#classic-switching), which uses the macOS keyboard shortcuts instead.

## Something else

[Report a problem](https://github.com/gechr/WhichSpace/issues/new/choose) on GitHub.
