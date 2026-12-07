# Stop markers that match the routes (Dec 7)

Chris asked for better stop circles on the map: "They look slightly out of place. It's just these gray circles."

## What was wrong

Each stop was a 10-point white dot with a gray ring. Three things made it look off:

- It was drawn 16 points too high. SwiftUI pins a map marker by its bottom edge unless told otherwise, and the stop's 32-point tap area put the dot in the middle of that.
- It sat where the feed says the stop is, which is the curb, a few meters beside the line.
- The gray ring said nothing about which routes stop there, and the dot was the same size at every zoom.

## Options tried

Three looks were built behind a debug switch and shot in the simulator, dark and light, close in at Astor Place and zoomed out (`2026-12-07-stop-markers/options.jpg`):

- **A. Route-color rings.** A white dot ringed in the color of each route it serves, split into segments where routes share a stop.
- **B. One pill across the ribbon.** A white bar laid across every strand, subway-map style.
- **C. Quiet dots.** Tiny white beads until you open a route, stop or trip, then those stops grow into rings.

Chris first picked A, then asked for A and B together, pointing at the Transit app: a stop on one route is a dot in that route's color, and a stop where several routes run side by side is one pill across all of them.

## What was built

- `StopPlacement` (Models) puts each stop on its line. For a stop on several routes in color, it takes the first route's strand at the stop, cuts straight across the street there, and finds where each other route's strand crosses that cut. Strands within eight lanes of each other, and no more than a lane up or down the street, make up the ribbon. The stop is centered on it, with its width and the street's direction. A route whose line passes more than 40 m from the stop is ignored.
- `StopMarker` (Views) draws either a white dot with a ring in the route's color, or a white pill with a dark outline, turned to lie across the street.
- `MapScreen` sizes stops by zoom: 8 points with the whole network on screen, then 11, 14, and 17 close in. That is the dot's width or the pill's thickness; a pill is as long as the ribbon plus that. The open stop, and the stops where a trip gets on and off, are 8 points bigger, and trip stops are a dot in the color of the route you'd ride. Stops are placed again when the lanes are rebuilt (zoom) or when routes change color (opening a route, buses starting or stopping).
- Stop markers are now pinned by their center. Tap targets stay 32 points, the "is this tap on a marker" check uses the new spot, and buses still draw over stops.
- Debug builds take `-peek YES` to lower the panel once the map settles, so screenshots line up.

## What went wrong on the way

The first pill sat a strand to the left at 715 Broadway. Every route there either starts, ends, or turns, so taking each route's own spot for the stop gave points scattered up and down Broadway. Measuring straight across the street at one spot fixed it.

## Checked

- 6 tests in `StopPlacementTests` (156 in all, 1 skipped as before).
- Simulator, iPhone 17, 3 AM with no buses out: close in and a block out at Astor Place in dark and light, Lafayette near Canal, the whole network, Route A open, 715 Broadway open, and the demo bus driving past a stop.
- Not seen: trip stops with a real shuttle option (nothing was running), pinch-zooming on a phone, and turning the map. A pill turns with the map once you let go, since the map reports its heading when a gesture ends.
