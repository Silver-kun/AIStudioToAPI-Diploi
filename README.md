<img alt="icon" src=".diploi/icon.svg" width="40">

# AIStudioToAPI for Diploi

One-click deployment of **[AIStudioToAPI](https://github.com/iBUHub/AIStudioToAPI)** on [Diploi](https://diploi.com) — Google AI Studio Build exposed as **OpenAI-, Gemini- and Anthropic-compatible** APIs, with a web console and browser-in-browser Google login.

> **Two documentation tracks.** This file is for humans. If you are an AI coding agent, read **[AGENTS.md](AGENTS.md)** instead — it is the same material rewritten as unambiguous, copy-executable steps with verification commands and failure signatures.

---

## What you get

A single container that speaks three API dialects at once, backed by a real logged-in Google session driven through a hardened Firefox build.

| | |
|---|---|
| **OpenAI API** | `POST /v1/chat/completions`, `/v1/responses`, `GET /v1/models` |
| **Anthropic API** | `POST /v1/messages`, `/v1/messages/count_tokens` |
| **Gemini API** | `POST /v1beta/models/{model}:generateContent` and `:streamGenerateContent`, `GET /v1beta/models` |
| **Web console** | `/` status + settings, `/auth` noVNC Google login, account upload/download |
| **Health** | `GET /health` — unauthenticated, used by the readiness probe |

Everything is on **one port (7860)**. The noVNC stream is a websocket upgrade on `/vnc` proxied through that same port, so a single Diploi host covers the whole thing.

**Models** exposed (from `configs/models.json` upstream): Gemini 2.5 Flash / Pro / Flash-Lite, Gemini 3 Flash, Gemini 3.1 Pro / Flash-Lite, Gemini 3.5 / 3.6 Flash, the Nano Banana image models, Imagen 4 (+ Ultra / Fast), TTS previews, embeddings, Gemma 4, Robotics-ER and Computer-Use previews.

**Also supported:** function/tool calling in all three dialects, thinking mode, web search, code execution, URL context, multi-account rotation with automatic switching on quota errors, and usage statistics.

---

## Why this repo is small

It contains **no application source code** — only a manifest, two ~30-line Dockerfiles, three Helm templates and docs. The heavy parts are already inside the upstream multi-arch image and are pulled once, never rebuilt:

- Node.js 24 runtime + all production npm dependencies
- **Camoufox 135** (hardened Firefox, ~707 MB) at `/app/camoufox-linux/camoufox`
- **Xvfb + x11vnc + websockify** for the VNC login
- The pre-built Vue 3 console

So the Diploi build step is effectively a `docker pull`. Upgrading to a newer upstream release is a one-line change (`ARG UPSTREAM_VERSION` in the Dockerfile).

**Budget the disk.** The image is ~1.0 GB to pull and roughly 2 GB unpacked — the bundled browser dominates it. A Diploi deployment starts with 5 GB of disk, which fits comfortably, but it is not a small container. See [docs/DEPENDENCIES.md § 1](docs/DEPENDENCIES.md#1-host-requirements).

Full inventory with versions and exact install commands: **[docs/DEPENDENCIES.md](docs/DEPENDENCIES.md)**.

---

## Deploy on Diploi

### Option A — add it to a project you create in the dashboard

1. Dashboard → **Create Project +**
2. Under **Pick Components**, choose **Custom component** and paste:
   ```
   https://github.com/Silver-kun/AIStudioToAPI-Diploi#v1.0.0
   ```
3. Leave **Pick Add-ons** empty — this component needs no database.
4. Choose **Create Repository**, then **Launch Stack**.

### Option B — bootstrap the project repo yourself

Two files, nothing else. Copy them from [`examples/project/`](examples/project/):

```bash
mkdir my-aistudio-api && cd my-aistudio-api
git init

curl -fsSL -o diploi.yaml \
  https://raw.githubusercontent.com/Silver-kun/AIStudioToAPI-Diploi/main/examples/project/diploi.yaml

mkdir -p .github/workflows
curl -fsSL -o .github/workflows/Build.yaml \
  https://raw.githubusercontent.com/Silver-kun/AIStudioToAPI-Diploi/main/examples/project/.github/workflows/Build.yaml

sed -i 's|OWNER|Silver-kun|' diploi.yaml

git add -A && git commit -m "AIStudioToAPI on Diploi"
gh repo create my-aistudio-api --public --source=. --push
```

Then point Diploi at the repo and launch. The resulting `diploi.yaml` is just:

```yaml
diploiVersion: v1.0
components:
  - name: AIStudioToAPI
    identifier: aistudio
    package: https://github.com/Silver-kun/AIStudioToAPI-Diploi#v1.0.0
addons: []
```

Step-by-step walkthrough, first-login flow and troubleshooting: **[docs/DIPLOI.md](docs/DIPLOI.md)**.

### After it launches — the one manual step

The deployment starts with **no Google account attached**, so it comes up in *account binding mode* and API calls will fail until you log in once:

1. Open the deployment URL → log in with `WEB_CONSOLE_USERNAME` / `WEB_CONSOLE_PASSWORD` (Diploi generated the password; find it in the dashboard under the component's parameters).
2. Go to **`/auth`**. A live Firefox window appears in your browser.
3. Sign in to the Google account you want to use, open **AI Studio → Build**, then click **Save** in the toolbar above the VNC view.
4. The session is written to `configs/auth/auth-0.json` on the persistent volume. Repeat to add `auth-1`, `auth-2`, … for rotation.

Verify:

```bash
curl -s https://<your-deployment-url>/health
curl -s https://<your-deployment-url>/v1/models -H "Authorization: Bearer $API_KEYS"
```

**Sessions survive restarts.** This component declares a 1 GiB persistent volume and mounts it at `/app/configs/auth` (sessions) and `/app/data` (stats), so you do not redo the login after a redeploy. That is the main thing this packaging adds over a plain container run.

---

## Call it

Replace `<url>` with your deployment URL and `<key>` with one of your `API_KEYS`.

**OpenAI-compatible**

```bash
curl -s https://<url>/v1/chat/completions \
  -H "Authorization: Bearer <key>" \
  -H 'Content-Type: application/json' \
  -d '{"model":"gemini-2.5-pro","messages":[{"role":"user","content":"hello"}]}'
```

**Anthropic-compatible**

```bash
curl -s https://<url>/v1/messages \
  -H "x-api-key: <key>" \
  -H 'anthropic-version: 2023-06-01' \
  -H 'Content-Type: application/json' \
  -d '{"model":"gemini-2.5-pro","max_tokens":1024,"messages":[{"role":"user","content":"hello"}]}'
```

**Gemini-compatible**

```bash
curl -s "https://<url>/v1beta/models/gemini-2.5-pro:generateContent?key=<key>" \
  -H 'Content-Type: application/json' \
  -d '{"contents":[{"parts":[{"text":"hello"}]}]}'
```

**Point an existing SDK at it** — set the base URL and the key, nothing else changes:

```bash
export OPENAI_BASE_URL=https://<url>/v1
export OPENAI_API_KEY=<key>

export ANTHROPIC_BASE_URL=https://<url>
export ANTHROPIC_API_KEY=<key>
```

More request/response examples, including streaming and tool calling: [upstream API examples](https://github.com/iBUHub/AIStudioToAPI/blob/main/docs/en/api-examples.md).

---

## Run it somewhere else

Same image, no Diploi. Two commands:

```bash
cp .env.example .env      # edit API_KEYS and WEB_CONSOLE_PASSWORD
docker compose up -d
```

Or a single `docker run`:

```bash
docker run -d --name aistudio-to-api \
  -p 7860:7860 \
  --shm-size=1g \
  -v "$PWD/auth:/app/configs/auth" \
  -v "$PWD/data:/app/data" \
  -e API_KEYS=your-long-random-key \
  -e WEB_CONSOLE_USERNAME=admin \
  -e WEB_CONSOLE_PASSWORD=your-console-password \
  -e SECURE_COOKIES=false \
  ghcr.io/ibuhub/aistudio-to-api:v1.3.5
```

Running from source instead (Windows / macOS / Linux, including the Camoufox download step): **[docs/LOCAL.md](docs/LOCAL.md)**.

---

## Configuration

Three groups are editable in the Diploi dashboard:

| Group | Variables |
|---|---|
| **API Access** | `API_KEYS`, `WEB_CONSOLE_USERNAME`, `WEB_CONSOLE_PASSWORD` |
| **Runtime** | `MAX_CONTEXTS`, `STREAMING_MODE` (defaults to `fake` — see [why](docs/ENVIRONMENT.md#streaming_mode--why-this-component-defaults-to-fake)), `SWITCH_ON_USES`, `FAILURE_THRESHOLD`, `TZ`, `LOG_LEVEL` |
| **Outbound Proxy** | `HTTP_PROXY`, `HTTPS_PROXY`, `NO_PROXY` |

`API_KEYS` and `WEB_CONSOLE_PASSWORD` are generated as random secrets on first launch — you never ship a default password.

Everything else is pinned to a Diploi-correct value in `diploi.yaml`. The complete list of **all 40+ variables**, what each one does, its default and when to change it: **[docs/ENVIRONMENT.md](docs/ENVIRONMENT.md)**.

### Sizing

`MAX_CONTEXTS` is the number of Google accounts kept warm simultaneously. Memory scales with it:

| `MAX_CONTEXTS` | Approx. RAM |
|---|---|
| 1 (default) | ~700 MB |
| 2 | ~950 MB |
| 3 | ~1.1 GB |

Give the deployment at least 1 GB more than the figure above. Firefox also needs a large `/dev/shm`; the Helm template provisions 512 MiB of shared memory, and `compose.yaml` sets `shm_size: 1gb`.

---

## How the packaging works

```
diploi.yaml              type: component — hosts, storage, parameters, env
Dockerfile               FROM ghcr.io/ibuhub/aistudio-to-api:v1.3.5   (production)
Dockerfile.dev           same base, DEBUG logging, non-secure cookies (development)
.diploi/
  icon.svg               dashboard icon
  helm/app.yaml          Deployment: persistent volume, /dev/shm, readiness probe
  helm/app-service.yaml  ClusterIP service on 7860
  helm/app-ingress.yaml  Traefik ingress + TLS
examples/project/        a complete, copy-paste project repo
docs/                    the long-form documentation
```

Design decisions worth knowing:

- **`strategy: Recreate`, not RollingUpdate.** Two pods would contend for the same auth directory and the same Camoufox profile lock, which corrupts the stored session.
- **Readiness probe only, no liveness probe.** A liveness probe would kill the pod mid-way through a browser-context init or an account switch.
- **`SECURE_COOKIES=true` in production.** Diploi terminates TLS at the ingress. Over a plain-HTTP port-forward set it to `false` or console login silently fails.
- **`terminationGracePeriodSeconds: 30`** so Firefox flushes session state before it is killed.

---

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| Console login does nothing, no error | `SECURE_COOKIES=true` but you are on plain HTTP | Use the HTTPS deployment URL, or set `SECURE_COOKIES=false` |
| API returns "no valid authentication sources" | No account bound yet | Do the `/auth` VNC login once |
| Pod restarts during first request | Browser init slower than the probe allows | Expected to be rare; readiness `failureThreshold` is 6 × 10 s |
| Firefox dies immediately | `/dev/shm` too small | Helm sets 512 MiB; for Docker add `--shm-size=1g` |
| Streaming requests 403 `PERMISSION_DENIED` | `STREAMING_MODE=real` not permitted for the account | Use `fake` (this component's default) |
| 429 / 503 from Google | Account quota hit | Add a second account; `IMMEDIATE_SWITCH_STATUS_CODES` rotates automatically |
| Session lost after redeploy | Volume not mounted | Check `storage:` in `diploi.yaml` and the mounts in `.diploi/helm/app.yaml` |
| Sign-in blocked by Google | Datacenter IP flagged | Set `HTTP_PROXY` / `HTTPS_PROXY` to a residential egress proxy |

More, including how to read logs and shell into the pod: [docs/DIPLOI.md](docs/DIPLOI.md#troubleshooting).

---

## Upgrading

```bash
# 1. bump the pin
sed -i 's/ARG UPSTREAM_VERSION=.*/ARG UPSTREAM_VERSION=v1.4.0/' Dockerfile Dockerfile.dev

# 2. verify the tag exists and is multi-arch before you push
docker manifest inspect ghcr.io/ibuhub/aistudio-to-api:v1.4.0 | grep architecture

# 3. tag a release; consumers move by changing the #vX.Y.Z in their diploi.yaml
git commit -am "Upstream v1.4.0" && git tag v1.1.0 && git push --follow-tags
```

Check [upstream releases](https://github.com/iBUHub/AIStudioToAPI/releases) for what changed.

---

## Licence and attribution

This repository is a packaging layer under **CC BY-NC 4.0**, matching the application it deploys.

The application — [**AIStudioToAPI**](https://github.com/iBUHub/AIStudioToAPI) by **Ellinav, iBenzene and bbbugg**, derived from *ais2api* by Ellinav — is licensed **CC BY-NC 4.0**. **Non-commercial use only.** Deploying it on Diploi does not change that. See [NOTICE](NOTICE).

Not affiliated with or endorsed by Google. Automating a Google account may violate Google's Terms of Service, and the account you sign in with is the one that bears the consequences. Use an account you can afford to lose.

---

## Links

- Upstream project — <https://github.com/iBUHub/AIStudioToAPI>
- Upstream image — <https://github.com/iBUHub/AIStudioToAPI/pkgs/container/aistudio-to-api>
- Diploi docs — <https://docs.diploi.com>
- `diploi.yaml` reference — <https://docs.diploi.com/reference/diploi-yaml>
- Camoufox — <https://github.com/daijro/camoufox>
