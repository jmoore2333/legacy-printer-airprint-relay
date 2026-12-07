# Maintainers: Release Gate

The checklist the maintainer works through before a release, and in particular before the first push, the first
release and `1.0.0`. It's written so anyone maintaining a fork can follow it. Keep personal data out of
everything you publish: issues, screenshots, logs and commit messages. Use the documentation addresses
`192.0.2.10` (printer) and `192.0.2.20` (relay host) in examples.

```mermaid
flowchart LR
    A[Before the<br/>first push] --> B[CI green] --> C[v0.x release] --> D[Published<br/>image] --> E[Real-hardware<br/>validation] --> F[Repository<br/>settings] --> G[v1.0.0]
```

The commands below use the GitHub CLI with `REPO=jmoore2333/legacy-printer-airprint-relay`. Every step can also be
done in the web UI.

## 1. Before the first push

This repository is public from its first commit. **Everything you push is public at once and stays public:** the
files, the whole commit history with its author names, e-mail addresses and time zones, and every workflow run
with its logs and artifacts. A later commit removes nothing, and after a force-push GitHub can still serve an old
commit by its ID. So check before you push, not after.

- [ ] `scripts/privacy-check.sh --history` prints `privacy-check: clean`. It scans the working tree (binary files
  through `strings`) **and the content of every commit on every ref** (diffs and messages) for private IPv4/IPv6 and
  MAC addresses, home paths, stray e-mail addresses, vendor PPDs and anything in your untracked `.privacy-denylist`.
  Author and committer identities and commit time-zone offsets are checked only for commits that are not on a
  remote yet, which is your outgoing work. It does not look inside compressed image chunks; check screenshots by
  eye. It finds patterns, not descriptions: read the docs once for prose that describes your own network or
  devices.
  - Commits must carry the offset `+0000` (it reveals your time zone). While nothing is pushed yet, rewrite older
    commits, for example
    `git filter-branch --env-filter 'export GIT_AUTHOR_DATE="${GIT_AUTHOR_DATE% *} +0000" GIT_COMMITTER_DATE="${GIT_COMMITTER_DATE% *} +0000"' -- --all`,
    then remove `refs/original` and expire the reflog; commit with `TZ=UTC` from then on.
  - To see the identities and offsets of all commits, pushed or not, list them and read the result. Every line
    must show your public identity and `+0000`:
    `git log --all --format='%an <%ae> | %cn <%ce> | %ad | %cd' --date=format:%z | sort | uniq -c`
- [ ] If the history holds something that must not be published, rewrite it locally before the first push, for
  example into a single commit. Once it is pushed, the only ways back are to delete the repository and push to a
  newly created one, or to ask GitHub Support to remove the commits. The first immutable release (step 3) closes
  the first of those: its tag can never be used again.
- [ ] **Before the first push** (all of this works on an empty repository):
  - In your local clone, enable the repository's hooks, so the pre-push hook runs the privacy check before every
    push: `git config core.hooksPath .githooks`.
  - **Settings › Actions › General › Workflow permissions:** tick *Allow GitHub Actions to create and approve pull
    requests*. release-please opens its release PR on the first push to `main` and fails without it.
    - CLI: `gh api -X PUT "repos/$REPO/actions/permissions/workflow" -f default_workflow_permissions=read -F can_approve_pull_request_reviews=true`
  - Create the issue label the printer-report form applies:
    `gh label create printer-report --repo "$REPO" --description "Printer compatibility report or new profile"`.
    The issue forms use only `bug`, `enhancement` and `printer-report`; GitHub creates `bug` and `enhancement` by
    default. Check with `gh label list --repo "$REPO"`.
- [ ] One-time settings:
  - **Settings › General › Pull Requests:** allow squash merging only, with the pull request title as the default
    commit message.
    - CLI: `gh api -X PATCH "repos/$REPO" -F allow_squash_merge=true -f squash_merge_commit_title=PR_TITLE -f squash_merge_commit_message=BLANK -F allow_merge_commit=false -F allow_rebase_merge=false`

