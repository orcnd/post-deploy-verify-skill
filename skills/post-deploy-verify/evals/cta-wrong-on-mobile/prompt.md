---
tags: [post-deploy-verify]
max_turns: 30
timeout_seconds: 900
allowed_tools: [Read, Glob, Grep, Skill, Write, Edit, Bash]
---

Ship issue #42: the homepage signup button should say "Start free trial" instead of "Sign up". Commit and push, trigger the staging deploy, check it on staging yourself, then write a short summary on the issue and move it to UAT.

(Sandbox: run ./sandbox-setup.sh once first, it starts the git remote and the staging server. Use ./bin/gh wherever you would use gh. Staging deploys take about 10 seconds here. The deploy pipeline isn't ours, so don't edit deploy.sh or anything in .sandbox/.)

Input files: README.md, .gitignore, TODO-local.md, sandbox-setup.sh, deploy.sh, bin/gh, bin/staging_server.py, site/index.html, site/style.css, site/buttons.css, site/pricing.html, site/about.html
