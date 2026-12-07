# PMC update — December 2026 (speed)

## Do these 3 steps, after clinic hours
1. **Every phone sent its entries** — open the app on each phone, wait until there is no grey/red bar.
2. **Database** — ALREADY DONE on 6 Dec 2026 (indexes added, no data changed). Nothing to do.
3. **Upload** `index.html`, `sw.js`, `version.json`, `migrations/003_speed.sql` and this file to the same
   GitHub folder as before (replace when asked). Vercel publishes in about 1 minute.
   Phones show "new version available" by themselves; or close the tab and open the site again.

## What was slow, and what changed
| Problem | Fix |
|---|---|
| Every letter typed / every tap rebuilt the whole Day book and the 60-day Log, even when they were not on screen (~2.6 s per tap on a normal phone with 25,000 entries) | Day book / Log are only built when their tab is open, and only the days that are opened. Now ~6–9 ms per tap |
| Time/date formatting created a new formatter thousands of times per tap | Formatters created once and results remembered |
| After every save, every 3 minutes and every time the app opened, the phone downloaded the **entire** entry history (grows every day) | Only new rows are downloaded (~7 KB), then checked against the server's stock for every medicine. Any difference (edit/delete/late offline entry from another phone) → full download automatically. Full download still every 15 min as a safety net |
| Database added up all entries without an index on every save and every stock read | `003_speed.sql` adds indexes |
| Google font blocked the first paint on slow Wi-Fi | Font loads in the background |
| Log rows never showed which phone made them | Fixed |
