# WhichSpace

Have you ever forgotten _which space_ is currently active on macOS and wanted a quick way to tell? Didn't think so... but I did!

<img src="Screenshots/WhichSpace.png">

## Overview

- [**Multiple Spaces**](#spaces) - Show current Space only, or all Spaces at once
- [**Multiple Displays**](#displays) - Include Spaces from every display in the menu bar icon
- [**Click-to-Switch**](#click-on-a-space-to-switch-to-it) - Jump to any Space directly from the menu bar
- [**Move Windows**](#moving-windows) - Send the front window to another Space
- [**Scroll-to-Switch**](#click-on-a-space-to-switch-to-it) - Cycle through Spaces by scrolling over the menu bar icon
- [**Colors**](#colors) - Set foreground and background colors per Space
- [**Icons**](#icons) - Choose from multiple icon styles (square, circle, triangle, and more)
- [**Labels**](#labels) - Replace Space numbers with custom text labels
- [**Symbols**](#symbols) - Use native macOS symbols instead of numbers
- [**Emojis**](#symbols) - Use emojis to get even more creative
- [**Badges**](#badges) - Add a small character of your choice next to the Space number
- [**Size**](#size) - Scale icons to your preference
- [**Fonts**](#fonts) - Choose a custom font per Space
- [**Keybinds**](#keybinds) - Global keyboard shortcuts to switch to any Space
- [**Sound**](#sounds) - Play a sound when switching Spaces
- [**Shortcuts**](#shortcuts) - Native actions for the Shortcuts app
- [**AppleScript**](#scripting) - Automate with scripting support
- [**URL Scheme**](#url-scheme) - Control via `whichspace://` links
- **Launch at Login** - Start automatically with macOS
- **Auto-Updates** - Stay up-to-date with automatic updates
- **Localization** - Translated into multiple languages

## Installation

### Homebrew _(recommended)_

```text
brew install --cask whichspace
```

### GitHub

- Download [`WhichSpace.zip`](https://github.com/gechr/WhichSpace/releases/latest/download/WhichSpace.zip)
- Extract `WhichSpace.zip` and run `WhichSpace.app`
- Future updates will be handled automatically

## Features

### Spaces

#### Show only the active Space, or every Space

<img src="Screenshots/ShowAllSpaces.png">

#### Click on a Space to switch to it

<img src="Screenshots/ClickToSwitch.gif">

On macOS 27.3 and later, [learn why switching Spaces requires system-wide control and what the permission warnings mean](Documentation/permissions.md).

> [!NOTE]
> Inactive Spaces are dimmed by default.
>
> Empty Spaces can be hidden entirely.

---

### Displays

#### Include Spaces from your other Displays, or just the current one

<img src="Screenshots/ShowAllDisplays.png">

> [!NOTE]
> macOS allows an app only one menu bar item, mirrored on every display, so WhichSpace cannot show a different number on each monitor. This setting draws every display's Spaces into that one item.
>
> A vertical separator is shown between Displays.
>
> Full-screen apps are shown as their app icon (or **F**) and can be hidden entirely.

---

### Colors

#### Choose foreground and background colors for each Space, or apply one color to all Spaces

<img src="Screenshots/SectionColor.png" width="500">

---

### Icons

#### Choose from a variety of icons for each Space, or apply one icon to all Spaces

<img src="Screenshots/SectionNumber.png" width="500">

---

### Symbols

#### Use custom symbols instead of numbers for a more personalised look

<img src="Screenshots/PickerSymbol.png" width="500">

#### Or pick an emoji instead

<img src="Screenshots/PickerEmoji.png" width="500">

---

### Badges

#### Add a small character next to the Space number

<img src="Screenshots/SectionBadge.png" width="500">

> [!NOTE]
> Use `#` as the badge character to insert the current Space number.

---

### Labels

#### Replace Space numbers with custom text labels

<img src="Screenshots/SectionLabel.png" width="500">

> [!NOTE]
> Use `{#}` in a label to insert the current Space number, e.g. `{#} - Work` → `3 - Work`.

> [!TIP]
> If your Spaces keep changing order by themselves, turn off **Automatically rearrange Spaces based on most recent use** under **System Settings → Desktop & Dock → Mission Control**. With it on, macOS moves the Space you switch to towards the front on every switch. WhichSpace keeps each Space's colors, icon and label with it either way.

---

### Size

#### Adjust the scale and padding of the icons in the menu bar

<img src="Screenshots/SectionSize.png" width="500">

---

### Fonts

#### Choose a custom font for each Space, or apply one font to all Spaces

<img src="Screenshots/SectionFont.png" width="500">

---

### Keybinds

#### Switch Spaces or move windows with global keyboard shortcuts

<img src="Screenshots/SectionKeybinds.png" width="500">

In **Keyboard → Full-Screen Spaces**, assign a shortcut to an open full-screen window or Split View pair on any display. The shortcut follows the Space when you reorder it. Closing the Space releases the shortcut for other apps. You can clear its saved binding in Keyboard settings or reuse the same keys for another Space.

> [!NOTE]
> The **Window** shortcuts move the front window between Spaces.
>
> **Send** leaves you on the current Space, while **Move** follows the window there.
>
> On macOS 27.3 and later, both actions use [system-wide access](Documentation/permissions.md) to switch Desktops on the same display. **Send** briefly shows the destination before switching back.

---

### Sounds

#### Play a sound when switching Spaces

<img src="Screenshots/SectionSound.png" width="500">

Choose from built-in macOS system sounds, or add your own custom sounds.

To add a custom sound:

1. Create the `~/Library/Sounds` directory (if it doesn't already exist)
2. Copy your sound file into the directory
3. The sound will appear under the **User** section in the Sound menu

---

### Shortcuts

#### Automate WhichSpace with Shortcuts

WhichSpace provides native actions in the [Shortcuts](https://support.apple.com/guide/shortcuts-mac/apdf22b0444c/mac) app - open Shortcuts, create a shortcut, and search for "WhichSpace":

- **Switch Space** - switch to a Space by number, optionally applying a label and badge in one step
- **Switch Left** / **Switch Right** - switch one Space in either direction
- **Switch to Previous Space** - switch back to the last visited Space
- **Move Window to Space** - move the front window to a Space by number, optionally following it there
- **Move Window Left** / **Move Window Right** - move the front window one Space in either direction
- **Get Current Space Number** / **Label** / **Badge** - read the current Space state into a shortcut
- **Set Current Space Label** / **Badge** - apply a custom label or badge
- **Reset Current Space Label** / **Badge** - revert the current Space to its default
- **Reset All Space Labels** / **Badges** - revert every Space at once

"Switch Space" and "Get Current Space Number" are also available directly from Spotlight and Siri.

AppleScript exposes the same state through `space` and `display` objects. Setting a label or badge to "" resets a single Space, and the `reset all space labels` / `reset all space badges` commands mirror the **Reset All** actions.

---

### Scripting

#### Automate WhichSpace with AppleScript

With **Wrap Around** enabled, left and right wrap between the first and last eligible Spaces. This applies to switching Spaces, sending windows and moving windows through AppleScript, Shortcuts and URLs.

##### Switching

```bash
# Switch by number (follows the numbering preference)
osascript -e 'tell application "WhichSpace" to switch to space number 3'

# Switch by position on a display (counts fullscreen Spaces)
osascript -e 'tell application "WhichSpace" to switch to space 2 of display 2'

# Switch by label on the current display
osascript -e 'tell application "WhichSpace" to switch to space named "Studio"'

# Switch to a Space and apply a label in one step
osascript -e 'tell application "WhichSpace" to switch to space number 3 label "Work"'

# Switch to a Space and apply a badge in one step
osascript -e 'tell application "WhichSpace" to switch to space number 3 badge "A"'

# Switch one Space to the left or right
osascript -e 'tell application "WhichSpace" to switch left'
osascript -e 'tell application "WhichSpace" to switch right'

# Switch back to the last visited Space
osascript -e 'tell application "WhichSpace" to switch to previous space'
```

##### Moving windows

`send` leaves you on the original Space. `move` follows the window.

```bash
# Send the front window to a Space and finish on the original Space
osascript -e 'tell application "WhichSpace" to send front window to space number 3'

# Move the front window to a Space and switch to it
osascript -e 'tell application "WhichSpace" to move front window to space number 3'

# Send or move the front window one Space to the left or right
osascript -e 'tell application "WhichSpace" to send front window left'
osascript -e 'tell application "WhichSpace" to move front window right'
```

> [!NOTE]
> Requires macOS Sonoma, or Tahoe 26.4 and later. Unsupported on Sequoia.

##### Spaces

Spaces are objects: `space N` addresses the current display, `space N of display M` addresses another display, and `current space` is the Space you are on. Positions are fixed per display, unaffected by the numbering preference.

```bash
# Get the current Space number (1-based numeric index)
osascript -e 'tell application "WhichSpace" to get current space number'

# Count the Spaces on the current display, or on another display
osascript -e 'tell application "WhichSpace" to count spaces'
osascript -e 'tell application "WhichSpace" to count spaces of display 2'

# Get the current Space as an object, e.g. `space 3 of application "WhichSpace"`
osascript -e 'tell application "WhichSpace" to get current space'

# Get the labels of all Spaces on the current display, in order
osascript -e 'tell application "WhichSpace" to get label of every space'

# Get the badges of all Spaces on the current display, in the same order
osascript -e 'tell application "WhichSpace" to get badge of every space'
```

##### Labels

```bash
# Get the current Space label (as shown in the menu bar, e.g. "1", "2", "F" for fullscreen)
osascript -e 'tell application "WhichSpace" to get label of current space'

# Set a custom label for the current Space
osascript -e 'tell application "WhichSpace" to set label of current space to "Work"'

# Set a custom label for any Space, without switching to it
osascript -e 'tell application "WhichSpace" to set label of space 3 to "Mail"'

# Reset a Space label to its default (e.g. the Space number)
osascript -e 'tell application "WhichSpace" to set label of space 3 to ""'

# Reset the labels of all Spaces on every display to their defaults
osascript -e 'tell application "WhichSpace" to reset all space labels'
```

##### Badges

```bash
# Get the current Space badge character
osascript -e 'tell application "WhichSpace" to get badge of current space'

# Set a single-character badge for any Space ("#" shows the Space number)
osascript -e 'tell application "WhichSpace" to set badge of current space to "A"'
osascript -e 'tell application "WhichSpace" to set badge of space 2 to "#"'

# Reset a Space badge to its default
osascript -e 'tell application "WhichSpace" to set badge of space 2 to ""'

# Reset the badges of all Spaces on every display to their defaults
osascript -e 'tell application "WhichSpace" to reset all space badges'
```

##### Symbols and emoji

Hover over a symbol in the Settings picker to see its name.

```bash
# Show an SF Symbol instead of the Space number
osascript -e 'tell application "WhichSpace" to set symbol of space 3 to "curlybraces"'

# Show an emoji instead, exactly as written, including skin tones
osascript -e 'tell application "WhichSpace" to set emoji of space 3 to "🎨"'

# Read the symbol or emoji ("" when the Space shows the other kind, or none)
osascript -e 'tell application "WhichSpace" to get symbol of space 3'
osascript -e 'tell application "WhichSpace" to get emoji of space 3'

# Remove the icon, so the Space shows its number or label again
osascript -e 'tell application "WhichSpace" to set symbol of space 3 to ""'

# Reset the icon to follow the shared or default style again
osascript -e 'tell application "WhichSpace" to reset icon for space 3'
```

##### Colors

Colors are `RRGGBB`, or `RRGGBBAA` with alpha. Reading returns `""` when no color is configured. Foreground and background are stored as a pair.

```bash
# Set the foreground and background colors of a Space
osascript -e 'tell application "WhichSpace" to set foreground color of space 3 to "CC30E0"'
osascript -e 'tell application "WhichSpace" to set background color of space 3 to "202020"'

# Tint the symbol separately, with a translucent chip behind it
osascript -e 'tell application "WhichSpace" to set symbol color of space 3 to "FFFFFF"'
osascript -e 'tell application "WhichSpace" to set symbol background color of space 3 to "00000080"'

# Let the symbol follow the foreground color again, and drop the chip
osascript -e 'tell application "WhichSpace" to set symbol color of space 3 to ""'
osascript -e 'tell application "WhichSpace" to set symbol background color of space 3 to ""'

# Reset all colors of a Space to follow the shared or default style again
osascript -e 'tell application "WhichSpace" to reset color for space 3'

# Reset every customization of a Space, as the Reset button in Settings does
osascript -e 'tell application "WhichSpace" to reset space 3'
```

##### Diagnostics

```bash
# Copy a summary of your setup to the clipboard, and print it
osascript -e 'tell application "WhichSpace" to copy diagnostics'
```

##### Settings import/export

Export or restore a complete JSON backup without opening a file picker:

```applescript
tell application "WhichSpace"
    export settings to POSIX file "/Users/george/Desktop/design.json"
    import settings from POSIX file "/Users/george/Desktop/design.json"
end tell
```

Import accepts regular backup files up to 4 MiB and restores global settings, update preferences, Space customizations, and hotkeys. Export overwrites an existing file. Failures are returned as AppleScript errors.

##### Displays

Displays are numbered in the same order as the display picker in WhichSpace settings.

```bash
# Get the system names of all displays, e.g. "Built-in Retina Display"
osascript -e 'tell application "WhichSpace" to get name of every display'

# Address a Space on a specific display
osascript -e 'tell application "WhichSpace" to set label of space 2 of display 2 to "Mail"'

# Read every Space label on a specific display
osascript -e 'tell application "WhichSpace" to get label of every space of display 2'
```

---

### URL Scheme

#### Automate WhichSpace from anywhere

```bash
# Switch to a specific Space by number
open "whichspace://switch/3"

# Switch to a Space and apply a label and badge in one step
open "whichspace://switch/3?label=Work&badge=A"

# Switch one Space to the left or right
open "whichspace://switch/left"
open "whichspace://switch/right"

# Switch back to the last visited Space
open "whichspace://switch/previous"

# Send the front window to a Space and finish on the original Space
open "whichspace://send/3"

# Move the front window to a Space and switch to it
open "whichspace://move/3"

# Send or move the front window one Space to the left or right
open "whichspace://send/left"
open "whichspace://move/right"

# Copy a summary of your setup, ready to paste into a bug report
open "whichspace://diagnostics/copy"
```

Export and import the same backups through the URL scheme:

```bash
open "whichspace://settings/export?path=/Users/george/Desktop/design.json"
open "whichspace://settings/import?path=/Users/george/Desktop/design.json"
```

Use an absolute path and encode spaces as `%20`.

Imports and overwrites require confirmation.

`space/N` is the position on the current display, counting fullscreen Spaces, regardless of the numbering preference. Add `display=M` for another display. An invalid value shows an alert and nothing is applied.

```bash
# Set the symbol and colors of Space 3 on the current display
open "whichspace://space/3?symbol=curlybraces&foreground=CC30E0&background=202020"

# Set an emoji, symbol colors, label and badge of Space 2 on display 2 in one step
open "whichspace://space/2?display=2&emoji=%F0%9F%8E%A8&symbol-color=FFFFFF&symbol-background=00000080&label=Art&badge=%23"

# An empty symbol, emoji, label, badge or symbol color clears it, like setting "" in AppleScript
open "whichspace://space/3?symbol=&symbol-color="

# Reset every customization of a Space, as the Reset button in Settings does
open "whichspace://space/3/reset"

# Reset only the colors or the icon of a Space
open "whichspace://space/3/reset/color"
open "whichspace://space/3/reset/icon?display=2"
```
