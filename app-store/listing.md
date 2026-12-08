# App Store listing for Bussin

Everything App Store Connect asks for, ready to paste. Character counts are in brackets, with Apple's limit after the slash. "NYU" stays out of the name, subtitle, keywords and screenshots; the description names the routes once and says plainly that the app is independent.

## App Information

- **Name:** Bussin Transit [14/30]. "Bussin" was taken. The name under the icon is still "Bussin".
- **Subtitle:** Live campus shuttles & trips [28/30]
- **Primary category:** Navigation
- **Secondary category:** Travel
- **Content rights:** "Does your app contain, show, or access third-party content?" Yes. It shows shuttle positions and timetables from the Passio GO feed, which NYU publishes for riders. Have NYU's written OK ready to attach (see `nyu-permission-email.md`).
- **Age rating:** answer None or No to every question (no violence, mature themes, gambling, user-generated content, web browsing, messaging, or ads). It should come out 4+.

## Version 1.0.0

**Promotional text** [128/170], which can change any time without a new build:

> Arrival times now follow the posted timetable, so a bus waiting at the start of its route isn't shown as already on its way.

**Description** [see count at the bottom]:

> Bussin shows where every campus shuttle is right now and when the next one reaches your stop.
>
> It covers the free shuttles New York University runs in Manhattan and Brooklyn: Routes A, B, C, E, F, G and W. Bussin is an independent student project. It isn't made by NYU or affiliated with it.
>
> SEE EVERY BUS
> Buses move along their routes on the map, with fresh positions every few seconds. Each route has its own color, and where routes share a street they're drawn side by side, so you can tell them apart.
>
> KNOW WHEN IT COMES
> Tap a stop to see the next buses on every route that serves it. Times follow the posted timetable, so a bus waiting at its first stop counts as leaving when it's scheduled to, not right away. Weekly schedules show any route on any of the next seven days.
>
> RIDE OR WALK
> Search for a building, an address or a place. Bussin compares each running shuttle with walking, using real walking routes from Apple Maps, and tells you which gets you there first. When walking wins, it says so. You can also start from somewhere other than where you are, or pick a time you need to arrive by.
>
> GO
> Tap Go and Bussin follows the trip with you: walk to the stop, get on, ride, get off. A Live Activity on your Lock Screen shows the next step and wakes the screen when your stop is next.
>
> NO ACCOUNT, NO ADS
> There's nothing to sign up for. Your location is used on your phone to find nearby stops and time your walks, and it's never sent to the developer. Bussin uses location with the screen off only during a trip you started with Go.

**Keywords** [see count at the bottom]:

```
shuttle,bus,tracker,campus,university,college,transit,eta,arrival,schedule,stop,route,commute,walk
```

- **Support URL:** https://building-with-ai-f26.github.io/cjs10016-bussin/support.html
- **Marketing URL:** https://building-with-ai-f26.github.io/cjs10016-bussin/
- **Privacy Policy URL:** https://building-with-ai-f26.github.io/cjs10016-bussin/privacy.html
- **Copyright:** 2026 Chris Schwaiger
- **Screenshots:** the five files in `screenshots/`, in number order, under the 6.9" iPhone size. Apple scales them down for smaller iPhones. No iPad screenshots are needed, because Bussin is iPhone-only.
- **Build:** 1.0.0 (10)
- **Release:** "Manually release this version", so you choose the day it goes live.

## App Privacy

These answers match `docs/privacy.html` and the app's privacy manifest (`ios/Bussin/PrivacyInfo.xcprivacy`).

- **Do you or your third-party partners collect data from this app?** Yes.
- **Data types:** Usage Data → **Product Interaction** only.
  - Used for: **Analytics**
  - Linked to the user's identity: **No**
  - Used for tracking: **No**
- **Not collected:** location. Apple counts data as collected only when it leaves the phone for you or a partner. Bussin works out nearby stops and walk times on the phone, and place searches and walking routes go to Apple's own Maps service.
- **Before you answer, check one PostHog setting.** PostHog can guess a rough location from each event's IP address. In PostHog, open Project settings and turn on "Discard client IP data". With that on, the answer above is complete. If you'd rather keep IP data, add Location → **Coarse Location** (Analytics, not linked, not tracking).

## App Review Information

- **Sign-in required:** No.
- **Contact:** your name, phone, and supported.application@gmail.com.
- **Attachment:** NYU's written permission, once you have it.

**Notes** [see count at the bottom]:

> Bussin is a free, independent student app for the university shuttle buses at NYU in New York City (Routes A, B, C, E, F, G, W). It has no accounts, purchases or ads.
>
> Where the data comes from: live bus positions and timetables are read from the public Passio GO feed (passio3.com) that NYU publishes for its riders. The app only reads it. The attached email from NYU Transportation gives permission to use it. The app says throughout that it is not an official NYU app.
>
> Testing from outside New York: the buses run in Manhattan and Brooklyn, roughly 7 AM to midnight Eastern time on weekdays, with fewer routes on weekends. You can see everything without being nearby:
> 1. The map opens on the shuttle area. On Home, under All routes, tap a route to see its buses and stops, then tap a stop for live arrival times.
> 2. On Home, tap "Weekly schedules" to see any route's timetable for the next seven days.
> 3. Search "Washington Square Park", open the result, tap Change next to "From", and pick "715 Broadway". Bussin compares the shuttle with walking for that trip.
>
> Background location: during a trip, the rider can tap Go. Only then does Bussin keep using location with the screen off (UIBackgroundModes "location" with CLBackgroundActivitySession, so iOS shows the blue location pill), so it can update the Lock Screen Live Activity and alert the rider when their stop is next. Location stops when the trip ends, and a forgotten trip ends by itself (45 minutes without boarding, or 30 minutes after getting off). Go only appears when the rider is within 200 m of the trip's starting point, so it can't be tried from outside New York. At all other times, location is used only while the app is on screen. Location never leaves the device.
