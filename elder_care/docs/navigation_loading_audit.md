# Navigation and loading audit — 4 December 2026

## Navigation

Home, Records and Profile are lazy tabs inside one retained shell. Switching tabs does not recreate previously visited pages or repeat their initial fetches; Records search, filters and scroll position survive switching. Hidden tab animations are paused. Child routes share a nested navigator, so Back from Upload/Details returns to the existing page. Selecting a main tab from a child route closes that route. Care remains an explicit placeholder, not a new feature.

Both restored sessions and newly signed-in users enter the same shell. Logout/session loss clears the user-scoped profile cache and removes the entire shell, including hidden pages and child routes. Session generation changes on login/logout so even identical token fixtures cannot reuse an earlier user's profiles.

## Loading and responsiveness

- Patient profiles and reports start concurrently, replacing the previous serial request chain. Load failures are surfaced without waiting for the other read to finish.
- Recent patient profiles are retained in memory for 30 seconds and concurrent reads share one request. Manual refresh bypasses cached values; errors are not cached. No medical data is written to device storage by this cache.
- Records preserves already-loaded data during refresh and on refresh failure. Initial counts say Loading instead of showing false zero counts. Repeated refresh taps share the current operation.
- Leaving an unchanged/cancelled upload does not reload Records. Confirmed or uncertain saves invalidate the view through a repository revision, so returning reloads server records.
- Records uses a lazy list instead of constructing all 100 returned reports in a Column. Search text has an explicit controller so recycling the header does not erase the displayed query.
- The demo dashboard's artificial 500 ms wait was removed. Dashboard readings are still sample data. Other isolated mock flows retain simulation delays; they do not determine live API speed.
- Login/registration/OTP, profile reload/sign-out, upload/extraction, confirmation, draft editing and restore-session busy/retry protections remain in place. Extraction and uncertain confirmation are not automatically retried.

## Verification and limits

Regression tests cover parallel request start, no extra requests on tab revisits/cancel, retained search and page state, cache expiry/manual refresh/retry, logout/re-login isolation, successful save refresh, large-list lazy rendering, and existing auth/upload/review/loading flows.

This is a source and automated-test audit, not a physical-device frame-time or network benchmark. No percentage speed-up is claimed. AWS/OpenAI extraction latency is unchanged; its intermittent timeout still requires correlated server logs. The Records API still returns at most the latest 100 reports; pagination beyond that limit and a lighter list-response payload remain backend follow-ups.

For a phone performance check, run the app in profile mode rather than judging debug-mode animation speed. Test cold restore, Home/Records/Profile switches, a long list, pull-to-refresh, offline retry, successful upload/save and logout. Compare Flutter DevTools frame timings and request counts on the same device/network before and after.
