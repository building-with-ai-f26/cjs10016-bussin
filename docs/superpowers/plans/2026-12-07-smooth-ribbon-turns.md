# Smooth turns for the map ribbons

Dec 7, 2026. Follows the map ribbons (Dec 1, `2026-12-01-map-ribbons.md`). Chris's phone screenshots from 1:53 AM show the ribbons still kink at corners around Astor Place and take a hard Z where Lafayette meets Canal St.

## What's wrong

I drew the real routes offline with today's `RouteLanes` code and got the same picture as the phone. Four causes:

1. **The sideways shift is an arrow, and the arrow gets averaged.** Each 10 m sample moves sideways by an arrow pointing off the street. To ease a ribbon in, the code averages those arrows over 30 m. At a corner, arrows pointing two different ways average to a shorter, slanted arrow. So the strands squeeze together at every corner, and points get pushed forward or back along the street. On the outside of a turn that makes the overshoot; on the inside it makes little backward steps.
2. **The shared path itself is never rounded.** It's a line through samples 10 m apart, so a street corner stays a hard point. Strands offset from a hard point can't come out round.
3. **Nothing stops a strand folding over itself** on the inside of a sharp turn.
4. **Lane changes jump.** Where a route joins or leaves, the others move half a lane, and with the arrow averaging that shows up as a bulge or a pinch.

## The fix

All in `RouteLanes`. `MapScreen` only gets a debug launch option, `-mapAt lat,lon,span`, added while checking: pinch gestures in the simulator wouldn't repeat reliably, and before and after screenshots need the exact same spot. The screenshots are in `2026-12-07-smooth-ribbon-turns/`.

1. **Round the shared path first.** Every route's path along the shared line gets a moving average, run twice. Routes on the same street get the same rounded path, so their strands stay parallel. How round depends on the widest ribbon (±10 m of averaging per 10 m of ribbon half-width), so even the inside strand of the seven-strand ribbon on Lafayette has room to turn. At street zoom that's a corner radius of about 18 m.
2. **Lanes become a distance, not an arrow.** Each sample stores "this far left of the way I'm going". That number is eased over 30 m (twice, so it starts and ends gently), then applied straight out from the rounded path. The gap between strands stays one lane all the way through a bend.
3. **Cut folds.** If a strand on the inside of a sharp turn crosses itself, the loop is cut at the crossing. Samples stay one per 10 m, so bus markers stay in step.
4. **Bus markers keep working the same way.** `point(onRoute:fraction:)` still reads the stored samples, which are now exactly the drawn points, so a bus sits on its strand. It's still constant time.

Offline numbers on the real routes at street zoom (5.9 m lanes): the sharpest bend between two points drops from 83–180° to 23–38° per route. Points turning more than 60° drop from 4–15 per route to none, except Route G (below). Strands crossing themselves: from 8 to none.

## Tests (`RouteLanesTests`)

- Two routes turning a 90° corner stay one lane apart the whole way round (within 10%).
- A strand through a 90° corner never turns more than 45° between points and never crosses itself.
- Three strands through a sharp turn (about 120°): no strand crosses itself.
- The real routes at three zooms: no strand crosses itself, and outside Route G no point turns more than 60°.
- The existing tests still pass. "A route alone is not moved" becomes "stays exactly on its street", since lines now come back as a sample every 10 m instead of the raw points.

Then the full suite, and before and after screenshots in the iPhone 17 simulator at Astor Place and Canal St, with `-demoBus YES` to check a bus stays on its strand.

## What this won't fix

- **Strands crossing where routes split.** On E 8th St, A and B sit north of C and F, then turn south across them at 4th Ave. Lanes go in letter order everywhere, so a route that turns right can sit on the left. Fixing that means choosing a lane order that avoids crossings, which is its own project.
- **Route G near Lafayette & E 4th.** Passio's line for G starts by running down Lafayette and back up before its loop. Its strand has a short gap there either way.
- **Gray routes keep their hard corners.** They're drawn from the raw line, not from `RouteLanes`. Easy to change later.

Model: Fable or Opus (geometry).
