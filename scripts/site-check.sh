#!/usr/bin/env bash
# Checks the landing site under site/ against the repository it describes. It needs no network:
# links to this repository (wiki pages, files, raw files) are resolved against the checkout, so a
# link to a page that does not exist fails here, before anything is deployed.
#
#   scripts/site-check.sh        # or: make site-check
#
# What it checks:
#   - the files the site must serve exist, and site/wrangler.jsonc stays "static assets only"
#   - every http(s) link in the HTML, Markdown and llms.txt resolves (site files, wiki pages, repo
#     files); wiki #anchors and issue-template names are not resolved
#   - the quick-start commands are the README's: the same lines, no more and no fewer
#   - wording rules: "AirPrint-compatible", the non-affiliation notice, no claims of official
#     support, no X.Y.Z version numbers (releases must not make the site stale), no e-mail
#     addresses in the HTML
#   - no noindex and no "Disallow: /" for the production host
#   - the Content-Security-Policy is the pinned one: nothing from other origins except Cloudflare
#     Web Analytics' beacon, which Cloudflare adds to the page at the edge
# It guards against honest mistakes, not against someone trying to get around it.
# SPDX-License-Identifier: MIT
set -euo pipefail

cd "$(git rev-parse --show-toplevel)"

SITE=site/public
HOST=legacyprinters.moore.nyc
REPO=jmoore2333/legacy-printer-airprint-relay

status=0
fail() {
  printf 'site-check: %s\n' "$1" >&2
  status=1
}

# --- 1. Required files -------------------------------------------------------------------------
for f in index.html index.md llms.txt robots.txt sitemap.xml 404.html _headers .assetsignore styles.css favicon.svg \
  og.png; do
  [ -f "$SITE/$f" ] || fail "missing $SITE/$f"
done
[ -f site/wrangler.jsonc ] || fail "missing site/wrangler.jsonc"
if [ "$status" -ne 0 ]; then
  exit 1 # nothing else can be checked without the files
fi

# The site is static assets only: no Worker script (so no Worker invocations), no build step, no
# account id, and one configuration file (Wrangler would read a wrangler.json or wrangler.toml).
if grep -qE '"main"[[:space:]]*:' site/wrangler.jsonc; then
  fail "site/wrangler.jsonc sets \"main\": the site must stay static assets only (no Worker script)"
fi
if grep -qE '"build"[[:space:]]*:' site/wrangler.jsonc; then
  fail "site/wrangler.jsonc sets \"build\": the site has no build step"
fi
for other in site/wrangler.json site/wrangler.toml; do
  if [ -e "$other" ]; then
    fail "$other exists: site/wrangler.jsonc must be the only Wrangler configuration"
  fi
done
# Wrangler uploads every file in the folder; Finder's .DS_Store must not go out with the site.
grep -qxF '.DS_Store' "$SITE/.assetsignore" || fail "$SITE/.assetsignore must list .DS_Store"
if grep -qE '"account_id"[[:space:]]*:' site/wrangler.jsonc; then
  fail "site/wrangler.jsonc contains an account_id: keep it out of the repository"
fi
grep -qE '"directory"[[:space:]]*:[[:space:]]*"\./public"' site/wrangler.jsonc ||
  fail "site/wrangler.jsonc: assets.directory must be ./public"

# --- 2. Links ----------------------------------------------------------------------------------
html_files=("$SITE/index.html" "$SITE/404.html")
text_files=("$SITE/index.md" "$SITE/llms.txt")

site_file_exists() { # site_file_exists /path  (root-relative path on the site)
  local p=${1%%#*}
  p=${p%%\?*}
  [ "$p" = "/" ] && p=/index.html
  [ -f "$SITE$p" ] || { [ -d "$SITE$p" ] && [ -f "$SITE$p/index.html" ]; }
}

check_url() { # check_url FILE URL
  local file=$1 url=$2 rest page path
  case "$url" in
    "#"*)
      grep -qE "id=\"${url#\#}\"" "$file" || fail "$file: no element with id \"${url#\#}\""
      ;;
    /*)
      site_file_exists "$url" || fail "$file: $url does not exist under $SITE"
      ;;
    "https://$HOST" | "https://$HOST/"*)
      rest=${url#"https://$HOST"}
      site_file_exists "${rest:-/}" || fail "$file: $url does not exist under $SITE"
      ;;
    "https://github.com/$REPO/wiki" | "https://github.com/$REPO/wiki/")
      [ -f docs/wiki/Home.md ] || fail "$file: wiki start page missing"
      ;;
    "https://github.com/$REPO/wiki/"*)
      page=${url#"https://github.com/$REPO/wiki/"}
      page=${page%%#*}
      [ -f "docs/wiki/$page.md" ] || fail "$file: wiki page '$page' does not exist (docs/wiki/$page.md)"
      ;;
    "https://github.com/$REPO/blob/main/"* | "https://github.com/$REPO/tree/main/"*)
      path=${url#"https://github.com/$REPO/"}
      path=${path#*/main/}
      path=${path%%#*}
      [ -e "$path" ] || fail "$file: $url points at '$path', which is not in the repository"
      ;;
    "https://raw.githubusercontent.com/$REPO/main/"*)
      path=${url#"https://raw.githubusercontent.com/$REPO/main/"}
      [ -f "$path" ] || fail "$file: $url points at '$path', which is not in the repository"
      ;;
    "https://github.com/$REPO" | "https://github.com/$REPO.git" | \
      "https://github.com/$REPO/issues" | "https://github.com/$REPO/issues/new"* | \
      "https://github.com/$REPO/releases" | "https://github.com/$REPO/releases/latest" | \
      "https://github.com/$REPO/discussions" | "https://github.com/$REPO/security"* | \
      "https://github.com/$REPO/pkgs/container/legacy-printer-airprint-relay")
      ;; # pages GitHub generates (issues, releases, the package); nothing to resolve locally
    "https://github.com/$REPO"* | "https://raw.githubusercontent.com/$REPO"*)
      fail "$file: unrecognised link into this repository: $url"
      ;;
    https://llmstxt.org/* | https://contentsignals.org/* | https://schema.org*)
      ;; # the few external references the site makes
    http://* | https://*)
      fail "$file: external link not on the allow-list in scripts/site-check.sh: $url"
      ;;
    mailto:* | *@*)
      fail "$file: e-mail link: $url"
      ;;
    *)
      fail "$file: relative link '$url' (use a root-relative /path)"
      ;;
  esac
}

