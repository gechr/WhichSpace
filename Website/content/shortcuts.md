---
title: Shortcuts
searchTitle: Automate macOS Spaces with Shortcuts
description: Automate WhichSpace with native actions in the Shortcuts app.
weight: 50
icon: layers
searchWords: [siri, spotlight, automation]
---

WhichSpace provides native actions in the [Shortcuts](https://support.apple.com/guide/shortcuts-mac/apdf22b0444c/mac) app - open Shortcuts, create a shortcut, and search for "WhichSpace".

## Switch Spaces

<div class="actions blue">

| Action                       | What it does                                                                   |
| ---------------------------- | ------------------------------------------------------------------------------ |
| **Switch Space**             | Switch to a Space by number, optionally applying a label and badge in one step |
| **Switch Left**              | Switch one Space to the left                                                   |
| **Switch Right**             | Switch one Space to the right                                                  |
| **Switch to Previous Space** | Switch back to the last visited Space                                          |

</div>

## Move windows {macos="14, 26.4+"}

Check [which macOS versions support moving windows](compatibility.md#move-windows).

<div class="actions purple">

| Action                   | What it does                                                              |
| ------------------------ | ------------------------------------------------------------------------- |
| **Move Window to Space** | Move the front window to a Space by number, optionally following it there |
| **Move Window Left**     | Move the front window one Space to the left                               |
| **Move Window Right**    | Move the front window one Space to the right                              |

</div>

## Read the current Space

<div class="actions green">

| Action                       | What it does                    |
| ---------------------------- | ------------------------------- |
| **Get Current Space Number** | Read the number into a shortcut |
| **Get Current Space Label**  | Read the label into a shortcut  |
| **Get Current Space Badge**  | Read the badge into a shortcut  |

</div>

## Set and reset

<div class="actions orange">

| Action                        | What it does                                    |
| ----------------------------- | ----------------------------------------------- |
| **Set Current Space Label**   | Apply a custom label                            |
| **Set Current Space Badge**   | Apply a custom badge                            |
| **Reset Current Space Label** | Revert the current Space's label to its default |
| **Reset Current Space Badge** | Revert the current Space's badge to its default |
| **Reset All Space Labels**    | Revert the label of every Space at once         |
| **Reset All Space Badges**    | Revert the badge of every Space at once         |

</div>

## Spotlight, Siri and AppleScript

"Switch Space" and "Get Current Space Number" are also available directly from Spotlight and Siri.

AppleScript exposes the same state through `space` and `display` objects. Setting a label or badge to `""` resets a single Space, and the `reset all space labels` / `reset all space badges` commands mirror the <app-ui>Reset All</app-ui> actions.
