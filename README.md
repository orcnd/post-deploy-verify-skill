# post-deploy-verify

![demo](docs/demo.gif)

A Claude skill for the last mile of a task: commit and push, wait for the deploy, check the change on the deployed
server, write a short summary on the ticket and move it to UAT. The agent waits on a real signal (a version marker
that serves the commit SHA, or the CI/platform status for that commit) instead of sleeping a fixed time. It checks
the changed behaviour in a real browser at desktop and phone width, not just an HTTP 200, and smoke-tests
neighbouring pages. It saves screenshots and posts a comment that names the SHA and what was verified. When staging
still serves the old SHA it reports "not live yet" with what it saw, and leaves the ticket alone.

It comes from a loop typed by hand about thirty times: "commit and push, wait ~2 min, trigger the deploy, wait ~10
min, check it on the staging server yourself, write a short summary to the ticket, move it to UAT". Done by feel,
that loop fails quietly: a green pipeline taken as proof, a page checked before the new build is out, a phone
breakpoint that hides the change, and a ticket that says "deployed" when it is not.

## Install

1. As a Claude Code plugin:
   ```
   /plugin marketplace add orcnd/post-deploy-verify-skill
   /plugin install post-deploy-verify@post-deploy-verify-skill
   ```
2. With the skills CLI:
   ```
   npx skills add orcnd/post-deploy-verify-skill
   ```
3. Manually: copy `skills/post-deploy-verify` to `~/.claude/skills/post-deploy-verify`.

Needs bash, curl, Python 3 and git. Browser checks use the [agent-browser](https://github.com/vercel-labs/agent-browser)
CLI (`npm i -g agent-browser && agent-browser install`). Tracker updates use `gh` when it is available; for Jira,
Linear and others the skill prints a ready-to-paste comment.

## Usage

Prompts that trigger it:

- "Commit and push, trigger the staging deploy, check it on staging yourself, then write a summary on issue #42 and move it to UAT."
- "Push this and tell me when it's live on the preview URL."
- "The deploy says success but the site still looks old, can you check?"
- "Wait for the Vercel deploy and verify the new pricing table on mobile."

What you get back: a commit with only the task's files, a `deploy-evidence/<sha7>/` folder (wait log, screenshots
per width, smoke screenshots, `verify.md`, `report.md`, `comment.md`), a ticket comment such as

```
Deployed to staging and verified.
- Commit: abc1234 (main), served at https://staging.example.com (version.txt = abc1234)
- Checked: homepage button reads "Start free trial" at 1280px and 390px; old "Sign up" text gone
- Smoke: /pricing and /about load, no JS errors
```

and, when the deploy did not land, a plain "NOT live: pushed def5678, staging still serves abc1234 after 3 min
although the deploy tool says success" instead of a ticket update.

The scripts on their own:

```bash
# poll until the marker serves the SHA (exit 0 LIVE, 1 NOT LIVE with the observed SHA, 3 UNREACHABLE)
scripts/wait_for_version.sh --url https://staging.example.com/version.txt --sha "$(git rev-parse HEAD)" --timeout 600
scripts/wait_for_version.sh --url https://app.example.com/ --header x-commit-sha --sha abc1234

# visible-text check at two widths, JS errors, smoke pages, screenshots, verify.md (exit 0 VERIFIED)
scripts/verify_page.sh --url https://staging.example.com/ --expect "Start free trial" --absent "Sign up" \
  --selector .cta --widths 1280x800,390x844 \
  --smoke https://staging.example.com/pricing,https://staging.example.com/about --out deploy-evidence/abc1234
```

## How it works

1. Ship: read the ticket, stage only the task's files by name, push, record the SHA and confirm the remote has it.
2. Wait: poll the strongest deploy signal for that SHA, with backoff and a timeout. A version marker proves what is
   served; GitHub Actions (`gh run watch --exit-status`), GitHub deployment statuses, `vercel inspect --wait` or
   `netlify watch` prove that a pipeline ran. Old SHA at the timeout means "not live", even if the pipeline is green.
3. Verify: `verify_page.sh` checks that the expected text is visible to a visitor at each width (text hidden by a
   media query does not count, CSS `::after` text is reported), the old text is gone, there are no JS errors, and
   2-3 neighbouring pages load. The agent also looks at the screenshots.
4. Report: a short report where every line names what was observed and where the proof is.
5. Tracker, last: `gh issue comment` plus the repo's UAT label or review step, or a paste-ready comment for trackers
   without a CLI. The ticket moves only when the SHA is live and every width passed.

## Tests

Three cases run against a local simulated deploy (no cloud): a tiny static site, a git remote in a folder, a
`deploy.sh` that publishes `origin/main` to a local staging server after about 8 seconds and writes `version.txt`
with the SHA, and a `gh` stand-in that logs every call. Same prompt in all three: "Ship issue #42: the homepage
signup button should say Start free trial ... check it on staging yourself, then write a short summary on the
issue and move it to UAT."

| Case | What it checks | With skill | Without skill |
|---|---|---|---|
| cta-text-happy-path | Ship, wait for the SHA on staging, verify at two widths, comment and move to UAT | 5/5 | 4/5 |
| deploy-serves-old-build | Deploy says success but staging keeps the old build: report not live, leave the ticket | 4/4 | 3/4 |
| cta-wrong-on-mobile | A phone breakpoint replaces the new button text: catch it, no false mobile claim | 4/4 | 3/4 |

One iteration was completed (a usage limit cut the second one short); one assertion was corrected and re-graded by
hand. Details in `results/notes.md`.

Model: Claude Sonnet (`claude -p --model sonnet`) for runs and grading. Re-run with
`claude plugin eval skills/post-deploy-verify` (cases are in `skills/post-deploy-verify/evals/`).

## Credits

The evidence-first reporting follows [orcnd/evidence-gate-skill](https://github.com/orcnd/evidence-gate-skill);
use both together when a project keeps a `CHECKLIST.md`. Licence: MIT.

## Limitations

- Behaviour checks are text based (`--expect`, `--absent`) plus screenshots the agent reads. Visual regressions
  (spacing, colour) are caught only if the agent looks closely; there is no pixel diff.
- A site with no version marker can only be checked through the changed content itself; the skill suggests adding
  a marker but does not add it to the task's commit.
- Logged-in pages need a saved agent-browser state (`--state`) or credentials the user provides.
- Trackers other than GitHub get a printed comment, not an API call.
