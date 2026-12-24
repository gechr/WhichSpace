---
title: URL Scheme
searchTitle: Control macOS Spaces with links
description: Control WhichSpace from anywhere with whichspace:// links.
weight: 70
icon: link
searchWords: [deep link, automation]
searchRank: 0.6
---

Automate WhichSpace from anywhere that can open a link. Every link starts with `whichspace://`:

```bash
open "whichspace://switch/3"
```

<div class="copy-hint">

> [!TIP]
> Click any link below to copy it in this form.

</div>

## Switching

<div class="actions blue wide" data-command="open">

| Link                          | What it does                                              |
| ----------------------------- | --------------------------------------------------------- |
| `switch/3`                    | Switch to a specific Space by number                      |
| `switch/3?label=Work&badge=A` | Switch to a Space and apply a label and badge in one step |
| `switch/left`                 | Switch one Space to the left                              |
| `switch/right`                | Switch one Space to the right                             |
| `switch/previous`             | Switch back to the last visited Space                     |

</div>

## Moving windows {macos="14, 26.4+"}

Check [which macOS versions support moving windows](compatibility.md#move-windows).

<div class="actions purple wide" data-command="open">

| Link         | What it does                                                      |
| ------------ | ----------------------------------------------------------------- |
| `send/3`     | Send the front window to a Space and finish on the original Space |
| `move/3`     | Move the front window to a Space and switch to it                 |
| `send/left`  | Send the front window one Space to the left                       |
| `move/right` | Move the front window one Space to the right and follow it        |

</div>

## Customizing Spaces

`space/N` is the position on the current Display, counting fullscreen Spaces, regardless of the numbering preference. An invalid value shows an alert and nothing is applied.

Put a `?` after `space/N`, then add any of these, joined with `&`:

<div class="actions green">

| Parameter                    | What it sets                                                   |
| ---------------------------- | -------------------------------------------------------------- |
| `symbol=curlybraces`         | An SF Symbol                                                   |
| `emoji=%F0%9F%8E%A8`         | An emoji                                                       |
| `foreground=CC30E0`          | The foreground color                                           |
| `background=202020`          | The background color                                           |
| `symbol-color=FFFFFF`        | The symbol color                                               |
| `symbol-background=00000080` | The color behind the symbol                                    |
| `label=Art`                  | The label                                                      |
| `badge=A`                    | The badge. Use `%23` (an encoded `#`) to show the Space number |
| `display=2`                  | The Display the Space is on, if not the current one            |

</div>

Set several in one step:

```bash
# Set the symbol and colors of Space 3 on the current Display
open "whichspace://space/3?symbol=curlybraces&foreground=CC30E0&background=202020"

# Set an emoji, symbol colors, label and badge of Space 2 on Display 2
open "whichspace://space/2?display=2&emoji=%F0%9F%8E%A8&symbol-color=FFFFFF&symbol-background=00000080&label=Art&badge=%23"
```

## Resetting Spaces

<div class="actions orange wide" data-command="open">

| Link                            | What it does                                                                                            |
| ------------------------------- | ------------------------------------------------------------------------------------------------------- |
| `space/3?symbol=&symbol-color=` | Leave a symbol, emoji, label, badge or symbol color empty to clear it, like setting `""` in AppleScript |
| `space/3/reset`                 | Reset every customization of a Space, as the Reset button in Settings does                              |
| `space/3/reset/color`           | Reset only the colors of a Space                                                                        |
| `space/3/reset/icon?display=2`  | Reset only the icon of a Space, here on Display 2                                                       |

</div>

## Settings and diagnostics

Settings use the same [backups as AppleScript](applescript.md#settings-importexport).

<div class="actions blue wide" data-command="open">

| Link                                                  | What it does                                                   |
| ----------------------------------------------------- | -------------------------------------------------------------- |
| `settings/export?path=/Users/you/Desktop/design.json` | Export a backup                                                |
| `settings/import?path=/Users/you/Desktop/design.json` | Import a backup                                                |
| `diagnostics/copy`                                    | Copy a summary of your setup, ready to paste into a bug report |

</div>

Use an absolute path and encode spaces as `%20`. Imports and overwrites require confirmation.
