# Stop markers that match the routes (Dec 7)

Chris asked for better stop circles on the map: "They look slightly out of place. It's just these gray circles."

## What was wrong

Each stop was a 10-point white dot with a gray ring, placed where the feed says the stop is. That spot is the curb, a few meters beside the line, so on Broadway the dot sat on the edge of a five-route ribbon instead of on it. The gray ring said nothing about which routes stop there, and the dot was the same size at every zoom.

## Options tried

Three looks were built behind a debug switch and shot in the simulator, dark and light, close in at Astor Place and zoomed out (`2026-12-07-stop-markers/options.jpg`):

- **A. Route-color rings.** A white dot ringed in the color of each route it serves, split into segments where routes share a stop.
- **B. One pill across the ribbon.** A white bar laid across every strand, subway-map style. The most distinctive, but it needed the most tuning and came out off-center at 715 Broadway.
- **C. Quiet dots.** Tiny white beads until you open a route, stop or trip, then those stops grow into rings.

Chris picked A.

## What was built

- `StopPlacement` (Models) moves each stop onto its line. On a shared street it sits in the middle of the strands in color that pass it. A route whose line is more than 40 m away doesn't move the stop, and strands more than 30 m apart count as another street, as at a corner stop.
- `StopMarker` (Views) draws the ring, one segment per route in letter order. Routes drawn gray get a gray segment.
- `MapScreen` sizes stops by zoom: 8 points with the whole network on screen, then 11, 14, and 17 close in. The open stop, and the stops where a trip gets on and off, are 8 points bigger. Trip stops keep a single ring in the color of the route you'd ride.
- Tap targets stay 32 points, and the "is this tap on a marker" check uses the new spot. Buses are drawn in their own layer above the map, so stops never cover them.
- Debug builds take `-peek YES` to lower the panel once the map settles, which made the screenshots line up.

## Checked

- 4 new tests in `StopPlacementTests` (154 in all, 1 skipped as before).
- Simulator, iPhone 17, 3 AM with no buses out: close in and a block out at Astor Place in dark and light, the whole network, Route A open, 715 Broadway open, and the demo bus driving past a stop.
- Not seen: trip stops with a real shuttle option (nothing was running), and pinch-zooming on a phone.
