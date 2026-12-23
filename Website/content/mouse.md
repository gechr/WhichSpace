---
title: Mouse
searchTitle: Close and scroll through macOS Spaces
description: Choose what each click does, close Spaces, and scroll between them.
weight: 17
icon: mouse
searchWords: [trackpad, gesture, haptic, delete, remove]
---

Everything on this page is under <app-ui to="mouse">Mouse</app-ui> in WhichSpace settings.

## Clicks

Choose what left-click, right-click and middle-click do when you point at a Space in the menu bar.

<div class="actions blue">

| Action                   | What it does                        | Default      |
| ------------------------ | ----------------------------------- | ------------ |
| **Switch to Space**      | Switch to the clicked Space         | Left-click   |
| **Show menu**            | Open the WhichSpace menu            | Right-click  |
| **Show Mission Control** | Open Mission Control                | Middle-click |
| **Close Space**          | Close any Space but the current one | -            |
| **None**                 | Ignore the click                    | -            |

</div>

Two more clicks always work, whatever you choose above:

<div class="actions orange">

| Click               | What it does             |
| ------------------- | ------------------------ |
| **⌥ Option-click**  | Open WhichSpace settings |
| **⌃ Control-click** | Open the WhichSpace menu |

</div>

## Close a Space

{{< mouse-demo close >}}

Middle-click works well for this, as it's hard to press by accident:

1. In WhichSpace settings, go to <app-ui to="mouse/click">Mouse → Click</app-ui>
2. Set <app-ui to="mouse/middle-click">Middle-click</app-ui> to <app-ui>Close Space</app-ui>
3. Middle-click any Space in the menu bar to close it

Windows on that Space move to another one. If there are any, WhichSpace asks before closing it. To skip the question, turn off <app-ui to="mouse/confirm-close-space">Confirm closing Spaces</app-ui>

You can't close the Space you're on, the last Desktop on a Display, or a full-screen app's Space.

> [!NOTE]
> Mission Control opens briefly while a Space closes.

## Scrolling

{{< mouse-demo scroll >}}

Turn on <app-ui to="mouse/vertical-scroll">Vertical</app-ui>, <app-ui to="mouse/horizontal-scroll">Horizontal</app-ui> or both under <app-ui to="mouse/scroll">Mouse → Scroll</app-ui>, then scroll over the menu bar icon to switch Spaces.

<div class="actions purple">

| Setting                                                                      | What it does                                                            | Default |
| ---------------------------------------------------------------------------- | ----------------------------------------------------------------------- | ------- |
| [**Inverted**](whichspace://settings/mouse?highlight=invert-vertical-scroll) | Reverse the scroll direction, separately for vertical and horizontal    | Off     |
| [**Sensitivity**](whichspace://settings/mouse?highlight=scroll-sensitivity)  | Higher sensitivity switches Spaces with less scrolling                  | 100%    |
| [**Haptic Feedback**](whichspace://settings/mouse?highlight=scroll-haptics)  | Feel a tap on the trackpad with each switch, from very light to maximum | Off     |
| [**Wrap Around**](whichspace://settings/mouse?highlight=scroll-wrap-around)  | Scroll past the first or last Space to reach the opposite end           | Off     |

</div>
