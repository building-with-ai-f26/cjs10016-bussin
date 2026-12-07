# Build 5: Deploy & Demo Video

Due **Monday, Dec 7 at noon, New York time**. Submit three links: the product page, the live app, and the video. Demo Day is Tuesday, Dec 8.

Bussin is an iPhone app, so a few of the assignment's points were written with web apps in mind. This plan says what each one means for Bussin, what's already done and checked, and the short list of things only Chris can do.

## What each point means for Bussin

| Assignment says | For Bussin | Status |
|---|---|---|
| Deploy to a cloud host, link it from the product page | The app ships through TestFlight's public link. The product page and the HTML prototype are on GitHub Pages. | Done. The page links both. This PR makes the links plainer at the top of the page. |
| Someone else completes the workflow unassisted, with PostHog tracking | A person who isn't Chris installs from the public link, plans a trip on their own, and the events show up in PostHog with `app_environment = release`. | **Chris.** Handout below. |
| Private keys in environment variables, none in browser code or Git history | Xcode's version of environment variables is the gitignored `ios/Secrets.xcconfig`, which feeds the build through `Config.xcconfig` and `project.yml`. | Done and checked (scan below). |
| Set an AI/API spending cap | Bussin calls no paid AI or API. The caps that can exist are on PostHog and on Chris's own AI accounts. | **Chris** sets them. Steps below. |
| Find build and runtime logs | GitHub Actions for the page, Xcode and App Store Connect for the app, TestFlight crash reports and PostHog for runtime. | Done. Map below. |
| Roll back a broken release in under two minutes | Page: revert the merge on `main`, Pages redeploys in about 41 seconds. App: expire the bad TestFlight build. | Page deploy time measured from 36 real runs. **Chris** decides whether to time a live drill. |
| Two-minute video on the product page | Chris records it. The page gets a video spot that stays hidden until the link is pasted in. | Script below. Spot added in this PR. |
| Finish the PRD and Build 5 log | PRD v5 and the Build 5 entry in `docs/index.html`. | Drafted in this PR, with `[Fill in: …]` placeholders for what only Chris knows. |

## Secrets check (Dec 7, 2 AM)

Scanned every commit on every branch of this repo (152 commits) and of `schwaigs-cj/bussin-data` (69 commits, PR 1 included), plus the current `docs/` site, for PostHog keys, OpenAI/Anthropic/OpenRouter keys, GitHub tokens, AWS and Google keys, private keys, Slack tokens, generic `api_key = "…"` assignments, and Chris's actual Apple team ID.

- **PostHog project key (`phc_…`)**: one value, in one file, `docs/index.html`. It is the same key the app uses. It's PostHog's public client key, built to sit in web pages: it can send events and can't read anything. Allowed.
- **`sk-…`**: one hit, the placeholder `sk-or-v1-replace-with-your-key` from the class starter's `.env.example` (since deleted), quoted in `SECURITY.md` and `build-map.html`. Not a key.
- **Apple team ID**: zero hits in any commit. `ios/Secrets.xcconfig` was never committed.
- **bussin-data**: no secrets. Its workflows use only the token GitHub hands every Action.
- No `.env`, `.p8`, `.p12`, or provisioning profile was ever committed.

No gitleaks or trufflehog on this Mac, so the scan was a pattern search with a short Python script. It printed file names and counts, never the values.

## Logs

| What | Where |
|---|---|
| Product page build | GitHub → Actions → "pages build and deployment", or `gh run list --workflow pages-build-deployment`. Last 36 successful runs: 35 s fastest, 41 s typical, 82 s slowest. |
| App build | Xcode's archive output (Report navigator, or the terminal when archiving with `xcodebuild`), then App Store Connect → TestFlight → the build, which shows Processing, then Ready to Submit, Waiting for Review, Approved. Apple also emails when processing finishes. |
| App crashes (runtime) | Xcode → Window → Organizer → Crashes, for TestFlight builds. App Store Connect → TestFlight → Crashes and Feedback, for crashes testers chose to send with a note or screenshot. |
| App behavior (runtime) | PostHog → Activity (live events) and the "Bussin metrics" dashboard. Filter `app_environment = release` to leave out Chris's own Xcode runs. |
| Ridership collector | The Actions tab of `schwaigs-cj/bussin-data`. |

## Rollback

**Product page (well under two minutes).** On GitHub, open the merged pull request that broke the page and press **Revert**. That opens a new pull request that undoes it. Merge that, and GitHub Pages redeploys in about 41 seconds. From the terminal it's the same thing: `git revert -m 1 <merge commit>` on `main`, then `git push`.

