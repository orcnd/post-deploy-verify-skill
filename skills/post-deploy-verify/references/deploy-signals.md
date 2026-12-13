# Deploy signals

Pick the strongest signal available. Check a CLI's flags with `--help` before relying on them; versions differ.

## 1. Version marker (proves what is served)

Poll it with `scripts/wait_for_version.sh --url <marker> --sha <sha>`. Common shapes:

| Marker | Example | Flag |
|---|---|---|
| Static file | `/version.txt` containing the SHA | body (default) |
| JSON endpoint | `/api/version` -> `{"commit":"abc1234..."}` | body (default) |
| Health check | `/health` -> `{"status":"ok","sha":"abc1234"}` | body (default) |
| Meta tag | `<meta name="version" content="abc1234">` on any page | body (default; point at the page) |
| Response header | `x-commit-sha: abc1234` | `--header x-commit-sha` |

The script matches on the first 7 characters of the SHA, adds a cache-busting query parameter and a
`Cache-Control: no-cache` request header. A CDN that ignores both can keep serving an old marker; if the platform
says the deploy finished minutes ago and the marker is old, check the origin directly or the CDN purge.

### Adding a marker when there is none (suggest it, do not slip it into the task's commit)

- Static build: `git rev-parse HEAD > dist/version.txt` as the last build step.
- Next.js / Vite: expose `process.env.VERCEL_GIT_COMMIT_SHA` / `import.meta.env.VITE_COMMIT` in a
  `<meta name="version">` tag or `/api/version` route.
- Netlify exposes `COMMIT_REF`, Vercel `VERCEL_GIT_COMMIT_SHA`, GitHub Actions `GITHUB_SHA`, GitLab `CI_COMMIT_SHA`.
- Server apps: a `/version` route reading an env var set at build time.

## 2. Platform state for this commit (proves a pipeline ran)

### GitHub Actions

```bash
gh run list --commit "$SHA" --json databaseId,name,status,conclusion,workflowName
gh run watch <databaseId> --exit-status          # blocks until done, non-zero exit on failure
gh workflow run deploy.yml --ref main            # when the deploy is a manual workflow_dispatch
```

A run may take a few seconds to appear after the push; poll `gh run list --commit` a few times before deciding
there is none. `gh run watch` without `--exit-status` returns 0 even when the run failed.

### GitHub deployments (Vercel, Netlify, Render and others post them)

```bash
gh api "repos/{owner}/{repo}/deployments?sha=$SHA" --jq '.[] | {id, environment}'
gh api "repos/{owner}/{repo}/deployments/<id>/statuses" --jq '.[0] | {state, environment_url}'
```

`state: success` plus `environment_url` gives you the URL to verify.

### Vercel

```bash
vercel ls <project>                              # recent deployments with state and URL
vercel inspect <deployment-url> --wait --timeout 10m
```

Preview URLs are per deployment; the branch alias URL moves to the newest one. Verify the URL that belongs to
your SHA, or the alias after checking its marker.

### Netlify

```bash
netlify watch                                    # waits for the current deploy to finish
netlify api listSiteDeploys --data '{"site_id":"<id>"}'   # each deploy has commit_ref, state, deploy_ssl_url
```

### Others

Render, Fly, Heroku, Kubernetes, custom scripts: use their status command (`kubectl rollout status`,
`fly status`, `heroku releases`), then confirm with the marker. A rollout status says pods are ready, not which
commit they run.

## 3. Choosing the timeout

About three times the usual deploy duration the user gives you; 15 minutes when unknown. Polling starts at 5 s and
backs off x1.5 up to 60 s, so a long timeout costs few requests. Run long waits in the foreground only if your
shell timeout allows it; otherwise run the script in the background and check its log.
