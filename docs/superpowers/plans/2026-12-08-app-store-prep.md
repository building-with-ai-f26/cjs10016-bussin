# App Store prep (Dec 8)

**Goal:** get Bussin ready to submit to the App Store. Submitting is Chris's step in App Store Connect.

**The risk:** full App Store review is stricter than TestFlight's beta review. Apple's guidelines say an app showing another service's content has to be allowed to use it (5.2.2), and an app can't use someone's trademark without permission (5.2.1). That means the Passio feed and the NYU name. A written OK from NYU Transportation, attached to the review notes, is the strongest answer.

**Plan (Chris approved Dec 8):**

1. **NYU email.** A draft for Chris to send today. Submit once NYU replies. If there's no reply within a week, submit anyway with the careful wording below, and expect a possible rejection.
2. **Store listing** in `app-store/listing.md`, ready to paste: name, subtitle, promotional text, description, keywords, category (Navigation), URLs, age rating answers, and App Privacy answers that match `docs/privacy.html`. "NYU" stays out of the name, subtitle, and screenshots. It appears in the description only to say which shuttles the app covers, next to an "independent, not affiliated with NYU" line.
3. **Review notes** in the same file. Reviewers aren't in New York, so the notes show how to see the app work from anywhere. They also cover Go's background location, and where the data comes from.
4. **Support page**, `docs/support.html`: the feedback email and short answers to common questions. Apple requires a support URL.
5. **Screenshots** at 6.9" (iPhone 18 Pro Max simulator, 1320 × 2868), taken while buses run: the live map, a stop, ride or walk, a schedule, and Go. Plain screenshots, no captions. They go in `app-store/screenshots/`.
6. **Build 10.** `CURRENT_PROJECT_VERSION` 10 for both targets, tests, archive, upload. Build 10 adds the Dark switch fix from PR 42. This is the build to submit, and it also goes to TestFlight testers with a "What to Test" note.

**Not in this PR:** captioned marketing screenshots, an App Preview video, and renaming the app.
