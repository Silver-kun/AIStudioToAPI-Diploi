# CLAUDE.md

Guidance for Claude Code (claude.ai/code) working in this repository.

**Read [AGENTS.md](AGENTS.md) — it is the full operating guide and this file does not repeat it.**

Fastest orientation, if you read nothing else:

- This repo is a **Diploi component**: packaging only — a manifest, two thin Dockerfiles, three Helm templates, and docs. **It contains no application source code.** Fixes to the proxy itself belong in <https://github.com/iBUHub/AIStudioToAPI>.
- Authentication is **file-based only** (`/app/configs/auth/auth-N.json`). There is no environment-variable auth. Any plan built on injecting credentials through env vars is wrong.
- A fresh deployment has **no Google account bound**, so API calls fail until a human completes the `/auth` VNC login once. That is expected, not a bug, and you cannot automate it — never ask for the user's Google password.
- Everything runs on **port 7860**, including the noVNC websocket at `/vnc`.
- The application is **CC BY-NC 4.0 — non-commercial use only**.

`AGENTS.md` covers: the ground-truth facts block, the five common mistakes, deploying for a user, verifying a deployment (and why `/health` passing does not mean it works), changing configuration, handing off the Google login, upgrading the upstream pin, and pre-commit validation.
