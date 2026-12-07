# Fix the Light/Dark switch (Dec 7)

**For riders:** the Light/Dark switch at the bottom of Home now changes the whole app, both ways. Before, picking Light turned the map light but left the panel dark, and switching back to Dark did nothing at all.

## What was wrong

`BussinApp` set the mode with `.preferredColorScheme` on `MapScreen`. The panel is a sheet shown from `MapScreen` that never closes. A change to `preferredColorScheme` didn't reach that sheet, so the panel kept whichever mode the app opened in. Once the sheet was up, later changes were dropped too, which is why Light → Dark left the map light.

Reproduced in the simulator on Dec 7 before changing anything: open dark, pick Light with the panel up (map light, panel dark), then pick Dark (map stays light).

## The fix

Set the mode on the app's window instead (`overrideUserInterfaceStyle`). The window holds the map and every sheet over it, so one setting reaches all of them.

- `Appearance.applyToWindows()` sets the saved choice on every window of the app.
- `BussinApp` calls it when the map screen appears and whenever the choice changes. `.preferredColorScheme` is gone, so the two can't fight.

Nothing else changes: the stored key is still `appearance`, Dark is still the default, and the switch on Home is untouched.

## Checked

In a simulator of its own (a shared one was being restarted by another session), with the panel open at the switch:

- Light → Dark → Light → Dark: map and panel matched every time.
- Saved Dark opens dark on a phone set to light mode, and saved Light opens light on a phone set to dark mode.
- The From picker on the trip screen, a sheet opened later, follows both modes, and so does the keyboard.

Test the switch by tapping it in the app. The `-appearance` launch argument overrides what the app saves, so it makes the switch look broken. Writing the value with `simctl spawn … defaults write` doesn't reach the app's own settings file either.

## Screenshots

- `2026-12-07-light-dark-switch/light.jpg`: picking Light, before and after.
- `2026-12-07-light-dark-switch/dark.jpg`: going back to Dark, before and after.
- `2026-12-07-light-dark-switch/from-picker.jpg`: the From picker in each mode.
