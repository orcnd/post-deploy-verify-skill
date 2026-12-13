---
name: post-deploy-verify
description: Ship a change and prove it is live - commit and push only the task's files, trigger or wait for the deploy by polling a real signal (CI run status, Vercel/Netlify deployment state, or a version marker that serves the commit SHA), check the changed behaviour on the deployed URL in a real browser at desktop and phone width plus a smoke of neighbouring pages, save screenshots, then post a short summary with the SHA to the issue/ticket (gh, or a ready-to-paste comment for Jira/Linear) and move it to UAT/review. Use it whenever the user says things like "commit, push, deploy and check it on staging", "wait for the deploy and verify", "is it live?", "check it on the feature/preview server yourself", "write a summary on the ticket and move it to UAT", or finishes a task that ends in a deploy. Also use it when a deploy "succeeded" but the site still looks old. Not for setting up CI/CD pipelines or for local-only testing with no deployed URL.
---

# Post-deploy verify

The loop this replaces: "commit and push, wait a couple of minutes, trigger the deploy, wait ten minutes, check it
on staging yourself, write a short summary on the ticket, move it to UAT". Done by feel, it fails in quiet ways:
the agent sleeps a fixed time and checks a page that is still the old build, a green pipeline is taken as proof,
the change is checked at one width while a phone breakpoint hides it, and the ticket says "deployed" when it is not.
Each step below closes one of those gaps. The order matters: the tracker is touched last, and only with what was
actually observed.

Scripts (in `scripts/` next to this file; call them by absolute path):
- `wait_for_version.sh` polls a URL until it serves the expected SHA, with backoff and a timeout. Exit 0 LIVE,
  1 NOT LIVE (prints the SHA it saw), 3 UNREACHABLE.
- `verify_page.sh` drives the agent-browser CLI: per width it saves a screenshot and checks that the expected text is
  *visible* (CSS-hidden text does not count, `::before/::after` text is reported), checks JS errors, loads smoke
  pages, and writes a paste-ready `verify.md`. Exit 0 VERIFIED, 1 NOT VERIFIED.

Keep all evidence in one folder, `deploy-evidence/<sha7>/` in the project root (create it after the commit, and do
not commit it).

## 1. Ship

1. Read the ticket first if there is one (`gh issue view N`), so you know the behaviour to verify, not just the diff.
2. `git status`, then stage **only the files that belong to the task** by name (`git add site/index.html`). Never
   `git add -A` / `git commit -a` blindly: scratch notes, local config and evidence folders ride along that way.
3. Commit with a message that says what changed, push, and record the SHA: `SHA=$(git rev-parse HEAD)`.
   Confirm the remote has it: `git ls-remote origin <branch>` shows the same SHA. A rejected push means nothing
   deploys, so stop and report that.

## 2. Wait for the deploy on a real signal

A fixed `sleep 600` either wastes time or checks too early. Find the signal that says *this commit* is live, in this
order of preference (details and commands in `references/deploy-signals.md`):

1. **Version marker on the deployed site**: `/version.txt`, `/api/version`, `/health` JSON, a
   `<meta name="version">` tag or an `x-commit-sha` header that carries the commit SHA. This is the only signal
   that proves what is being *served*; the rest prove that a pipeline *ran*.
2. **Platform deployment state for this SHA**: `gh run list --commit $SHA` + `gh run watch <id> --exit-status` for
   GitHub Actions; `vercel inspect <url> --wait`; `netlify watch`; GitHub deployment statuses via `gh api`.
3. **Deploy tool status** (`./deploy.sh status`, a chat bot, a dashboard).

If the deploy needs a manual trigger (a script, a workflow_dispatch, a button), trigger it after the push has landed.
Then wait with a bounded poll, timeout about 3x the usual deploy time (default 15 min if nobody said):

```bash
scripts/wait_for_version.sh --url https://staging.example.com/version.txt --sha $SHA \
  --timeout 180 --log deploy-evidence/${SHA:0:7}/wait.log
```

Use `--header x-commit-sha` when the SHA is in a header. When the site has no marker at all, wait on the platform
signal, then make the browser check prove the version (look for the changed text itself), and say in the report
that there was no version marker; suggest adding one (one line in the build, see the reference).

