# Marketplace update compatibility

Scope: reported Zhiye update action appears ineffective. Do not change Moon core, AI routing, or saved cards. Package-only fix; existing plugin runtime stays byte-identical except version metadata.

Evidence before change:
- Live store list and detail both advertise 0.5.2, while GitHub latest is 0.5.3. This is catalog synchronization lag, separate from the bug below.
- Moon 0.8.10 native installer succeeds with both 0.5.1 and 0.5.2 ZIPs in an isolated device directory. Its real market downloader also downloads and installs 0.5.2 successfully.
- In the same process, Installed.scan reads 0.5.1 after the on-disk _meta.lua is 0.5.2. Both releases contain a 219-byte metadata file with a fixed 2020 ZIP time; Moon caches mtime+size.
- Existing Python archive adapter did not restore ZIP times, so old package tests missed this. It now reproduces native timestamps. The first new test used a UTC epoch instead of local ZIP wall time; root corrected the harness to os.time and retained both logs. Corrected test failed before the fix, as expected.

Frozen checks:
M1 New archive uses source commit UTC time (ZIP two-second granularity), with explicit SOURCE_DATE_EPOCH override for source archives; same source and epoch produce identical archive bytes.
M2 Real Moon scan/installer upgrade a same-length old metadata version with a 2020 mtime; current market version changes immediately without a process restart and update predicate becomes false.
M3 Old plugin backup retained, unrelated host and card bytes preserved; archive checksum rejection remains effective.
M4 All 329 preexisting cases preserved; one added package upgrade case, 330 total. No model effect claims.
M5 Native device sandbox repeats old-to-new install and market-version check. Then actual market UI may install the fixed package using a temporary in-memory entry if store index is still stale. Keep real source catalog/version delay explicit; do not claim index has synchronized.
M6 Clean all temporary patches/directories and compare actual cards; publish only reviewed candidate. Tag the fixed tested commit so source-time package digest remains unchanged by later documentation commits.

No paid AI calls. No upstream issue/PR submission is included in this task; keep any upstream recommendation local unless separately authorized.
