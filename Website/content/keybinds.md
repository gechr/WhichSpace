---
title: Keybinds
searchTitle: Keyboard shortcuts for macOS Spaces
description: Switch Spaces or move windows with global keyboard shortcuts.
weight: 30
icon: keyboard
searchWords: [hotkey, hotkeys, keyboard, shortcut, keys]
---

Switch Spaces or move windows with global keyboard shortcuts.

To set one, click <app-ui class="dark pill dim">Record Shortcut</app-ui> beside an action under <app-ui to="keyboard">Keyboard</app-ui>, then press the keys you want.

<img src="/images/SectionKeybinds.png" width="500" height="718" alt="Keyboard settings, with shortcuts to switch Spaces, send or move windows, and jump to a Desktop">

## Switch

<div class="actions blue">

| Shortcut                                                                 | What it does                          |
| ------------------------------------------------------------------------ | ------------------------------------- |
| [**Left**](whichspace://settings/keyboard?highlight=switch-left)         | Switch to the Space on the left       |
| [**Right**](whichspace://settings/keyboard?highlight=switch-right)       | Switch to the Space on the right      |
| [**Previous**](whichspace://settings/keyboard?highlight=switch-previous) | Switch back to the last visited Space |

</div>

## Window {#window macos="14, 26.4+"}

<app-ui>Send</app-ui> leaves you on the current Space:

{{< window-demo send >}}

While <app-ui>Move</app-ui> follows the window there:

{{< window-demo move >}}

<div class="actions purple">

| Shortcut                                                              | What it does                                                     |
| --------------------------------------------------------------------- | ---------------------------------------------------------------- |
| [**Send Left**](whichspace://settings/keyboard?highlight=send-left)   | Send the front window to the Space on the left                   |
| [**Send Right**](whichspace://settings/keyboard?highlight=send-right) | Send the front window to the Space on the right                  |
| [**Move Left**](whichspace://settings/keyboard?highlight=move-left)   | Send the front window to the Space on the left and switch Space  |
| [**Move Right**](whichspace://settings/keyboard?highlight=move-right) | Send the front window to the Space on the right and switch Space |

</div>

> [!IMPORTANT]
> On macOS 27.3 and later, both actions use [system-wide access](permissions.md) to switch Desktops on the same Display. <app-ui>Send</app-ui> briefly shows the destination before switching back. [Apps with one window](compatibility.md#move-windows) can often skip that.

## Jump

Under <app-ui to="keyboard/numbered-spaces">Keyboard → Numbered Spaces</app-ui>, choose <app-ui>Switch</app-ui>, <app-ui>Send Window</app-ui> or <app-ui>Move Window</app-ui>, then record a shortcut beside a Desktop. Each Desktop can have one of each.

<div class="actions green">

| Shortcut                                                                    | What it does                                           |
| --------------------------------------------------------------------------- | ------------------------------------------------------ |
| [**Switch**](whichspace://settings/keyboard?highlight=numbered-spaces)      | Switch straight to that Desktop                        |
| [**Send Window**](whichspace://settings/keyboard?highlight=numbered-spaces) | Send the front window to that Desktop                  |
| [**Move Window**](whichspace://settings/keyboard?highlight=numbered-spaces) | Send the front window to that Desktop and switch there |

</div>

<app-ui>Send Window</app-ui> and <app-ui>Move Window</app-ui> work on the same macOS versions as the [window shortcuts](#window) above.

## Full-Screen Spaces

In <app-ui to="keyboard">Keyboard → Full-Screen Spaces</app-ui>, assign a shortcut to an open full-screen window or [Split View](https://support.apple.com/guide/mac-help/mchl4fbe2921/mac) pair on any Display.

- **If you reorder the Space**, the shortcut follows it.
- **If you close the Space**, other apps can use the shortcut again.
- **To free up the keys**, clear the saved shortcut in <app-ui to="keyboard">Keyboard</app-ui>, or give the same keys to another Space.

## In the menu {#menu}

These work while the WhichSpace menu is open. To open it, right-click a Space in the menu bar.

<div class="actions orange">

| Shortcut      | What it does                                          |
| ------------- | ----------------------------------------------------- |
| <kbd>⌘H</kbd> | [Hide the Space](spaces.md#hide-a-space), or show it  |
| <kbd>⌘W</kbd> | [Close the Space](mouse.md#close-a-space)             |
| <kbd>⌘,</kbd> | Open WhichSpace settings                              |
| <kbd>⌘U</kbd> | Check for updates                                     |
| <kbd>⌘Q</kbd> | Quit WhichSpace                                       |

</div>

If the menu bar shows [only the active Space](spaces.md#show-only-the-active-space-or-every-space), left-click it to list them all. Then press the key shown beside a Space in [the list](spaces.md#pick-a-space-from-a-list) to switch to it:

- <kbd>1</kbd> to <kbd>9</kbd> for Spaces 1 to 9
- <kbd>0</kbd> for Space 10
- <kbd>A</kbd> to <kbd>F</kbd> for Spaces 11 to 16
