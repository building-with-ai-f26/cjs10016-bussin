# Facing cone on the blue dot (Dec 7)

Chris asked for the live location to show which way the phone is facing, like Apple Maps and Google Maps. Today Bussin only does that during Go, with a beam drawn from the dot. This plan shows it whenever the blue dot shows.

## Why not Apple's own cone

MapKit draws its heading cone only when the map follows your heading, and that turns the whole map as you turn. Bussin's map stays north up, so Bussin keeps drawing its own cone under the system blue dot. It reuses the Go beam.

## What changes

1. **`Models/FacingCone.swift` (new, no UI).** Two small rules, both tested:
   - **Easing.** Each compass reading moves the cone part of the way toward it, the short way round (350° to 10° turns 20°, not 340°). Changes under 2° are ignored so a phone sitting still doesn't wobble.
   - **Accuracy.** iOS says how many degrees the compass might be off. A good compass (20° or better) gets a 45° cone. A worse one gets a wider cone, twice its error. Past 50° off, or when iOS says the compass needs calibrating, the cone hides.
2. **`Store/LocationAccess.swift`.** The compass runs whenever location runs on screen, not only during Go, and stops the moment Bussin leaves the screen, even during a Go trip (nobody sees the cone with the screen off, and Go's alerts don't use it). It also keeps the latest position, so the cone sits on the dot. The position only updates after a 2 m move, so the map isn't redrawn for GPS jitter. No new permission: the compass rides on the location permission Bussin already has, and Info.plist doesn't change.
3. **`Views/MapScreen.swift`.** The Go-only beam becomes the everyday cone, drawn just under the blue dot. It's its own small view, so compass readings redraw the cone and not the whole map. Nothing near the stop circles changes (another session is restyling those).
4. **Debug only: `-fakeHeading`.** The simulator has no compass. `-fakeHeading spin` turns a pretend compass slowly with some wobble, `-fakeHeading 90` holds it at 90°, and `-fakeHeadingAccuracy 35` shows the wider cone. Release builds ignore these.
5. **`docs/privacy.html`.** One sentence: while Bussin is open it reads which way the phone faces to point the cone, and that never leaves the phone.

## Checks

- New tests for the easing and accuracy rules; the full suite runs before the commit.
- Simulator screenshots in light and dark, with a fixed heading, spinning, and a wide cone.
- The real compass needs a check on Chris's phone: turn in place, and see the cone follow smoothly and point the right way.

Goes in TestFlight build 9.
