## Switching Spaces on macOS 27.3 and later

> [!NOTE]
> You can see your current Space in the menu bar without granting access.
>
> If you also want to switch Spaces through WhichSpace, macOS asks you to grant **System & App Protection Override**.

---

- [Why does WhichSpace need system-wide access?](#why-does-whichspace-need-system-wide-access)
- [What does WhichSpace use this access for?](#what-does-whichspace-use-this-access-for)
- [What does WhichSpace _not_ use this access for?](#what-does-whichspace-not-use-this-access-for)
- [What do the warnings mean?](#what-do-the-warnings-mean)
- [Can I approve just "Control Your Mac, Apps and Settings"?](#can-i-approve-just-control-your-mac-apps-and-settings)
- [How do I enable switching?](#how-do-i-enable-switching)
- [I upgraded macOS. Do I need to do anything?](#i-upgraded-macos-do-i-need-to-do-anything)
- [How do I turn access off?](#how-do-i-turn-access-off)

---

### Why does WhichSpace need system-wide access?

Ideally, WhichSpace would ask for permission _just_ to switch Spaces, but macOS doesn't offer that option.

Switching Spaces affects the whole desktop. **Choose Apps** limits control to individual apps, so WhichSpace leaves switching disabled with that setting.

---

### What does WhichSpace use this access for?

- **[Switching Spaces](../WhichSpace/SpaceSwitcher.swift)**
  - When you click or scroll over the menu bar icon or use a shortcut, WhichSpace sends a swipe gesture or keyboard shortcut to macOS
- **[Moving windows](../WhichSpace/SpaceWindowMover.swift)**
  - When you move a window to another Space, WhichSpace can check which window has focus and bring it to the front after the move
- **[Closing Spaces](../WhichSpace/SpaceCloser.swift)**
  - When you ask WhichSpace to close a Desktop, it finds that Desktop in Mission Control and activates its close button.

---

### What does WhichSpace _not_ use this access for?

WhichSpace doesn't use this permission to read your messages or email, look through your photos or files, or access your browsing history. It responds to the [keyboard shortcuts you set](../WhichSpace/Hotkeys.swift) without recording what you type in other apps.

---

### What do the warnings mean?

The warnings describe what macOS would allow an app to do. Seeing messages or photos listed doesn't mean WhichSpace has accessed them.

---

### Can I approve just "Control Your Mac, Apps and Settings"?

No. **Control Your Mac, Apps and Settings** is the only category WhichSpace actually needs, but macOS doesn't let you grant it separately.

Each **OK** acknowledges one warning. The final **Allow System & App Protection Override** button grants them all together.

<img src="images/control-warning.png" width="450">

Only continue if you're comfortable with [the full access Apple describes](https://support.apple.com/en-us/149699).

You can choose **Cancel** and keep using the menu bar indicator.

---

### How do I enable switching?

1. In WhichSpace, click **Open System Settings**, or go to **System Settings → Privacy & Security → System & App Protection Override**

2. If WhichSpace isn't listed, click `+` and select it

3. Click **Override System Protections**

   <img src="images/choose-apps.png" width="450">

4. Click **OK** beside each category, then **Allow System & App Protection Override**

   <img src="images/allowed.png" width="450">

5. Authenticate

   <img src="images/authenticate.png" width="300">

The banner in WhichSpace should disappear automatically once access is granted.

---

### I upgraded macOS. Do I need to do anything?

No. [Existing access carries over](https://developer.apple.com/documentation/macos-release-notes/macos-27_3-release-notes). The red icon beside **Control your entire Mac and all apps** is expected.

<img src="images/whichspace-access.png" width="700">

---

### How do I turn access off?

In **System & App Protection Override**, select **WhichSpace** and click `−`

<!-- rumdl-disable-file MD041 -->
