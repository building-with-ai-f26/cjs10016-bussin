# Arrive by tomorrow morning

Dec 1, 2026. Chris: "you can't select the next morning as an arrive by date… now that we have the shuttle schedule, we should be able to see departure and arrival times for the following morning so people can plan their trips the night before."

## Today

- The trip screen's Arrive by picker only goes from 5 minutes to 2 hours ahead (`TripView`), and `TripPlanner.arriveByPlan` only looks 75 minutes out (`arriveByHorizon`). Past that it needs live buses, and there aren't any for tomorrow.
- Since PR 28 Bussin has the timetable: when each trip leaves its route's first stop, for any day (`DaySchedule`, `ShuttleStore.loadDay`).
- What Passio doesn't publish is when a trip reaches each later stop. NYU's sheets do, and they show the buses averaging about 2.6 m/s including stops: Route F's 5.1 km loop takes 34 minutes, and Route C's 2.8 km takes 17. That pace, times the distance along the route, gives a stop time within a couple of minutes.

## The change

1. **Pick any time through tomorrow night.** The picker gets a date as well as a time, from 5 minutes ahead to the end of tomorrow.
2. **Within the next hour, nothing changes.** Live buses plus the timetable, as now.
3. **Further ahead, plan from the timetable.** For each route running that day:
   - Each trip leaves the first stop at its scheduled time and reaches a stop `distance ÷ 2.6 m/s` later.
   - For each pair of stops within walking limits (the same limits as today), take the latest trip that gets you off the bus and walking in by the deadline.
   - Leave home in time to be at the stop 30 seconds before the bus (the same buffer as today).
   - Compare with walking, exactly like today's Arrive by: the shuttle wins only if it lets you leave later, or walking can't make it.
4. **Show it as a schedule, not live.** The trip screen says "From NYU's timetable" and lists clock times with "about": leave at 8:05 AM, the bus leaves 715 Broadway at 8:12 AM, get off about 8:25 AM, arrive about 8:31 AM. The day is spelled out ("Tomorrow, Wednesday") when it isn't today.
5. **Go appears when it's time,** as now: within 5 minutes of leaving, when the live planner takes over again.
6. **No trips that day** (Route F on a Friday, everything over Thanksgiving): those routes simply aren't offered, and if none run the answer says "No shuttles run then" and suggests walking.
7. Analytics: `trip_planned` gets `planned_ahead` (true when more than an hour out). Never the place.

## Learning real stop times (Chris: "use historical data or start collecting data")

- **What `bussin-data` has today isn't enough.** Its workflow asks for a run every 15 minutes, but GitHub only actually runs it about 3 times a day (Nov 18: 03:53, 12:45, 21:09 UTC; 14 rows). That's too sparse to time stops, and it also thins out the ridership evidence for NYU.
- **Fix the collector** (in `bussin-data`, its own PR):
  - One run polls Passio every 30 seconds for up to 5 h 50 min, and the workflow starts a new run every few hours, so there's always one going. Only one runs at a time. The repo is public, so Actions minutes are free.
  - Instead of raw positions, it logs a row each time a bus reaches a stop: time, route, bus, stop, riders aboard. That's roughly 2,000 small rows a day (about 200 KB), and it gives boardings by stop, which is better evidence for the NYU pitch.
- **Turn it into stop times.** Match each logged stop arrival to the trip it belongs to (the latest scheduled departure from the first stop before it), then take the median minutes after departure, per route, per stop, and per time of day (morning, midday, evening). The result is published as one small `stop-times.json` file, refreshed weekly.
- **Bussin uses it when it's there.** The app downloads `stop-times.json` and uses the learned minutes for each stop. For any stop without enough data (fewer than 10 arrivals), it falls back to the 2.6 m/s timetable pace. So build 8 works on day one and gets more accurate as data comes in.

## Tests

- Route F at 2.6 m/s against NYU's sheet: 3rd Ave & 14th St about 6 minutes after leaving 715 Broadway (the sheet says 6).
- Arrive by 9:00 AM tomorrow picks the latest trip that still makes it, and the leave time is right.
- A route with no service that day isn't offered; the day after a Friday deadline isn't confused with today.
- A deadline within the next hour still uses live buses.

## Not in scope

- Arrival times copied from NYU's sheets: they'd go stale, and the pace estimate is within a couple of minutes.
- More than two days out: the Schedule screen already shows the week.

Model: Fable or Opus (the planner).
