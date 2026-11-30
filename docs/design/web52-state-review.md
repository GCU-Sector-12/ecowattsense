<!-- WEB-52 review proposal for the dashboard team and Dariusz. -->
# Dashboard states review — WEB-52

Reviewed 30 November 2026 against dev `367c115fb84c5fddc72434a6fabf6f49d7551b90`.
Task: https://sector12.youtrack.cloud/issue/EWS_WEB-52

This is the findings and design-agreement stage. Source and automated behaviour were reviewed; the browser visual pass and screenshots remain outstanding. The proposals below require Dariusz's agreement before implementation. The existing style guide remains authoritative until then.

## Findings

| ID | Priority | Evidence | Proposed change |
| --- | --- | --- | --- |
| 52-01 | High | `DashboardPage.jsx:48` and `ComputersPage.jsx:66` return DataState before Header on initial load/error. The user menu and logout action disappear with it. | Keep the header and navigation mounted. Place loading/error feedback inside the affected content region. |
| 52-02 | High | `DashboardPage.jsx:39` uses Promise.all for summary, devices and settings. A single failed endpoint hides all three results. | Give summary, computer list and settings-dependent captions separate request boundaries. Display unavailable captions honestly if settings fail; do not substitute default thresholds as live settings. |
| 52-03 | High | `EnergyPage.jsx:78–122` uses a red alert, has no Retry action, and renders zero totals and “No data for this range” after a failed initial load. | Use a neutral error with Retry, retain the range control, and hide unreceived totals/chart/table values. A failed request must never look like a measured zero or a successful empty response. |
| 52-04 | Medium | `DataState.jsx:16–39` gives every error the same message, has no icon, and uses one generic skeleton for different layouts. | Add safe network/server messages and a neutral icon. Use page-shaped placeholders for cards, chart, donut, forms and rows. Keep readable loading labels; decorative skeletons stay hidden from assistive technology. |
| 52-05 | Medium | `ComputersPage.jsx` sends an empty device list and zero filtered matches to the same “No data” component. Existing tests explicitly expect this. | “No computers yet” for an empty response. “No computers match these filters” with Clear filters for search/state exclusions. Explain archived-only results with Show archived. Keep valid zero summaries visible. |
| 52-06 | Medium | `auth/unauthorized.js` clears the session and App redirects to Login. `LoginPage.jsx` has no session-expiry notice or pending-submit state. | Preserve the redirect and saved return route. Add “Your session ended. Sign in again.” only for expiry. Disable repeated submit and show “Signing in…” during login. |
| 52-07 | Medium | Login uses unchanged dark-green brand tokens for its title/tagline in both themes. Light-theme muted text is #79818E: calculated contrast is 3.93:1 on white and 3.72:1 on the page background. | Check Login in the browser in dark mode; use a theme-aware text token for the title/tagline. Select a darker light-theme muted token and verify all affected captions. Dark muted text is 6.26:1 on the configured card surface. |
| 52-08 | Medium | `historyView.js` loads devices and history together; `HistoryPage.jsx` replaces the content with DataState after a selected-day failure. The page header remains available. | Keep known device identity visible when history alone fails. Show the failed date beside Retry; never label retained reports with a new date. Keep empty history distinct from a missing device. |

Paths above are relative to `dashboard/src`. Contrast values are calculated from configured solid token colours, not measured browser screenshots.

## Page and theme coverage

| Page | Source review: light and dark | Existing behaviour to keep | Remaining browser checks |
| --- | --- | --- | --- |
| Login | Shared form and fixed brand tokens inspected | Neutral credential errors and required inputs | Dark title/tagline contrast; pending submit; expiry notice; keyboard focus |
| Dashboard | Header, card, chart, donut and table conditions inspected | Valid zero counts; refresh keeps old data | Header under loading/error; independently failed regions; responsive skeletons |
| Computers | Filters, edit modal, table and shared states inspected | Refresh pauses during editing; saved rows reconcile | Empty/filtered/archived cases; clear action; keyboard and mobile table |
| Computer details / History | Details, totals, reports, date and failure conditions inspected | Header stays; missing device differs from empty history; raw developer fields | Partial history failure; stale date labelling; dark modal and report scrolling |
| Energy Usage | Range, totals, chart and table conditions inspected | 7/30-day control; adaptive units; refresh status | Error without false zeros; neutral retry; range-shaped loading |
| Settings | Settings load/form and appearance controls inspected | Header/appearance stay on load failure; no background polling while editing | Form skeleton, blocked save/retry, dark validation contrast |

No row is signed off as visually checked. Run each page in both themes at desktop and mobile widths before the task is closed. Also smoke-test Connect and Not Found because shared tokens and feedback components affect them.

## Earlier findings already improved

- Dashboard and Computers use the current clock when their real-data providers are enabled. History uses the current clock in real-history mode; Settings does so in real-settings mode. Keep the deterministic sample clock for fixtures.
- The data providers end the session on 401. Existing integration tests verify Dashboard/Computers redirects and preservation of the return route. The short explanatory notice is still missing.
- Automatic refresh preserves the last successful data and reports refresh failure without replacing the page. Keep this behaviour.
- Settings and History already keep the header outside their content request state.

## State proposal

![Proposed light-theme states](web52-states-light.svg)
![Proposed dark-theme states](web52-states-dark.svg)

These are schematic proposals, not screenshots of implemented pages. They show six topics: isolated content errors, shaped loading, first-use empty, filtered empty, session expiry and Energy Usage failure. Use the same content order and actions in both themes.

### Proposed “Loading, error and empty states” style-guide section

After agreement, add the following rules to `docs/design/ui-style-guide.md`:

1. Page title, user menu and navigation stay available during content loading and failure.
2. Initial loading uses placeholders shaped like the expected content. Mark its region busy and provide a short accessible loading label.
3. Network failures say “Could not connect. Check your connection and try again.” Server failures say “The server could not load [region]. Try again.” Do not display raw server response bodies.
4. Use neutral text, surfaces, icons and default buttons for request feedback. Active, Idle and Unused colours keep their existing meaning.
5. Retry only the failed region. Keep valid content and selections. Do not clear active forms or repeat successful writes.
6. A 401 ends the session and opens Login with a short notice; it is not a retryable content error.
7. Empty data, filtered-out data, missing devices and valid zero measurements have different copy. Provide Clear filters or Show archived only when that action can reveal results.
8. A refresh failure keeps the previous result and its update time. A date/range change must never present old data as belonging to the new selection.
9. In both themes, verify text contrast, visible keyboard focus, screen-reader announcements and mobile wrapping.

## Implementation topics after agreement

1. Shared feedback and persistent page headers.
2. Independent Dashboard/History request regions and Energy failure/loading states.
3. Computer empty/filter/archived states.
4. Login pending/expiry feedback and theme contrast.

Use one PR per agreed topic, as requested by WEB-52. Each implementation PR should include light/dark screenshots and targeted regression tests. Do not expand this task into new dashboard features.

## Verification

- `npm ci`: exit 0.
- `npx vitest run`: 418 tests passed across 50 files; exit 0.
- `npm run build`: exit 0; existing large-chunk advisory.
- These establish the baseline; they do not prove the proposed states exist.
- Browser screenshots and visual interaction checks were not completed. No visual acceptance is claimed.

## Agreement checklist

- [ ] Dariusz agrees findings 52-01 through 52-08 and the state copy/layout.
- [ ] Complete the browser pass for every page in light and dark, including mobile.
- [ ] Add the agreed style-guide section.
- [ ] Implement, review and merge the agreed topic PRs with screenshots.
- [ ] Confirm each acceptance case before marking WEB-52 Done.
