# Landing site

The page at <https://legacyprinters.moore.nyc/>: one HTML page that says what the relay does and sends people to
the repository and the wiki, plus the files search engines and AI assistants look for.

## Rules

- **Static assets only.** `wrangler.jsonc` has no `main`, so there is no Worker script and no Worker invocations:
  Cloudflare serves the files in `public/` directly. Do not add a script, bindings or anything that needs a paid
  feature.
- **No changes to the zone.** The site adds one host name. Leave the zone's bot, security and cache settings
  alone; other sites share them.
- **Only what the repository already says.** The copy comes from the README and the wiki. Use the status words
  (Tested, Expected, Experimental) exactly as [CONTRIBUTING](../CONTRIBUTING.md) defines them, write
  "AirPrint-compatible", and keep the non-affiliation notice.
- **No version numbers.** Link to the latest release instead, so a release never makes the site stale.
- **No e-mail addresses, no inline styles, no JavaScript, nothing loaded from other origins.** The
  Content-Security-Policy in `public/_headers` enforces most of this. The one exception is the visit counter
  described under [Analytics](#analytics): Cloudflare adds that script, not this folder.
- **The page has a Markdown twin.** When you change `public/index.html`, change `public/index.md` and, if the facts
  changed, `public/llms.txt` in the same commit.
- Commits that touch only `site/` use `docs:` or `chore:`. release-please ignores this folder either way.

## Files

| File | Purpose |
| --- | --- |
| `wrangler.jsonc` | Worker name, the asset folder and the custom domain. No `workers.dev` address. |
| `public/index.html`, `public/styles.css` | The page. System fonts, light and dark, no script of its own. |
| `public/index.md` | The same content as Markdown, for agents. Linked from the page head and from `llms.txt`. |
| `public/llms.txt` | Summary and link index for AI assistants ([llmstxt.org](https://llmstxt.org/) format). Links go to the Markdown sources on `raw.githubusercontent.com`, so the wiki stays the single source. |
| `public/robots.txt` | Allows everything, states the content signals, names the sitemap. |
| `public/sitemap.xml` | The one page. |
| `public/_headers` | Security headers (the Content-Security-Policy lets in one outside script, the analytics beacon), content types for `.md` and `.txt`, and `noindex` on `workers.dev` hosts only. |
| `public/.assetsignore` | Files Wrangler must not upload from this folder, such as Finder's `.DS_Store`. |
| `public/404.html` | Served with status 404 for any other path. |
| `public/favicon.svg`, `public/og.png` | Icon, and the social card (a copy of `assets/social-preview.png`). |

## Check

```sh
make site-check
```

`scripts/site-check.sh` needs no network, only `bash`, `git` and the usual text tools (`python3`, if present, also
checks that the structured data parses). `make lint` and CI run it. It fails when:

- a link points at a wiki page or repository file that does not exist (it does not resolve `#anchors` on wiki pages);
- the quick-start commands are not exactly the README's;
- an `X.Y.Z` version number, an e-mail address in the HTML, an inline style or a script appears;
- the page claims official support, or drops "AirPrint-compatible" or the non-affiliation notice;
- `wrangler.jsonc` gains a `main` or `build` entry, or a second Wrangler configuration file appears;
- the Content-Security-Policy in `_headers` is not the one pinned in the script;
- a `noindex` or a `Disallow: /` would hide the production host from search engines.

It catches honest mistakes; it is no substitute for reading the page after a change.

## Preview on your machine

```sh
make site-preview      # needs Node.js; serves http://localhost:8788 with the real headers and 404 page
```

Nothing is uploaded. This is the only target in the repository that needs Node.js.

There is no preview on Cloudflare. The local preview serves the same files with the same headers; only the two
scripts Cloudflare adds on the real host (see [Analytics](#analytics)) are missing. Do not use `wrangler preview`
for this site: it has not been shown to keep the deployment free of a Worker script.

## Analytics

Visits are counted with [Cloudflare Web Analytics](https://developers.cloudflare.com/web-analytics/), which by
Cloudflare's description uses no cookies. Nothing in this folder loads it. The zone has Web Analytics on automatic
setup, so Cloudflare adds its beacon script to the page at the edge, for requests that ask for HTML
(`Accept: text/html`, as a browser sends). The beacon loads from `static.cloudflareinsights.com` and reports to
`/cdn-cgi/rum` on the site's own host. The numbers are in the Cloudflare dashboard under Web Analytics, filtered
by host name.

The site's part is the Content-Security-Policy in `public/_headers`: `script-src` allows
`https://static.cloudflareinsights.com` and `connect-src` allows `https://cloudflareinsights.com`, the two entries
[Cloudflare documents](https://developers.cloudflare.com/fundamentals/reference/policies-compliances/content-security-policies/)
for this. `scripts/site-check.sh` pins the policy, so that nobody widens it, or drops those entries and loses the
counts without noticing.

The zone's bot detection also adds a script, an inline one, and the policy blocks it: the browser console shows
one "Executing inline script violates … Content Security Policy" error on every page load. That is expected and
the page works. Do not add `'unsafe-inline'` to make it go away.

A copy of the site on another zone is counted only if that zone turns Web Analytics on.

## Deploy

Deploying is a maintainer task: `wrangler.jsonc` names the custom domain, so a deploy publishes straight to
<https://legacyprinters.moore.nyc/> from the maintainer's Cloudflare account. (The first deploy also created the
DNS record and the certificate for the host name. Nothing else in the zone changed.)

1. Run `make site-check`, then deploy:

   ```sh
   cd site
   npx wrangler@4 deploy
   ```

2. Check from outside, with a browser-like client and with plain and crawler user agents:

   ```sh
   H=https://legacyprinters.moore.nyc
   for ua in "Mozilla/5.0" "curl/8" "GPTBot" "ClaudeBot" "PerplexityBot" "Googlebot"; do
     for f in / /index.md /llms.txt /robots.txt /sitemap.xml; do
       curl -s -o /dev/null -A "$ua" -w "%{http_code}  $ua  $f\n" "$H$f"
     done
   done
   curl -s "$H/robots.txt" | diff - public/robots.txt && echo "robots.txt served as written"
   curl -sI "$H/" | grep -i x-robots-tag || echo "no X-Robots-Tag (correct)"
   curl -s -H "Accept: text/html" "$H/" | grep -c static.cloudflareinsights.com   # 1: the beacon is added
   ```

   A 403 for a plain or crawler user agent comes from the zone's bot settings, not from this site. Note which
   clients are affected rather than changing the zone; the links in `llms.txt` point at GitHub, which those
   settings do not touch.

3. Open the page in a browser with the developer tools open. The network panel shows `beacon.min.js` loading and
   a `POST` to `/cdn-cgi/rum` answered with 204; the console shows only the one expected error described under
   [Analytics](#analytics).

The page links to the repository, its releases and the wiki. Those links work once the first release is out and
the wiki is published (release gate, steps 3 and 6); run step 2 again after that.

## Later changes

Edit the files, run `make site-check` and `make site-preview`, commit, then `npx wrangler@4 deploy` from
`site/`. The page describes the project, not a release, so most releases need no change here. Update it when a
status word changes, a platform is added, or the quick-start commands change (the check fails until the page and
the README agree).
