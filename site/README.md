# Website files for hetkaptah.com

Upload the contents of this folder to your Hetzner VPS so that the files are
served under the app section of the website:

    https://hetkaptah.com/apps/scroll-switch/

Files:

- `version.json` — the tiny update manifest that the app's
  "Check for Updates…" reads. Whenever you publish a new release, edit
  `version` and `download_url` (and `release_notes`), then upload it again.
  The app ignores cached copies, so no special cache headers are needed.
- `support.html` — the page the app's "Support Scroll Switch…" menu item
  opens. Replace the YOUR_NAME placeholders with your own donation accounts
  (Buy Me a Coffee, Ko-fi, PayPal, ...), then upload. Keeping donation links
  on your own site means you can switch platforms any time without
  rebuilding the app.

Suggested server path (typical nginx or Apache docroot):

    <docroot>/apps/scroll-switch/version.json

Requirements:

- Served over HTTPS, returning HTTP 200 for a plain GET.
- A future landing page (`index.html`) for the app goes in this same folder.