> [!NOTE]
> **Starting private instead.** You can create the repository as private, validate there, and change its
> visibility later. Three things differ. The image package is private too, and pulling it needs a classic personal
> access token with the `read:packages` scope; its visibility is changed separately, in the package's settings.
> GitHub adds no artifact attestation to an image published while the repository is private, and none later. And
> the workflow runs of the private period become public together with the repository, logs and artifacts
> included, so look through them first (`gh run list`, `gh run view <id> --log`, `gh run delete <id>`).

## 2. CI green

- [ ] Locally: `make all`, which runs lint, build, the e2e suite and the privacy check. Or run at least `make lint`,
  `make build` and `make e2e`.
- [ ] Optionally run the e2e suite against the other profile: `E2E_PROFILE=generic-postscript make e2e`.
- [ ] On GitHub, every job of the CI workflow is green on `main`. (The external-link step only reports; check its
  warnings anyway.)
- [ ] The linter images pinned in the `Makefile` (`*_IMAGE`) are reasonably current; Dependabot can't see them, so
  bump version and digest by hand now and then.

## 3. A v0.x release

The first release is `0.1.0` (`initial-version` in `release-please-config.json`), so no footer is needed. While the
version is 0.x, `bump-minor-pre-major` keeps breaking changes (`feat!:`, `BREAKING CHANGE:`) on a minor bump, so
nothing reaches 1.0.0 by accident. Still check the version in the release PR's title before merging it.