for f in "${html_files[@]}"; do
  while IFS= read -r url; do
    [ -n "$url" ] && check_url "$f" "$url"
  done < <(grep -oE '(href|src)="[^"]*"' "$f" | sed -E 's/^(href|src)="//; s/"$//' | sort -u)
done
for f in "${text_files[@]}"; do
  while IFS= read -r url; do
    [ -n "$url" ] && check_url "$f" "$url"
  done < <(grep -oE 'https?://[^] )>"`]+' "$f" | sed -E 's/[.,;:]+$//' | grep -vE '^[a-z]+://192\.0\.2\.' | sort -u)
done

# The site loads nothing from other origins (no third-party requests).
# (No `grep -q` at the end of a pipe anywhere in this script: with pipefail, a reader that stops at
# the first match makes the pipe fail once the writer has more to say than the pipe buffer holds.)
other_origin=$(grep -nE '<(script|img|link|iframe|source|video|audio)[^>]*(src|href)="https?://' "${html_files[@]}" |
  grep -vE 'rel="(canonical|alternate)"' || true)
[ -z "$other_origin" ] || fail "HTML loads a resource from another origin (script, image, stylesheet or frame)"

# --- 3. The Content-Security-Policy in _headers allows no inline styles or scripts --------------
for f in "${html_files[@]}"; do
  if grep -qE '<style[ >]' "$f"; then fail "$f: inline <style> block (the CSP allows only /styles.css)"; fi
  if grep -qE '[[:space:]]style="' "$f"; then
    fail "$f: inline style attribute (the CSP allows only /styles.css)"
  fi
  scripts=$(grep -E '<script' "$f" | grep -vE 'type="application/ld\+json"' || true)
  [ -z "$scripts" ] || fail "$f: <script> element (the site ships no JavaScript)"
done

# The policy is pinned. The repository ships no JavaScript; the one script the policy lets in from
# another origin is Cloudflare Web Analytics' beacon, which Cloudflare adds at the edge (the zone
# has automatic setup on). Loosening the policy, or dropping the beacon's origins and so losing
# the visit counts without noticing, must be a deliberate change made here as well.
CSP="Content-Security-Policy: default-src 'none'; style-src 'self'; img-src 'self';"
CSP+=" script-src 'self' https://static.cloudflareinsights.com;"
CSP+=" connect-src 'self' https://cloudflareinsights.com;"
CSP+=" base-uri 'none'; form-action 'none'; frame-ancestors 'none'"
csp=$(grep -iE '^[[:space:]]+content-security-policy:' "$SITE/_headers" | sed -E 's/^[[:space:]]+//' || true)
[ "$csp" = "$CSP" ] || fail "$SITE/_headers: the Content-Security-Policy is not the pinned one (see section 3 of this script):
  found:    ${csp:-none}
  expected: $CSP"

# --- 4. Quick-start commands are the README's ---------------------------------------------------
# The first ```sh block of the README is the quick start. The first ```sh block of the Markdown
# twin and the page's one <pre><code> block (HTML escaping undone) must be the same lines.
first_sh_block() { # first_sh_block FILE
  awk '/^```sh$/ { if (!done) inside = 1; next } /^```$/ { if (inside) { inside = 0; done = 1 } } inside' "$1"
}
compare_block() { # compare_block FILE BLOCK
  local d
  d=$(diff <(printf '%s\n' "$readme_block") <(printf '%s\n' "$2") || true)
  [ -z "$d" ] || fail "$1: quick-start commands differ from the README's (< README, > site):
$d"
}
readme_block=$(first_sh_block README.md)
if [ -z "$readme_block" ]; then
  fail "could not find the README quick-start block to compare against"
