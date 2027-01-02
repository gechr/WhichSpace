---
title: Mouse
searchTitle: Reorder, close and scroll through macOS Spaces
description: Choose what each click does, drag Spaces to reorder them, close Spaces and scroll between them.
weight: 17
icon: mouse
searchWords: [trackpad, gesture, haptic, delete, remove, hide]
---

Set up clicks and scrolling under <app-ui to="mouse">Mouse</app-ui> in WhichSpace settings.

## Clicks

Choose what left-click, right-click and middle-click do when you point at a Space in the menu bar.

<div class="actions blue">

| Action                   | What it does                        | Default      |
| ------------------------ | ----------------------------------- | ------------ |
| **Switch to Space**      | Switch to the clicked Space         | Left-click   |
| **Show menu**            | Open the WhichSpace menu            | Right-click  |
| **Show Mission Control** | Open Mission Control                | Middle-click |
| **Hide Space**           | Hide any Space but the current one  | -            |
| **Close Space**          | Close the clicked Space             | -            |
| **None**                 | Ignore the click                    | -            |

</div>

If the menu bar shows only the Space you're on, <app-ui>Switch to Space</app-ui> opens a [list of your Spaces](spaces.md#pick-a-space-from-a-list) instead.

Two more clicks always work, whatever you choose above:

<div class="actions orange">

| Click               | What it does             |
| ------------------- | ------------------------ |
| **⌥ Option-click**  | Open WhichSpace settings |
| **⌃ Control-click** | Open the WhichSpace menu |

</div>

## Reorder Spaces {#reorder-spaces macos="27+"}

{{< mouse-demo reorder >}}

Turn on <app-ui to="menubar/show-all-spaces">Menu Bar → Spaces → Show every Space</app-ui>, then drag a Space left or right in the menu bar. The other icons slide aside to show where it will land. Release to change the order in [<mac-ui>Mission Control</mac-ui>](https://support.apple.com/guide/mac-help/mh35798/mac), or drag down out of the menu bar to cancel.

Each Display has its own group. Dragging past either end stops at the first or last Space in that group. You can't move a Space to another Display or reorder a group that includes a full-screen app or [Split View](https://support.apple.com/guide/mac-help/mchl4fbe2921/mac).

On macOS versions from 27.0 to 27.2, turn on WhichSpace under [Device Control and Data Access](compatibility.md#permissions).

On macOS 27.3 and later, reordering requires [system-wide access](permissions.md).

## Close a Space

{{< mouse-demo close >}}

Middle-click works well for this, as it's hard to press by accident:

1. In WhichSpace settings, turn on <app-ui to="menubar/show-all-spaces">Menu Bar → Spaces → Show every Space</app-ui>
2. Go to <app-ui to="mouse/middle-click">Mouse → Click → Middle-click</app-ui>
3. Choose <app-ui>Close Space</app-ui>
4. Middle-click any Space in the menu bar to close it

You can also right-click a Space and choose <app-ui>Close Space</app-ui>, or press <kbd>⌘W</kbd> while that menu is open.

Windows on that Space move to another one. If there are any, WhichSpace asks before closing it.

<app-ui to="mouse/confirm-close-space">Mouse → Behavior → Confirm closing Spaces</app-ui> controls whether it asks.

Closing the Space you're on moves you to the one beside it. You can't close the last Desktop on a Display, or a full-screen app's Space.

> [!NOTE]
> Mission Control opens briefly while a Space closes.

## Hide a Space

To hide a Space from the menu bar with one click, turn on <app-ui to="menubar/show-all-spaces">Menu Bar → Spaces → Show every Space</app-ui>, then choose <app-ui>Hide Space</app-ui> for one of the [clicks above](#clicks). You can also [hide and show Spaces from the menu](spaces.md#hide-a-space).

## Scrolling

{{< mouse-demo scroll >}}

To switch Spaces by scrolling over the menu bar icon, turn on <app-ui to="mouse/vertical-scroll">Mouse → Scroll → Vertical</app-ui> and/or <app-ui to="mouse/horizontal-scroll">Mouse → Scroll → Horizontal</app-ui>

<div class="actions purple">

| Setting                                                                      | What it does                                                            | Default |
| ---------------------------------------------------------------------------- | ----------------------------------------------------------------------- | ------- |
| [**Inverted**](whichspace://settings/mouse?highlight=invert-vertical-scroll) | Reverse the scroll direction, separately for vertical and horizontal    | Off     |
| [**Sensitivity**](whichspace://settings/mouse?highlight=scroll-sensitivity)  | Higher sensitivity switches Spaces with less scrolling                  | 100%    |
| [**Haptic Feedback**](whichspace://settings/mouse?highlight=scroll-haptics)  | Feel a tap on the trackpad with each switch, from very light to maximum | Off     |
| [**Wrap Around**](whichspace://settings/mouse?highlight=scroll-wrap-around)  | Scroll past the first or last Space to reach the opposite end           | Off     |

</div>