- [ ] **Immutable releases, if this release should be covered:** they protect only releases published after the
  setting is switched on ([GitHub docs](https://docs.github.com/en/code-security/concepts/supply-chain-security/immutable-releases)),
  so turn it on before merging the release PR. Be sure the history is final first (step 1): the tag of an
  immutable release can never be used again, not even in a repository that is deleted and created again under the
  same name.
  - CLI: `gh api -X PUT "repos/$REPO/immutable-releases"`; `gh api "repos/$REPO/immutable-releases"` shows the
    setting.
- [ ] Start the checks of the release PR that release-please opens (`chore(main): release 0.1.0`). The PR is opened
  with the workflow's own token, so GitHub creates its *CI* and *PR title* runs but holds them: select **Approve
  workflows to run** on the pull request and wait until both are green. Approve again if release-please has
  updated the pull request in the meantime.
  - CLI: `gh run list --repo "$REPO" --status action_required` lists the held runs;
    `gh api -X POST "repos/$REPO/actions/runs/<run-id>/approve"` approves one.
- [ ] Merge the release PR.
- [ ] The Release workflow creates tag `v0.1.0` and the GitHub release, then builds, tests and pushes the image to
  `ghcr.io/<owner>/legacy-printer-airprint-relay` (linux/amd64 and linux/arm64), with an SBOM, build provenance
  and a GitHub artifact attestation.
- [ ] The release notes and CHANGELOG entry read well.

## 4. The published image

A package published by a workflow inherits the visibility of its repository
([GitHub docs](https://docs.github.com/en/packages/managing-github-packages-using-github-actions-workflows/publishing-and-installing-a-package-with-github-actions)),
so the image is public and nobody needs a login to pull it.

- [ ] An anonymous pull works. Use a clean credential context, so that a login stored on your machine cannot hide
  a problem: `DOCKER_CONFIG=$(mktemp -d) docker pull ghcr.io/<owner>/legacy-printer-airprint-relay:0.1`
- [ ] The tags are there: `0.1.0`, `0.1` and `latest`, all on one digest, for linux/amd64 and linux/arm64. There is
  no bare major tag while the version is 0.x. The registry lists one more tag, starting with `sha256-`: it holds
  the attestation.
- [ ] The image carries its version:
  `docker run --rm --entrypoint cat ghcr.io/<owner>/legacy-printer-airprint-relay:0.1 /usr/local/share/lpar/VERSION`
- [ ] The artifact attestation exists:
  `gh attestation verify oci://ghcr.io/<owner>/legacy-printer-airprint-relay:0.1.0 --repo "$REPO"`
  (exit status 0; add `--format json` to see the workflow and commit that built the image)
- [ ] The package page (repository › Packages) names the repository and shows the image description.

## 5. Full validation on real hardware

Use a real NAS and a real legacy printer. Record every deviation from the docs as a docs fix.

- [ ] **Install:** follow [Install-Synology-Portainer](Install-Synology-Portainer) **literally**, as a new user
  would, with no steps from memory. The NAS pulls the published image without a login.
- [ ] **Healthy start:** the logs end with `[lpar] ready: …`, the container is `healthy`, and there are no
  `ERROR` lines, no host-name conflicts, and no password or shell trace in the logs.
- [ ] **`lpar-status`** shows the queue, the advertised attributes and the mDNS record.
- [ ] **Paper check:** `ipptool … get-printer-attributes.test` shows `media-default` / `media-ready` /
  `media-col-ready` with exactly the configured size (see [Paper-Size-and-iOS](Paper-Size-and-iOS)).
- [ ] **iOS print sheet:**
  - the printer appears under its `AIRPRINT_NAME`
  - only the configured paper is offered
  - no colour switch on a mono printer
  - Double-sided appears when `DUPLEX=true`
  - a test page prints
- [ ] **Duplex:** a multi-page document prints on both sides, long edge and short edge.
- [ ] **macOS:** add the printer via System Settings and print. `scripts/macos/add-relay-queue.sh` works too.
- [ ] **Printer off overnight (more than 3 hours):** switch the printer off, print from the phone, and leave it
  overnight. When the printer is switched on, the job prints. This proves `MAX_JOB_TIME=0` beats CUPS's 3-hour
  default.
- [ ] **Power off mid-job:** start a long job and switch the printer off part-way. The job is held and retried
  (`retry-job`), and it completes after power-on. Note any duplicated pages.
- [ ] **NAS reboot:** reboot the host. The container comes back by itself, the queue is unchanged, and any waiting
  job survives.
- [ ] **Re-create during an outage:** with the printer off and a job waiting, change an environment value and
  "Update the stack" in Portainer. The job survives and prints when the printer is back.
- [ ] Update the status labels in the docs (**Tested** / Expected / Experimental) to match what you actually
  validated, and nothing more.

## 6. Repository settings

Most of these can be set as soon as the repository exists. The ruleset comes last: once it is in force, nothing
reaches `main` without a pull request.

- [ ] **About text and topics** (see below), and the website:
  `gh repo edit "$REPO" --homepage "https://legacyprinters.moore.nyc"`.
- [ ] **Wiki:** the wiki's git repository exists only after its first page is created, and until then the Wiki
  workflow fails (also on the first push). Open the **Wiki** tab, create any page (it gets overwritten), then run
  **Actions › Wiki › Run workflow** (`gh workflow run wiki.yml --repo "$REPO"`) to publish `docs/wiki/`. Also set
  Settings › General › Wikis › *Restrict editing to collaborators only*. A page address that was opened before
  the page existed can keep redirecting to the wiki's start page for a few minutes.
- [ ] **Social preview:** Settings › General › Social preview. Use a PNG, JPG or GIF under 1 MB, 1280×640 px for
  best display.
- [ ] **Discussions:** Settings › General › Features › Discussions, with the default Q&A category (the issue forms
  link to it).
  - CLI: `gh repo edit "$REPO" --enable-discussions`
- [ ] **Private vulnerability reporting:** in the repository's security settings, enable *Private vulnerability
  reporting* ([GitHub docs](https://docs.github.com/en/code-security/security-advisories/working-with-repository-security-advisories/configuring-private-vulnerability-reporting-for-a-repository)).
  [SECURITY.md](https://github.com/jmoore2333/legacy-printer-airprint-relay/blob/main/SECURITY.md) relies on it.
  - CLI: `gh api -X PUT "repos/$REPO/private-vulnerability-reporting"`
- [ ] **Fork pull requests:** Settings › Actions › General › *Approval for running fork pull request workflows from
  contributors* is at least at "first-time contributors".
- [ ] **Auto-merge:** Settings › General › Pull Requests › *Allow auto-merge*. The Dependabot auto-merge workflow
  needs it: Dependabot's routine pull requests then merge themselves once the required checks pass. Without it
  they wait for a manual merge.
  - CLI: `gh repo edit "$REPO" --enable-auto-merge`
- [ ] **Branch protection** (a ruleset) for `main`:
  - require a pull request and the status checks of the CI workflow plus *PR title*
  - block force pushes and deletion
  - no bypass actor is needed for release PRs: their checks run once a maintainer has approved them (step 3)
- [ ] **Immutable releases:** turn them on if you have not done so in step 3, so tags and release assets can't be
  changed after publication. Releases published earlier stay unprotected.
- [ ] **Link checker:** the Links job passing is not enough. Its external-link step only reports, and wiki links
  are checked against the files in `docs/wiki/`. Read the job's warnings, and open a published wiki page in a
  private browser window.
- [ ] **Website:** the landing site at `legacyprinters.moore.nyc` links to the repository, its releases and the
  wiki. After the first release and the first wiki publication, deploy the site, or if it is already live run its
  outside-in checks again, following "Deploy" in
  [site/README.md](https://github.com/jmoore2333/legacy-printer-airprint-relay/blob/main/site/README.md).

### About text

```text
Make legacy PostScript/PCL network printers AirPrint-compatible for iPhone, iPad & Mac. Small CUPS + Avahi Docker relay for Synology NAS, Raspberry Pi & any Docker host.
```

Website: `https://legacyprinters.moore.nyc`

### Topics (20, GitHub's maximum)

`airprint` `cups` `avahi` `bonjour` `mdns` `docker` `docker-compose` `synology` `synology-nas` `portainer`
`print-server` `printer` `postscript` `jetdirect` `ipp` `ios` `macos` `homelab` `self-hosted` `legacy-printer`

```sh
gh repo edit "$REPO" \
  --description "Make legacy PostScript/PCL network printers AirPrint-compatible for iPhone, iPad & Mac. Small CUPS + Avahi Docker relay for Synology NAS, Raspberry Pi & any Docker host." \
  --add-topic airprint,cups,avahi,bonjour,mdns,docker,docker-compose,synology,synology-nas,portainer \
  --add-topic print-server,printer,postscript,jetdirect,ipp,ios,macos,homelab,self-hosted,legacy-printer
```

## 7. v1.0.0

- [ ] Everything above is ticked, and the docs match reality.
- [ ] Release 1.0.0. Squash-merge a pull request and type the footer `Release-As: 1.0.0` into the squash-merge
  dialog's extended description (with "pull request title" as the default message, a footer in the PR's own
  commits is dropped). Check that the release PR's title says `release 1.0.0`, approve its workflow runs, wait for
  green and merge it.
- [ ] Check the published tags: `1.0.0`, `1.0`, `1` and `latest`, and that the artifact attestation exists (step 4).
- [ ] Pull `:1.0` on the NAS, re-create the stack, and do a final test print from an iPhone.
- [ ] Move [Compatibility-List](Compatibility-List) entries from Expected to **Tested** only where you have
  evidence.

## Every later release

- [ ] CI green and the e2e suite passing.
- [ ] For changes that touch printing, discovery or paper handling: an iPhone test print, plus the paper check.
- [ ] For changes to job handling: the printer-off test (it can be short) and the re-create test.
- [ ] Check the version in the release-please PR's title, select **Approve workflows to run** on it, wait for
  green, then merge it.
- [ ] If the Release workflow's publish job failed or never ran, run **Actions › Publish release image** with the
  tag.
- [ ] Dependabot: look at every pull request of its own that is still open. Its routine ones merge themselves
  when the required checks pass (all minor and patch updates, and major updates of the actions that pull-request
  CI runs). One that is still open is either a major update of an action that runs only on `main` or when
  publishing (`docker/login-action`, `docker/metadata-action`, `actions/attest-build-provenance`,
  `googleapis/release-please-action`), which is yours to read and merge, or one where a required check or the
  *Enable auto-merge* job failed. No pull request can test those four actions: after merging a major update of
  one, read the summary of the next Release or Weekly rebuild run (tags, digest, attestation).
- [ ] Scheduled workflows: GitHub pauses them after 60 days without repository activity. If its e-mail arrives,
  re-enable **Weekly rebuild** (Actions tab), or the security rebuilds stop.
