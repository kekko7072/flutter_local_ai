---
name: marketing-material
description: Use whenever creating, editing, or saving ANY marketing material for this package — blog posts, dev.to/Medium articles, social media posts (X/Twitter, LinkedIn, Reddit, Bluesky), Product Hunt or launch content, announcements, press releases, newsletters, ad copy, taglines, landing page copy, video scripts, promotional screenshots or GIFs, or marketing strategy documents. Also use when marketing files are found outside the marketing/ folder.
---

# Marketing Material Placement

All marketing material MUST live under the `marketing/` folder at the repository root. Never save marketing content anywhere else (not in the repo root, not in `docs/`, not in the example app, not in scratch locations inside the repo).

## Folder conventions

- `marketing/posts/` — social media posts (X/Twitter, LinkedIn, Reddit, Bluesky, etc.)
  - Post assets (images, screenshots) go in `marketing/posts/assets/<YYYY-MM-DD-slug>/`
- `marketing/devto/` — dev.to and other long-form articles
  - Article screenshots go in `marketing/devto/screenshots/`
- `marketing/<topic>.md` — strategy and planning docs (e.g. `product-hunt-strategy.md`)
- New channels get their own subfolder (e.g. `marketing/product-hunt/`, `marketing/newsletter/`), mirroring the pattern above: content at the subfolder root, images in an `assets/` or `screenshots/` subfolder.

## Rules

1. Before writing a marketing file, decide its correct path under `marketing/` using the conventions above. If no existing subfolder fits, create a new one — do not default to the repo root.
2. If you find marketing material outside `marketing/` (e.g. a launch post in the repo root), move it into the right subfolder with `git mv` (or plain `mv` if untracked) and fix any references to its old path.
3. Do NOT treat package documentation as marketing: `README.md`, `CHANGELOG.md`, API doc comments, and `example/` code stay where they are — they are part of the pub.dev package, not marketing material.
4. Promotional images/GIFs referenced by `README.md` (like `logo.png`, `video.gif`) must stay at their referenced paths — pub.dev renders them from there. Everything else visual that exists only for promotion goes under `marketing/`.
