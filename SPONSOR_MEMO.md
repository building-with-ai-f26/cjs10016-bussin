# Sponsor memo: continue Bussin

**From:** Chris Schwaiger · **Date:** Dec 10, 2026 · **App:** [Bussin](https://building-with-ai-f26.github.io/cjs10016-bussin/)

## Decision: continue

I'm continuing Bussin. The app already works: it's on a public TestFlight beta, 168 automated tests pass, and my search eval went from 32/40 to 40/40. What it lacks is permission and distribution, and both run through NYU. Harvard showed a school can drop Passio GO (it moved to Citymapper in July 2026), so the opening is real. My plan is to win NYU's backing, use rider data to prove the app earns its place, and then compete for more of what Passio sells.

## What I realistically need

None of this is AI. The hard parts are organizational.

1. **NYU's buy-in.** Students find shuttle apps through NYU, and NYU's guides point them to Passio GO. If NYU Transportation promotes Bussin, I get riders. With riders I can pitch NYU on paying for fleet tools and ridership reports. My collector has logged riders per bus every 15 minutes, plus every stop each bus passes, since Dec 2.
2. **Written permission to use the feed.** Bussin reads Passio's public data feed with no key or agreement. NYU or Passio could block it any day. A permission request to NYU Transportation is drafted but not sent.
3. **An answer on hardware.** Passio sells GPS units, driver tablets, and passenger counters along with the app. That hardware is its moat: Harvard was told a switch meant hardware changes that could only happen over the summer. Better trackers would make my arrival times more accurate and give me a moat of my own. That's a later step.
4. **Contract visibility.** Passio's standard term is 36 months, with a 60-month option ([Canby, 2022 quote](https://www.canbyoregon.gov/sites/default/files/fileattachments/ordinance/26297/ord_1581.pdf)). I need to know when NYU's term ends, whether NYU or the bus operator holds it, and what leaving would cost.
5. **A continuity plan.** I graduate in May 2027. NYU will want proof the app won't go unmaintained after that, through a handoff, a support contract, or a named successor.

## Costs

Bussin costs about $0 per rider. No AI model runs when someone uses the app. Arrival times and ride-or-walk advice come from plain math on the phone, and my eval scored that math, so there is no model to price.

| Item | Type | Cost |
| --- | --- | --- |
| Claude subscription (how I build) | Fixed | $200/month, my current plan |
| Apple Developer Program (TestFlight and App Store) | Fixed | $99/year |
| Product page (GitHub Pages) and data collector (GitHub Actions, public repo) | Fixed | $0 |
| Passio feed, Apple Maps search and walking routes | Variable | $0 |
| PostHog analytics | Variable | $0 within the free tier |

Later costs would be a paid PostHog or database plan once data grows, and onboard hardware. For scale, Passio quoted one city $699 per vehicle per year for its app alone, before hardware.

## Expertise and introductions I'd like help with

I can build the app. What I can't learn from code is why Passio wins contracts with a front end students dislike. My guess is hardware, long contracts, and relationships, but I want to hear it from the people who signed.

- **NYU Transportation and Mobility.** The person who manages the shuttle service and the Passio relationship. This one meeting covers feed permission, contract terms, and promotion.
- **Whoever at NYU signs or renews the Passio contract,** if that's procurement or the bus operator rather than Transportation.
- **Someone who has switched vendors.** A transit lead at a campus that left Passio, such as Harvard, to learn what it took and what they'd do differently.
- **An AVL hardware person,** to tell me what better trackers would cost per bus and how hard installs are.

Any introduction to the first name on this list would help most.