else
  compare_block "$SITE/index.md" "$(first_sh_block "$SITE/index.md")"
  compare_block "$SITE/index.html" "$(sed -n '/<pre><code>/,/<\/code><\/pre>/p' "$SITE/index.html" |
    sed -e 's/.*<pre><code>//' -e 's/<\/code><\/pre>.*//' \
      -e 's/&lt;/</g' -e 's/&gt;/>/g' -e 's/&quot;/"/g' -e "s/&#39;/'/g" -e 's/&amp;/\&/g')"
fi

# --- 5. Wording ---------------------------------------------------------------------------------
content_files=("$SITE/index.html" "$SITE/index.md" "$SITE/llms.txt")
for f in "${content_files[@]}"; do
  grep -q 'AirPrint-compatible' "$f" || fail "$f: must describe the relay as \"AirPrint-compatible\""
  grep -qiE 'not affiliated with|isn.t affiliated with' "$f" ||
    fail "$f: missing the non-affiliation notice (Apple, Xerox, Synology)"
  claims=$(awk '{ gsub(/[.!?]/, "\n"); print }' "$f" |
    grep -iE 'officially supported|official airprint|airprint[- ]certified|apple[- ]certified|certified by apple|endorsed by (apple|xerox|synology)' |
    grep -viE "(^|[^a-z])not([^a-z]|$)|n[^a-z ]{1,3}t([^a-z]|$)" || true)
  [ -z "$claims" ] || fail "$f: claims official support, certification or endorsement:
$claims"
  # Releases must not make the site stale: no X.Y.Z version numbers (192.0.2.x examples are fine).
  if sed -E 's/192\.0\.2\.[0-9]+(\/[0-9]+)?//g' "$f" | grep -nE '(^|[^0-9.])v?[0-9]+\.[0-9]+\.[0-9]+([^0-9]|$)'; then
    fail "$f: contains a version number; link to the latest release instead"
  fi
  # Status words are capitalised exactly where they are used as labels.
  if grep -nE '\*\*(tested|expected|experimental)\*\*|<(strong|b)>(tested|expected|experimental)</' "$f"; then
    fail "$f: status label not written as Tested / Expected / Experimental"
  fi
done
for f in "${html_files[@]}"; do
  # Cloudflare's e-mail obfuscation rewrites addresses in HTML and injects a script; keep them out.
  if grep -nE '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' "$f"; then
    fail "$f: e-mail address in HTML"
  fi
done

# --- 6. Search engines and crawlers -------------------------------------------------------------
grep -qF "<link rel=\"canonical\" href=\"https://$HOST/\">" "$SITE/index.html" ||
  fail "$SITE/index.html: canonical link must be https://$HOST/"
grep -qiE 'noindex' "$SITE/index.html" && fail "$SITE/index.html: contains noindex"
grep -qE "^Sitemap: https://$HOST/sitemap\.xml$" "$SITE/robots.txt" ||
  fail "$SITE/robots.txt: missing 'Sitemap: https://$HOST/sitemap.xml'"
grep -qE '^Disallow:[[:space:]]*/[[:space:]]*$' "$SITE/robots.txt" && fail "$SITE/robots.txt: disallows the whole site"
grep -qF "<loc>https://$HOST/</loc>" "$SITE/sitemap.xml" || fail "$SITE/sitemap.xml: missing https://$HOST/"
grep -qE '^# ' "$SITE/llms.txt" || fail "$SITE/llms.txt: must start with an H1"
grep -qE '^> ' "$SITE/llms.txt" || fail "$SITE/llms.txt: must have a blockquote summary"
# noindex may only be sent on workers.dev preview hosts, never on the production host.
if ! awk '
  /^[^[:space:]#]/ { block = $0 }
  /^[[:space:]]+[Xx]-[Rr]obots-[Tt]ag:/ && tolower($0) ~ /noindex/ && block !~ /workers\.dev/ { bad = 1 }
  END { exit bad }
' "$SITE/_headers"; then
  fail "$SITE/_headers: X-Robots-Tag noindex outside a workers.dev rule would hide the production site"
fi

# --- 7. Structured data parses ------------------------------------------------------------------
if command -v python3 >/dev/null 2>&1; then
  python3 - "$SITE/index.html" <<'PY' || fail "$SITE/index.html: JSON-LD block is not valid JSON"
import json, re, sys
html = open(sys.argv[1], encoding="utf-8").read()
blocks = re.findall(r'<script type="application/ld\+json">(.*?)</script>', html, re.S)
if not blocks:
    sys.exit("no JSON-LD block found")
for b in blocks:
    try:
        json.loads(b)
    except ValueError as e:
        sys.exit(str(e))
PY
else
  printf 'site-check: python3 not found; JSON-LD syntax NOT checked\n' >&2
fi

if [ "$status" -eq 0 ]; then
  printf 'site-check: ok\n'
fi
exit "$status"