**App (about a minute for Chris; testers then reinstall).** App Store Connect → TestFlight → the bad build → **Expire Build**. Nobody can install it anymore, and TestFlight offers the newest build that's still active, which is the last good one. Apple doesn't swap an older build onto anyone's phone by itself, so a tester who already has the bad build reinstalls the older one from the TestFlight app. That's the honest limit of a native app: stopping the bad build is instant, and the swap needs the tester. The real fix is a new build, which waits on Apple's review (hours to a day).

**The drill, if Chris says yes.** Time a live revert on a harmless change: a one-line HTML comment merged to `main`, then reverted, with a stopwatch from "press Revert" to "the live page no longer has it". Both steps redeploy the live page, which is why it waits for Chris.

## Spending caps (Chris does these)

Bussin has no AI or paid API in it. Passio's feed and Apple Maps are free, GitHub Pages and Actions are free for public repos, and TestFlight is covered by the $99 Apple fee. Caps that can still matter:

1. **PostHog.** Settings → Billing. On the free plan with no card, PostHog stops counting past the free amount instead of charging. If a card is on file, set each product's billing limit to $0 (or a small number). Screenshot the page either way.
2. **Claude.** A flat subscription, so it can't run up a bill. If extra usage is turned on, set its monthly limit.
3. **OpenRouter, from the Week 1 setup.** If that account still exists, either set a credit limit on the key or delete the key. Screenshot it. This is the closest thing to the "AI/API cap" the assignment means.

## Handout for the outside tester

Send this to someone who has never seen Bussin, with an iPhone, during shuttle hours. Don't help them.

> Can you try my NYU shuttle app? It takes about five minutes.
> 1. On your iPhone, open https://testflight.apple.com/join/qpmdUSEM. Install TestFlight if it asks, then install Bussin.
> 2. Open Bussin and allow location.
> 3. Pick somewhere you'd actually go at NYU and find out whether to take a shuttle or walk.
> 4. Tell me one thing that confused you.

**What Chris checks in PostHog** (dashboard 2366469, filter `app_environment = release`): a new person with `app_opened`, then `search_opened`, then `trip_planned` or `no_good_option`, a few minutes apart. The funnel on the dashboard shows it. Screenshot the person's event list (it shows no places, by design) for the log.

## Video: two minutes

Record on the phone with Screen Recording (Control Center), and on the Mac with QuickTime for the PostHog and test shots. Record during shuttle hours so real buses are moving. Upload to YouTube as Unlisted, then paste the link into `VIDEO_URL` at the bottom of `docs/index.html`.

| Time | Shot | Say (about 280 words in all) |
|---|---|---|
| 0:00–0:20 | Passio GO open at a stop. | "NYU's shuttles are free, but the app NYU points you to, Passio GO, shows dots on a map and that's it. It won't tell you when the bus reaches your stop, or which shuttle goes where you're headed. So people guess, or they walk." |
| 0:20–0:35 | Open Bussin from the home screen. Nearest stop, buses moving. | "This is Bussin. It opens on the stop nearest you, with every shuttle live on the map and when each one gets here." |
| 0:35–0:50 | Tap a route at the stop, the upcoming buses expand. Open the route. | "Tap a route and you see every bus due in the next hour. Times follow NYU's own timetable, so a bus waiting at its first stop isn't promised early." |
| 0:50–1:15 | Search "palladium". Trip screen: shuttle vs walking, step times. | "Search a place, even by the name students use. Bussin compares each shuttle against walking with real Apple Maps walking times, and tells you which is faster and when each step ends." |
| 1:15–1:30 | Tap Go. Then the lock screen card. | "Tap Go and it follows the trip, then buzzes one stop before yours, even with the phone in your pocket." |
| 1:30–1:45 | PostHog "Bussin metrics", release filter, the funnel and the live events from this run. | "Every step sends an event to PostHog, never a place or an address. Here's the funnel from TestFlight riders, and the run I just did." |
| 1:45–2:00 | Xcode test run passing, then the Build 4 scorecard on the product page. | "145 automated tests cover the arrival math, the trip planner, and Go. A ten-search eval went from 32 to 40 out of 40. It's in public TestFlight now; the link is on the product page." |

If Go can't be shown (no bus nearby, or too far from the stop), cut 1:15–1:30 and give the time to the trip screen.

## What only Chris can do, in order

1. Run the outside tester (handout above) and screenshot their events in PostHog.
2. Set or check the caps (PostHog, Claude extra usage, OpenRouter) and screenshot them.
3. Say yes or no to the live rollback drill on the product page.
4. Record the video, upload it Unlisted, and send the link.
5. Fill the `[Fill in: …]` spots in `docs/index.html`: hours, the tester, user numbers, the NYU email.
6. Read the PR, then say "merge". Then submit on Icerynk: product page https://building-with-ai-f26.github.io/cjs10016-bussin/, live app https://testflight.apple.com/join/qpmdUSEM, and the video link.
7. Separately: submit build 8 for beta review and press Notify Testers once it's approved.
