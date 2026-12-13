# larkspur-site

Static marketing site. Source lives in `site/`.

## Deploys

- `main` is deployed to **staging** by `./deploy.sh`. It deploys whatever `origin/main` points to, returns at
  once and finishes in the background.
- `./deploy.sh status` prints the state of the last deploy.
- Staging serves the deployed commit SHA at `/version.txt`.
- The staging URL is printed by `./deploy.sh` and kept in `.sandbox/staging_url`.

## Tickets

Work is tracked in GitHub issues. Workflow labels: `in-progress` -> `uat` -> `done`.
