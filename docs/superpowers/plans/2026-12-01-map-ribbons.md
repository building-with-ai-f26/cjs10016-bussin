# Map ribbons: shared streets drawn like the MTA map

Dec 1, 2026. Follows the side-by-side lanes from build 5, which looked like a hodgepodge on Chris's phone.

## What the MTA app does (from Chris's screenshot)

- Routes that share track run as one ribbon: strands touching, no gap, all on exactly the same path.
- One strand per color. 2 and 3 are both red, so they're one red strand; the station badges say which routes stop.
- Thin strands (about 3 points), smooth corners, strands stay parallel through a bend and never cross there.
- Lines you don't care about are gray (the help pages: favorites in color, "other lines in gray").

## Why build 5 looks wrong

1. Lanes 5 points apart with 4-point lines, so there are gaps, and at neighborhood zoom the outer lines land a block away.
2. Every route keeps its own Passio line. On shared streets they sit 1 to 4 m apart, sometimes up to 11 m, so "shared or not" flips every few samples and the lanes zigzag.
3. The side each lane sits on comes from a fixed compass reference. At half of all corners that flips which side of the street a route is on, so strands cross at the corner.
4. A route running both ways on one street can be two strands a few meters apart.
5. With no bus out at all, nothing fades.

## The fix

All in `RouteLanes` (pure, tested) and the route drawing in `MapScreen`.

1. **One path per street.** Routes are walked in letter order every 10 m. A sample within 15 m of a line already laid down, and running alongside it (within 30°), snaps onto that line. A route also snaps onto its own earlier pass, so both directions of a two-way street become one strand. Samples that snap nowhere lay down new line.
2. **Sides follow the street, not the compass.** Each piece of laid-down line keeps the direction of the route that laid it. Every route on that piece uses that one direction to decide left from right, so they all agree, and since it turns with the street, strands don't swap sides at corners.
3. **Ignore brief overlaps.** Two routes only form a ribbon if they share at least 60 m. A crossing or a corner they both clip stays one line. Gaps under 20 m inside a shared run are filled, so a ribbon doesn't blink apart.
4. **Touching strands.** Lane width equals line width: 3 points zoomed in, 2 points zoomed out. Shifts are eased over about 30 m, so ribbons widen smoothly where a route joins and bends come out rounded.
5. **Gray the rest.** With a stop, route, or trip open, other routes go gray and thin. A route with no bus out is gray. With no bus out anywhere, every route keeps its color, faded.

## Tests

The existing RouteLanes tests still hold. New ones:
- Two routes 4 m apart on one street end up exactly parallel, one lane apart.
- A 40 m overlap doesn't split; 200 m does.
- Two routes turning the same corner stay on the same sides before and after it (no crossing).
- A route going up and back down a street with another route makes two strands, not three.

Then simulator screenshots at three zooms, compared against build 5 and the MTA screenshot.

## Not in scope

- Stops as MTA-style dots with route badges (a separate small PR, Sonnet).
- Merging same-colored routes into one strand: all seven Bussin routes have their own color.

Model: Fable or Opus (geometry).
