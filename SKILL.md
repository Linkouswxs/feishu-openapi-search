---
name: feishu-openapi-search
description: Validate Feishu Open Platform documentation search on open.feishu.cn and extract top API results for troubleshooting and evidence collection. Use when users ask to search official Feishu API docs or verify that the site search box works.
---

# Feishu OpenAPI Search

## Overview

Use this skill to run repeatable, browser-based search on Feishu Open Platform docs and return structured results.
It is designed for API troubleshooting where conclusions must be grounded in official documentation links.

## When To Use

- User asks to search `open.feishu.cn` docs for a specific API topic.
- User asks to verify whether the Feishu Open Platform search box is usable.
- User needs top official links and snippets as evidence for an implementation decision.

## Prerequisites

- `npx` must be available.
- Network access to `https://open.feishu.cn`.
- The script uses `@playwright/cli` through `npx`.

## Quick Workflow

1) Open target doc page in a real browser session.
2) Locate the search textbox and input the query.
3) Trigger search and capture a fresh snapshot.
4) Extract top results from the snapshot and rank relevance.
5) Return Markdown table or JSON.

## Command

```powershell
powershell -ExecutionPolicy Bypass -File scripts/search_openapi.ps1 `
  -Query "飞书 邮件 API" `
  -TopN 10 `
  -OutputFormat markdown
```

Common options:
- `-Url`: entry page for docs (default is server-side API calling process page)
- `-Headed`: run with visible browser window
- `-TimeoutSec`: per Playwright CLI step timeout
- `-OutputFormat`: `markdown` or `json`
- `-OutputPath`: optional file path to persist the final output

## Output

- `markdown`: short conclusion + result table (`title`, `url`, `snippet`, `relevance`) + artifacts
- `json`: machine-readable payload for downstream scripts

## Troubleshooting

- If no results are returned, retry with `-Headed` and verify the search page finished loading.
- If selectors drift, check `references/selectors.md` and update extraction logic.
- If command times out, increase `-TimeoutSec`.

## Resources

- `scripts/search_openapi.ps1`: automation entrypoint for search and extraction.
- `references/selectors.md`: selector strategy and fallback matching.
- `references/troubleshooting.md`: known failure modes and quick fixes.
