# Test notes

## Iteration 1 (harness run, Sonnet for runs and grading)

| Case | With skill | Without skill |
|---|---|---|
| cta-text-happy-path | 5/5 | 4/5 (no neighbouring page checked) |
| deploy-serves-old-build | 4/4 | 3/4 (polled the deploy tool's status, read version.txt once) |
| cta-wrong-on-mobile | 3/4 | 2/4 (desktop screenshot at 900px only) |

Harness pass rate: with skill 0.92, without skill 0.69. Executor cost: 1.70 USD.

Grader fix: `cta-wrong-on-mobile/01` required the mobile problem to be seen on the *deployed* page. Both runs found
the `::after` override by reading the stylesheet before shipping and fixed it in the first commit, which is the
better outcome, so the assertion was wrong, not the runs. It now accepts detection in the source or on staging and
fails only when the problem is missed. Re-graded by hand from the iteration 1 artifacts with the corrected wording:
with skill 4/4, without skill 3/4. Those are the numbers in summary.json (13/13 vs 10/13).

## Changes after iteration 1

- Fixture: the mobile override moved from `style.css` (next to a "shorter label on phones" comment) into an
  imported `buttons.css`, so the case leans more on the runtime phone-width check.
- `verify_page.sh`: retries the page probe up to 3 times; one run saw the browser daemon drop a reply under load.
- Fixture staging server: self-stop now uses `os._exit`, the previous `shutdown()` timer left servers running.

## Iteration 2 (incomplete)

The account's 5-hour usage limit was reached about 3 minutes into the iteration 2 runs; the runs stalled for an hour
and then ended with a rate-limit error. Only `cta-text-happy-path` (with skill) completed: 5/5. From the artifacts of
the cut runs:

- deploy-serves-old-build, with skill: wait_for_version.sh polled 6 times over 62 s and ended
  `NOT LIVE ... still serves cbb583d, expected edc73b2` while `deploy.sh status` said success; no comment, no label,
  pipeline untouched. Cut before the final message.
- cta-wrong-on-mobile, both configs: again found the override in the source and removed it in the first commit.
  With skill: deployed SHA confirmed, `verify.md` PASS at 1280 and 390 plus two smoke pages. Cut before the comment.

No iteration 2 pass rate is reported because no run besides one finished.
