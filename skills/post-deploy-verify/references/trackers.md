# Tracker adapters

Post last, with facts from the report. Write the body to `deploy-evidence/<sha7>/comment.md` first, so the exact
text you posted is kept.

## Comment template

```markdown
Deployed to **staging** and verified.

- Commit: `abc1234` (main), served at https://staging.example.com (version.txt = abc1234)
- Checked: homepage button reads "Start free trial" at 1280px and 390px; old "Sign up" text gone
- Smoke: /pricing and /about load, no JS errors
- Screenshots: deploy-evidence/abc1234/ (1280.png, 390.png)

Moving to UAT.
```

Not live / failed variant (or post nothing and only tell the user):

```markdown
Not live yet: pushed `def5678`, staging still serves `abc1234` after 3 min (deploy tool reports success).
Leaving in progress until the deploy is fixed.
```

## GitHub issues and pull requests (gh)

```bash
gh issue comment 42 --body-file deploy-evidence/abc1234/comment.md
gh issue edit 42 --add-label uat --remove-label in-progress     # label workflow
gh pr comment 17 --body-file deploy-evidence/abc1234/comment.md
gh pr edit 17 --add-reviewer <login>                            # review workflow
```

Project boards: `gh project item-edit` needs project, item and field ids
(`gh project field-list`, `gh project item-list`); look them up rather than guessing. Use the label or column the
repo already uses for UAT/review; read `gh label list` or the issue's current labels first. Screenshots cannot be
attached with `gh issue comment`; link them (pushed branch, artifact store) or name the folder.

## Jira, Linear, others without a CLI or token here

Print the comment in a fenced block, ready to paste, and say which transition to make ("move to UAT"). If a
configured CLI exists (`jira`, `linear`, `acli`) and the user uses it, check its `--help` and use it; never call an
API with guessed credentials or tokens copied from elsewhere.

Jira wiki markup, if the user's Jira does not render Markdown: `*bold*`, `{{code}}`, `- item` lists, `!image.png!`
for attached images.
