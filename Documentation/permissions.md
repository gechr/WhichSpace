## Switching Spaces on macOS 27.3 and later

WhichSpace needs **System & App Protection Override** to switch Spaces. Without it, the menu bar indicator still works, but clicking it to switch Spaces doesn't.

- [Why does WhichSpace need system-wide access?](#why-does-whichspace-need-system-wide-access)
- [What do the warnings mean?](#what-do-the-warnings-mean)
- [How do I enable switching?](#how-do-i-enable-switching)
- [I upgraded macOS. Do I need to do anything?](#i-upgraded-macos-do-i-need-to-do-anything)
- [How do I turn access off?](#how-do-i-turn-access-off)

---

### Why does WhichSpace need system-wide access?

WhichSpace switches Spaces by sending a swipe gesture or keyboard shortcut to macOS. **macOS has no permission for just that**, so system-wide control is the only option. **Choose Apps** isn't enough.

---

### What do the warnings mean?

macOS lists everything an app with this permission could do. WhichSpace only needs **Control Your Mac, Apps and Settings**, but macOS currently doesn't let you grant it on its own. [Apple explains the permission](https://support.apple.com/en-us/149699).

<img src="images/control-warning.png" width="450">

---

### How do I enable switching?

1. In WhichSpace, click **Open System Settings**, or go to **System Settings → Privacy & Security → System & App Protection Override**

2. If WhichSpace isn't listed, click **+** and select it

3. Click **Override System Protections**

   <img src="images/choose-apps.png" width="450">

4. Click **OK** beside each category, then **Allow System & App Protection Override**

   <img src="images/allowed.png" width="450">

5. Authenticate

   <img src="images/authenticate.png" width="300">

The banner in WhichSpace clears once access is granted.

---

### I upgraded macOS. Do I need to do anything?

No. [Existing access carries over](https://developer.apple.com/documentation/macos-release-notes/macos-27_3-release-notes). The red icon beside **Control your entire Mac and all apps** is expected.

<img src="images/whichspace-access.png" width="560">

---

### How do I turn access off?

In **System & App Protection Override**, select **WhichSpace** and click **−**

<!-- rumdl-disable-file MD041 -->