**A green pipeline with the old SHA served is not a deploy.** If the marker still shows another SHA at the timeout,
the change is *not live*. Look for why (deploy status, logs, cache/CDN, wrong branch) but do not edit the deploy
pipeline, its caches or the served files to force it unless the user asked you to: that hides the real fault and
the next deploy breaks again. Skip step 3, write the "not live" report (step 5) and stop.

## 3. Verify the behaviour on the deployed URL

HTTP 200 proves almost nothing. Check the behaviour the ticket asked for, the way a visitor sees it:

```bash
scripts/verify_page.sh --url https://staging.example.com/ --session verify-${SHA:0:7} \
  --expect "Start free trial" --absent "Sign up" --selector ".cta" \
  --widths 1280x800,390x844 \
  --smoke https://staging.example.com/pricing,https://staging.example.com/about \
  --out deploy-evidence/${SHA:0:7}
```

- `--expect` is text a visitor must see after the change; `--absent` the old text that must be gone.
  `--selector` is the changed element, so you also see its visibility and any CSS-generated text.
- Always check at least one desktop and one phone width. Responsive CSS often hides, truncates or swaps text below a
  breakpoint; a desktop pass says nothing about phones.
- Smoke 2-3 neighbouring pages (linked from the changed page, sharing its layout or stylesheet) to catch collateral
  damage.
- Use a named session unique to this run (`verify-<sha7>`): parallel agents sharing the default browser session
  overwrite each other's pages.
- **Look at the screenshots** (Read the PNG files). The script's checks are text based; a screenshot shows overlap,
  broken layout or a wrong colour that text checks miss.

For behaviour that is not visible text (a form submits, a redirect, an API field), use agent-browser directly
(`open`, `snapshot -i`, `click @eN`, `fill`, `get text`, `errors`) or `curl -i` and save the output into the
evidence folder. See `agent-browser skills get core` for the CLI.

If a width fails: find the cause (often a media query, a second copy of the text, a cached asset). If the fix is
inside the task's scope, fix it, ship again (step 1, new SHA), wait again (step 2) and re-verify every width on the
new SHA. Otherwise report the failure per width and do not move the ticket.

## 4. Evidence and report

Write `deploy-evidence/<sha7>/report.md` and use it as the final message. Keep it short and factual:

```markdown
**Deployed and verified on staging** (or: **NOT live yet** / **Live, but mobile check failed**)
- Commit: `abc1234` "Change CTA to Start free trial" (pushed to origin/main)
- Served: https://staging.example.com/version.txt -> `abc1234` after 2m10s (wait.log)
- Desktop 1280px: PASS, button reads "Start free trial" (1280.png)
- Mobile 390px: PASS, same text, full-width button (390.png)
- Smoke: /pricing 200, /about 200, no JS errors (smoke-1.png, smoke-2.png)
- Not checked: <anything you could not check, and why>
```

Every line names what was observed and where the proof is. For the not-live case, say what was expected, what was
served, for how long you waited, and what the deploy tool claimed:
"NOT live: pushed `def5678`, staging still serves `abc1234` after 3 min although `deploy.sh status` says success."

## 5. Update the tracker (last)

Only now touch the ticket, and only with the report's facts (adapters in `references/trackers.md`):

- **GitHub issue/PR**: `gh issue comment N --body-file deploy-evidence/<sha7>/comment.md`, then move the status the
  way the repo does it (label such as `uat`, project field, or PR review request):
  `gh issue edit N --add-label uat --remove-label in-progress`.
- **Jira, Linear or anything without a CLI/token here**: print the comment in a fenced block, ready to paste, and
  name the transition the user should make. Do not invent API calls with guessed credentials.

The comment holds: the SHA and environment URL, what behaviour was verified at which widths, smoke result, and the
screenshots or where they are. Keep it to a few lines; reviewers read the ticket, not the log.

Move the ticket to UAT/review **only** when step 2 said LIVE and step 3 passed at every width. When it is not live
or a width failed, either post nothing or post a factual "not live yet / mobile still shows X" note, leave the
status as it was, and tell the user what is blocking.

## Words that must match the evidence

- "Deployed" / "live": only when the marker (or the changed text itself, when there is no marker) shows the new SHA.
- "Verified": only for the widths and pages you checked; name them.
- "Not live yet", "not verified": say it plainly, with what you observed. A correct "not live" report is a good
  result, a wrong "deployed" is the worst one.
