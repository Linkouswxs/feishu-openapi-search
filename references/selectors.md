# Selector Notes

This skill uses Playwright CLI snapshots and ref IDs, then applies fallback matching.

## Primary target

- Search textbox with placeholder:
  - `你可以输入文档关键词、开发问题、Log ID、错误码`

Preferred extraction rule:

1. Find the first `textbox [ref=eX]` near the placeholder line.
2. If not found, fallback to the first visible `textbox [ref=eX]`.

## Result candidates

- Parse snapshot lines that look like:
  - `- link "..." [ref=eX]`
  - followed by `- /url: ...`
- Keep only links under:
  - `https://open.feishu.cn/document/...`
- Exclude obvious navigation links:
  - `/document`
  - `/document?lang=...`

## Why snapshot parsing

- It avoids brittle CSS selectors between minor UI changes.
- It keeps behavior close to how `playwright-cli` already exposes the page state.
