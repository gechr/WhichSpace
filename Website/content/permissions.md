---
title: Switching Spaces (macOS 27.3+)
linkTitle: Permissions
description: Why switching Spaces needs system-wide access on macOS 27.3 and later, and how to turn it on or off.
weight: 80
icon: shield-check
searchWords: [accessibility, security, privacy, access, not working]
---

> [!IMPORTANT]
> You can see your current Space in the menu bar without granting access.
>
> If you also want to switch Spaces through WhichSpace, macOS asks you to grant <mac-ui>System & App Protection Override</mac-ui>

Using an earlier version of macOS? Check [feature compatibility and permissions](compatibility.md).

## Why does WhichSpace need system-wide access?

Ideally, WhichSpace would ask for permission _just_ to switch Spaces, but macOS doesn't offer that option.

Switching Spaces affects the whole desktop. <mac-ui class="dialog">Choose Apps</mac-ui> limits control to individual apps, so WhichSpace leaves switching disabled with that setting.

## What does WhichSpace use this access for?

<div class="actions blue">

| Feature                                                                                                           | What it does with access                                                                                                                                                                     |
| ----------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| [**Switching Spaces**](https://github.com/gechr/WhichSpace/blob/main/WhichSpace/SpaceSwitcher.swift)              | When you click or scroll over the menu bar icon or use a shortcut, WhichSpace sends a swipe gesture or keyboard shortcut to macOS                                                            |
| [**Instant swipes**](https://github.com/gechr/WhichSpace/blob/main/WhichSpace/TrackpadSwipes.swift)               | On macOS 27 and later, WhichSpace watches for trackpad swipes between Spaces, so it can switch without the animation. It ignores every other gesture                                         |
| [**Moving windows**](https://github.com/gechr/WhichSpace/blob/main/WhichSpace/SpaceWindowMover.swift)             | When you move a window to another Space, WhichSpace can check which window has focus and bring it to the front after the move                                                                |
| [**Closing Spaces**](https://github.com/gechr/WhichSpace/blob/main/WhichSpace/SpaceCloser.swift)                  | When you ask WhichSpace to close a Desktop, it finds that Desktop in [<mac-ui>Mission Control</mac-ui>](https://support.apple.com/guide/mac-help/mh35798/mac) and activates its close button |
| [**Reordering Spaces**](https://github.com/gechr/WhichSpace/blob/main/WhichSpace/SpaceReorder.swift)              | WhichSpace tracks a drag that starts on a Space in the menu bar and asks macOS to move that Desktop when you release it                                                                      |
| [**Mission Control labels**](https://github.com/gechr/WhichSpace/blob/main/WhichSpace/MissionControlLabels.swift) | When you show labels in Mission Control, WhichSpace finds where each Desktop's title is and draws your label over it                                                                         |

</div>

## What does WhichSpace _not_ use this access for?

WhichSpace doesn't use this permission to read your messages or email, look through your photos or files, or access your browsing history. It responds to the [keyboard shortcuts you set](https://github.com/gechr/WhichSpace/blob/main/WhichSpace/Hotkeys.swift) without recording what you type in other apps.

## What do the warnings mean?

The warnings describe what macOS would allow an app to do. Seeing messages or photos listed doesn't mean WhichSpace has accessed them.

## Can I approve just "Control Your Mac, Apps and Settings"?

No. <mac-ui>Control Your Mac, Apps and Settings</mac-ui> is the only category WhichSpace actually needs, but macOS doesn't let you grant it separately.

Each <mac-ui class="dialog warning">OK</mac-ui> acknowledges one warning. The final <mac-ui class="dialog">Allow System & App Protection Override</mac-ui> button grants them all together.

<img src="/images/control-warning.png" width="450" height="626" loading="lazy" alt="The macOS warning listing what system-wide control allows">

Only continue if you're comfortable with [the full access Apple describes](https://support.apple.com/en-us/149699).

You can choose <mac-ui class="dialog">Cancel</mac-ui> and keep using the menu bar indicator.

## How do I enable switching?

1. In WhichSpace, click <app-ui>Open System Settings</app-ui>, or go to <mac-ui>System Settings → Privacy & Security → System & App Protection Override</mac-ui> on macOS

2. If WhichSpace isn't listed, click `+` and select it

3. Click <mac-ui class="dialog">Override System Protections</mac-ui>

   <img src="/images/choose-apps.png" width="450" height="282" loading="lazy" alt="The Choose Apps screen, with the Override System Protections button">

4. Click <mac-ui class="dialog warning">OK</mac-ui> beside each category, then <mac-ui class="dialog warning">Allow System & App Protection Override</mac-ui>

   <img src="/images/allowed.png" width="450" height="626" loading="lazy" alt="Every category acknowledged, ready to allow the override">

5. Authenticate

   <img src="/images/authenticate.png" width="300" height="389" loading="lazy" alt="The macOS password prompt">

The banner in WhichSpace should disappear automatically once access is granted.

## Why is there a red icon beside WhichSpace?

The <svg width="17" height="17" viewBox="0 0 22 22" style="vertical-align: -0.18em" role="img" aria-label="red warning"><path d="M7.4 1.5h7.2l5.9 5.9v7.2l-5.9 5.9H7.4l-5.9-5.9V7.4z" fill="#eb4b46" stroke="#eb4b46" stroke-width="1.6" stroke-linejoin="round"/><path d="M11 6.2v5.6M11 15.4v.2" stroke="#fff" stroke-width="2.1" stroke-linecap="round"/></svg> icon beside <mac-ui class="dialog">Control your entire Mac and all apps</mac-ui> is expected and indicates that WhichSpace has system-wide access.

<img src="/images/whichspace-access.png" width="700" height="117" loading="lazy" alt="WhichSpace listed with full access and a red icon">

## I upgraded macOS. Do I need to do anything?

No, [existing access carries over](https://developer.apple.com/news/?id=oqng0zjk).

## How do I turn access off?

In <mac-ui>System & App Protection Override</mac-ui>, select <mac-ui class="dialog">WhichSpace.app</mac-ui> and click `–`
