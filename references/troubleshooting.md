# Troubleshooting

## `npx` not found

- Symptom: script fails before browser steps.
- Fix: install Node.js/npm, then verify `npx --version`.

## Timeout during open/snapshot/fill

- Symptom: `playwright-cli timed out`.
- Fixes:
  - Increase `-TimeoutSec` (for example, `120`).
  - Retry with `-Headed` to inspect interactive behavior.

## Search box not detected

- Symptom: `Failed to detect search textbox ref`.
- Fixes:
  - Run with `-Headed` and confirm page is fully loaded.
  - Update matching rules in `references/selectors.md` and script regex.

## No extracted results

- Symptom: search flow completes, but table has no items.
- Fixes:
  - Use more specific query keywords.
  - Confirm current page URL is `/search?...`.
  - Check snapshot for result links and adjust parser filters if page structure changed.

## Unexpected link quality

- Symptom: top rows include low-value docs.
- Fixes:
  - tighten token matching in `Get-Relevance`.
  - add extra URL filters in `Parse-ResultsFromSnapshot`.
