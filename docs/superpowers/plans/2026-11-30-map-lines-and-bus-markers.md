# Map and trip fixes: buses on their line, idle routes faded, shared streets side by side, times on every step

Nov 30, 2026. From Chris's screenshots on his phone (build 4).

## What's wrong

1. **Buses sit off their route.** The marker is drawn at Passio's raw GPS point. Between tall buildings GPS drifts 30 to 100 m, so a Route E bus shows up in the middle of a block. `BusTracker` already snaps every bus onto its route (that's how arrival times work), but the map never uses that position. A bus 150 to 300 m off its route (on a break, or heading back to the garage) is still drawn, and still counted, as if it were on the route.
2. **Shared streets show one color.** On Broadway, Lafayette, and 14th Street several routes share the same street. Each line is drawn on top of the last, so the topmost one hides the rest.
3. **Routes with no buses are drawn at full strength.** Route W runs only on weekends, but its orange line covers Broadway and Lafayette every weekday.

4. **Trip steps have no times.** During Go, "Walk to 715 Broadway", "Ride Route E to First Avenue At 17th Street", and "Walk to 6 Peter Cooper Rd" don't say how long each takes or when you'll get there. Only the big headline has a time.

Chris chose: side-by-side lanes for shared streets, and fading for routes with no bus running.

## Part 1: buses on their line, and idle routes faded (one PR)

- `TrackedBus` gains `offRouteMeters`, the distance from the GPS point to the route at the chosen spot. `BusTracker` already computes it.
- `TrackedBus.mapCoordinate(on:)`: within 60 m of the route, the bus is drawn on the line at `distanceAlong`, on the side of the street the tracker picked. Farther than 60 m, it's drawn where it really is, faded, because it's probably not in service.
- `MapScreen` draws markers at `mapCoordinate`. `GlidingMarker` is unchanged; it still slides between positions.
- The bus screen says "Off its route right now" for a bus more than 60 m off.
- A route with no bus running is drawn thin (3 pt) and at 25% opacity. A focused route (opened from a stop, a route, or a trip) still draws at full strength, even if it's idle.
- Tests: the snap distance; the snapped point lies on the line; a far-off bus keeps its GPS point.

## Part 2: shared streets side by side (one PR)

- A new pure model, `RouteLanes`, with no UI. It walks each route in 10 m steps. At each step it finds the other routes whose line passes within 12 m. The routes sharing that spot are sorted in a fixed order (A, B, C, E, F, G, W), so a route keeps the same lane all the way down a street instead of swapping. Each route moves sideways into its own lane: `(slot - (count - 1) / 2) × laneWidth`.
- Where the number of routes changes (one turns off), the shift eases in over about 30 m, so lines don't jump.
- A route that runs both ways on the same street only counts other routes, so it isn't split from itself.
- Lane width follows zoom: about 5 points on screen, converted to meters from the camera distance. Lanes are worked out once per zoom level (rounded to steps) and cached, so they're rebuilt when you finish zooming, not on every frame.
- The bold ride stretch on a trip uses the same lanes, so it sits exactly on its route.
- Tests: two fake routes sharing a stretch get equal, opposite shifts and none where they're apart; the order is stable; a route doubling back on itself doesn't shift; the shift eases in.

## Part 3: a time on every step of the trip (one PR)

Each step gets how long it takes and the clock time it ends, on the right like Apple Maps, updated every 2 seconds as Go runs:

```
✓  Walk to 715 Broadway                 done 11:49
🚌 Ride Route E · 6 stops · 9 min         12:01
🚶 Walk to 6 Peter Cooper Rd · 5 min      12:06
```

- A pure function, `TripSession.legTimes(now:me:)`, returns each step's minutes and end time. It's tested without the UI.
  - **Walk to the stop:** from where you are now to the stop. The bus line underneath says when it comes, using `busSecondsAway`.
  - **Ride:** before you board, it ends at bus arrival plus the planned ride. Once you're aboard, it uses the live `rideSecondsLeft`.
  - **Walk after:** the planned walk from the stop. Once you're off, it's from where you are to the destination.
  - **A finished step** shows "done" and the time it finished. `TripSession` records when each step ended.
- The trip screen before Go gets the same clock times on its three steps, so the plan and the live trip match.
- The final arrival time on the last step matches the lock screen card.
- Tests: the times add up across the legs; the ride switches to live time once aboard; a finished leg keeps its done time.
- Sonnet is enough.

## Shipping

- Part 1, then Part 3, then Part 2, each on its own branch and PR, with all tests passing.
- After all three are merged: build 5 to TestFlight, and a check on Chris's phone on Broadway near 715.

## Models

- Part 1 is small: Sonnet is enough.
- Part 2 is geometry: Fable or Opus.

## Not in scope

- Arrival times still count a bus that's off its route. Whether to drop it from arrival times is a separate question for a future change.
