---
title: AppleScript
searchTitle: Control macOS Spaces with AppleScript
description: Switch Spaces, move windows and customize every Space with AppleScript.
weight: 60
icon: scroll-text
searchWords: [script, terminal, osascript, automation]
searchRank: 0.6
---

Use these commands in your own scripts, or run one from Terminal with `osascript`:

```bash
osascript -e 'tell application "WhichSpace" to switch to space number 3'
```

<div class="copy-hint">

> [!TIP]
> Click any command below to copy it in this form.

</div>

## Switching

<div class="actions blue wide" data-command="osascript">

| Command                                 | What it does                                                |
| --------------------------------------- | ----------------------------------------------------------- |
| `switch to space number 3`              | Switch by number, following the numbering preference        |
| `switch to space 2 of display 2`        | Switch by position on a Display, counting fullscreen Spaces |
| `switch to space named "Studio"`        | Switch by label on the current Display                      |
| `switch to space number 3 label "Work"` | Switch to a Space and apply a label in one step             |
| `switch to space number 3 badge "A"`    | Switch to a Space and apply a badge in one step             |
| `switch left`                           | Switch one Space to the left                                |
| `switch right`                          | Switch one Space to the right                               |
| `switch to previous space`              | Switch back to the last visited Space                       |

</div>

<app-ui to="mouse/scroll-wrap-around">Mouse → Behavior → Wrap Around</app-ui> makes left and right wrap between the first and last eligible Spaces. This applies to switching Spaces, sending windows and moving windows through AppleScript, Shortcuts and URLs.

## Moving windows {macos="14, 26.4+"}

`send` leaves you on the original Space. `move` follows the window.

<div class="actions purple wide" data-command="osascript">

| Command                               | What it does                                                      |
| ------------------------------------- | ----------------------------------------------------------------- |
| `send front window to space number 3` | Send the front window to a Space and finish on the original Space |
| `move front window to space number 3` | Move the front window to a Space and switch to it                 |
| `send front window left`              | Send the front window one Space to the left                       |
| `move front window right`             | Move the front window one Space to the right and follow it        |

</div>

> [!WARNING]
> Window moves are unavailable on Sequoia 15 and Tahoe 26.0-26.3. See [macOS compatibility](compatibility.md#move-windows).

## Spaces

Spaces are objects: `space N` addresses the current Display, `space N of display M` addresses another Display, and `current space` is the Space you are on. Positions are fixed per Display, unaffected by the numbering preference.

<div class="actions green wide" data-command="osascript">

| Command                     | What it does                                                                   |
| --------------------------- | ------------------------------------------------------------------------------ |
| `get current space number`  | Get the current Space number, following the numbering preference               |
| `count spaces`              | Count the Spaces on the current Display                                        |
| `count spaces of display 2` | Count the Spaces on another Display                                            |
| `get current space`         | Get the current Space as an object, e.g. `space 3 of application "WhichSpace"` |
| `get label of every space`  | Get the labels of all Spaces on the current Display, in order                  |
| `get badge of every space`  | Get the badges of all Spaces on the current Display, in the same order         |

</div>

## Labels

<div class="actions orange wide" data-command="osascript">

| Command                                | What it does                                                                               |
| -------------------------------------- | ------------------------------------------------------------------------------------------ |
| `get label of current space`           | Get the current Space label as shown in the menu bar, e.g. `1`, `2`, or `F` for fullscreen |
| `set label of current space to "Work"` | Set a custom label for the current Space                                                   |
| `set label of space 3 to "Mail"`       | Set a custom label for any Space, without switching to it                                  |
| `set label of space 3 to ""`           | Reset a Space label to its default, e.g. the Space number                                  |
| `reset all space labels`               | Reset the labels of all Spaces on every Display to their defaults                          |

</div>

## Badges

<div class="actions blue wide" data-command="osascript">

| Command                             | What it does                                                      |
| ----------------------------------- | ----------------------------------------------------------------- |
| `get badge of current space`        | Get the current Space badge character                             |
| `set badge of current space to "A"` | Set a single-character badge for the current Space                |
| `set badge of space 2 to "#"`       | Set a badge for any Space. `#` shows the Space number             |
| `set badge of space 2 to ""`        | Reset a Space badge to its default                                |
| `reset all space badges`            | Reset the badges of all Spaces on every Display to their defaults |

</div>

## Symbols and emoji

Hover over a symbol in the Settings picker to see its name.

<div class="actions purple wide" data-command="osascript">

| Command                                  | What it does                                                            |
| ---------------------------------------- | ----------------------------------------------------------------------- |
| `set symbol of space 3 to "curlybraces"` | Show an SF Symbol instead of the Space number                           |
| `set emoji of space 3 to "🎨"`           | Show an emoji instead, exactly as written, including skin tones         |
| `get symbol of space 3`                  | Read the symbol. Returns `""` when the Space shows an emoji, or neither |
| `get emoji of space 3`                   | Read the emoji. Returns `""` when the Space shows a symbol, or neither  |
| `set symbol of space 3 to ""`            | Remove the icon, so the Space shows its number or label again           |
| `reset icon for space 3`                 | Reset the icon to follow the shared or default style again              |

</div>

## Colors

Colors are `RRGGBB`, or `RRGGBBAA` with alpha. Reading returns `""` when no color is configured. Foreground and background are stored as a pair.

<div class="actions green wide" data-command="osascript">

| Command                                                | What it does                                                               |
| ------------------------------------------------------ | -------------------------------------------------------------------------- |
| `set foreground color of space 3 to "CC30E0"`          | Set the foreground color of a Space                                        |
| `set background color of space 3 to "202020"`          | Set the background color of a Space                                        |
| `set symbol color of space 3 to "FFFFFF"`              | Tint the symbol separately                                                 |
| `set symbol background color of space 3 to "00000080"` | Put a translucent chip behind the symbol                                   |
| `set symbol color of space 3 to ""`                    | Let the symbol follow the foreground color again                           |
| `set symbol background color of space 3 to ""`         | Drop the chip behind the symbol                                            |
| `reset color for space 3`                              | Reset all colors of a Space to follow the shared or default style again    |
| `reset space 3`                                        | Reset every customization of a Space, as the Reset button in Settings does |

</div>

## Displays

Displays are numbered in the same order as the Display picker in WhichSpace settings.

<div class="actions orange wide" data-command="osascript">

| Command                                       | What it does                                                         |
| --------------------------------------------- | -------------------------------------------------------------------- |
| `get name of every display`                   | Get the system names of all Displays, e.g. `Built-in Retina Display` |
| `set label of space 2 of display 2 to "Mail"` | Address a Space on a specific Display                                |
| `get label of every space of display 2`       | Read every Space label on a specific Display                         |

</div>

## Diagnostics

<div class="actions blue wide" data-command="osascript">

| Command            | What it does                                                |
| ------------------ | ----------------------------------------------------------- |
| `copy diagnostics` | Copy a summary of your setup to the clipboard, and print it |

</div>

## Settings import/export

Export or restore a complete JSON backup without opening a file picker:

```applescript
tell application "WhichSpace"
    export settings to POSIX file "/Users/you/Desktop/design.json"
    import settings from POSIX file "/Users/you/Desktop/design.json"
end tell
```

Import accepts regular backup files up to 4 MiB and restores global settings, update preferences, Space customizations, and hotkeys. Export overwrites an existing file. Failures are returned as AppleScript errors.
