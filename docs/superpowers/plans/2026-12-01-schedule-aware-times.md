# Schedule-aware arrival times

Dec 1, 2026. From Chris's ride: Bussin promised a Route F bus in a few minutes, but the bus sat at 715 Broadway until its scheduled 1:30 PM departure. Passio showed "Service starts at 1:30 PM".

## What we found

- **NYU runs the shuttles on a timetable.** Each route leaves its first stop at set times. Route F's Monday–Thursday sheet: 10:50, 11:55, 12:40, 1:30, 2:30… A bus that gets back to 715 Broadway early waits there for its next departure: the 12:40 trip got back at 1:14 and left again at 1:30.
- **Bussin ignores this.** Arrival times are distance ÷ the bus's speed, so a bus parked at 715 Broadway looks like it's about to leave.
- **Passio publishes the timetable.** `mapGetData.php?schedule=4&routeId=…&stopId=…` returns today's departure times from a stop (`timepoints.past` and `.next`, like "6:30 PM") and `mostEarly`, the first trip in seconds after midnight. Today's times match NYU's sheet exactly. It already accounts for weekdays, weekends, and holidays, since it's today's schedule.
  - Routes A, B, E, F, G: departures from 715 Broadway.
  - Route C: no departure times, only a first trip (7:30 AM). Route W: nothing on a weekday.
- Passio's own arrival endpoint (`eta=3`) also uses the schedule, but it returns driver names, so Bussin won't use it.

## The fix

1. **Fetch today's timetable** (`PassioAPI.scheduleData`) for each route at its first stop, on launch and again every hour and when the date changes. No personal data in it. If it fails, Bussin works as it does now.
2. **A pure `Timetable` model**: per route, today's departure times from its first stop, plus the first trip of the day.
3. **Hold buses at the first stop until their departure.** One shared function turns "this bus is X meters from that stop" into seconds, and it adds a wait whenever the bus passes the route's first stop:
   - It leaves at its next scheduled departure, or right away if it's running late (up to 15 minutes late counts as that departure).
   - Two buses waiting don't share a departure: they take them in the order they arrive.
   - After the last departure of the day, the bus doesn't go round again.
   - A bus sitting at the first stop (within about 80 m) is treated as waiting there.
4. **Use it everywhere a time is shown**: stop arrivals, upcoming buses, the bus's upcoming stops, trip planning (including arrive-by), and Go.
5. **Say so on screen**: when the next bus is waiting for a scheduled departure, the row says "Leaves 1:30 PM" with the minutes. With no bus out yet, a route says "First trip 7:30 AM" (Passio's "Service starts at").
6. The "may leave without you" note for a bus waiting at your stop gets its real departure time.

## A week of schedules (Chris, Dec 1)

"An easy way to see a bus schedule for the entire week."

- The same Passio request takes a date (`timelineIsActive=1&timelineDatetime=2026-12-04 12:00`), so any day can be loaded. Checked for this week: Route F has trips Monday–Thursday only (Friday and the weekend come back empty), Route W only Saturday and Sunday (10:30 AM to 11:00 PM), and Route B has a different Friday timetable (from 10:10 AM).
- **A Schedule screen**, opened from a "Schedules" row on Home and a "Weekly schedule" button on each route's screen:
  - Route letters across the top to switch routes, and the seven days of this week (today first, picked by default).
  - The day's departure times from the route's first stop, in a grid. Past times are dimmed and the next one stands out. A day with no trips says "No Route F service on Friday".
  - Above the times: "Leaves from 715 Broadway" and the first and last trip.
- Days load when you open them (one request per route per day) and are kept on the phone until the date changes, so it opens fast the second time and still shows when offline.
- Analytics: `schedule_viewed` with the route letter and day, nothing else.
- Tests: parsing a day with trips and an empty day, the week's day list starting today, and "next departure" highlighting.

## Tests

- Chris's case: a Route F bus back at 715 Broadway at 1:14, with a 1:30 departure, arrives at 3rd Ave & 14th St at about 1:36 (the sheet says 1:36), not 1:20.
- A late bus leaves right away. Two waiting buses take consecutive departures. After the last trip, no more arrivals. A route with no timetable (C) keeps today's math.
- Parsing the real schedule response (a recorded fixture).

## Not in scope

- Departure times from stops other than the first. Only the first stop has times in Passio's data, and buses run freely after leaving it.
- Holiday and service notices (that's the Phase 5 service-alerts item).

## Shipping

On its own branch and PR. Then TestFlight build 7, since build 6 is already with Apple.

Model: Fable or Opus (the engine).
