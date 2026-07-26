# AGENTS.md

Machine-facing operating guide for AIStudioToAPI on Diploi. Written for autonomous coding agents (Claude Code, Codex, Cursor, Copilot Workspace, Devin, or any tool-using LLM).

Humans: read [README.md](README.md) instead — same material, prose form.

---

## 0. Facts you must not re-derive

Treat this block as ground truth. Do not "verify" it by guessing; verify only with the commands given.

```yaml
repo_type:           diploi-component        # NOT a deployable project; NOT a fork
contains_app_source: false                   # packaging only — manifest, Dockerfiles, helm, docs
upstream_repo:       https://github.com/iBUHub/AIStudioToAPI
upstream_image:      ghcr.io/ibuhub/aistudio-to-api:v1.3.5
upstream_arch:       [linux/amd64, linux/arm64]
upstream_license:    CC-BY-NC-4.0            # NON-COMMERCIAL ONLY

port:                7860                    # the ONLY port to publish
internal_ports:      [9998, 6080, 5901]      # bind 0.0.0.0 (NOT loopback) — never publish.
                                             # 5901 is x11vnc with -nopw: no password.
health_endpoint:     GET /health             # unauthenticated, 200 when the process is up
vnc_path:            /vnc                    # websocket upgrade, proxied through 7860

browser:             camoufox 135.0.1-beta.24    # ~707 MB download if installing from source
browser_path:        /app/camoufox-linux/camoufox
image_size:          ~1.0 GB compressed, ~2 GB unpacked
playwright:          1.59.1                  # exact pin, not a range
node:                24

state_paths:
  auth:              /app/configs/auth/auth-N.json   # Playwright storage state per Google account
  stats:             /app/data/usage-stats.jsonl
auth_via_env:        false                   # THERE IS NO ENV-VAR AUTH. File-based only.
```

### Five mistakes agents make on this repo

1. **Assuming auth can be injected via an environment variable.** It cannot. `AuthSource` reads `path.join(process.cwd(), "configs", "auth")` and nothing else. Any plan that sets a `GOOGLE_*` or `AUTH_JSON` variable is wrong.
2. **Adding application source code here.** This repo is a packaging layer. Fixes to the proxy itself belong upstream.
3. **Changing `strategy: Recreate` to `RollingUpdate`.** Two pods corrupt the shared auth directory and the Camoufox profile lock.
4. **Adding a liveness probe.** It restarts the pod during browser init and account switches, and never converges.
5. **Treating first launch as broken because API calls 401/500.** Expected. The deployment starts with no Google account bound; a human must complete the `/auth` VNC login once. You cannot do this step.

### What you cannot do

The `/auth` flow requires a human to pass Google's sign-in (password, 2FA, device checks) inside a live browser. **Do not attempt to automate it, and do not ask the user for their Google password.** Instead: deploy, verify `/health`, then hand off with the instructions in §5.

---

## 1. Repository map

```
diploi.yaml                    type: component — hosts, storage, parameterGroups, environmentVariables, images
Dockerfile                     FROM ghcr.io/ibuhub/aistudio-to-api:${UPSTREAM_VERSION}  (production)
Dockerfile.dev                 same base + LOG_LEVEL=DEBUG, SECURE_COOKIES=false        (development)
.diploi/icon.svg               dashboard icon
.diploi/helm/app.yaml          Deployment — persistent volume, /dev/shm, readiness probe
.diploi/helm/app-service.yaml  ClusterIP on 7860
.diploi/helm/app-ingress.yaml  Traefik ingress + TLS
.dipignore                     excluded when Diploi copies this into a user project repo
compose.yaml                   local run; NOT used by Diploi
.env.example                   local config; NOT used by Diploi
examples/project/              a complete project repo, ready to copy
docs/DEPENDENCIES.md           full dependency inventory + install commands
docs/ENVIRONMENT.md            every environment variable
docs/LOCAL.md                  docker / compose / from-source
docs/DIPLOI.md                 deploy walkthrough + troubleshooting
```

### Component vs project — get this right before editing

```
user's project repo                this repo (component)
├── diploi.yaml  ─── package: ───▶ diploi.yaml
└── .github/workflows/Build.yaml    Dockerfile, .diploi/helm/
```

A component is a package. A project references it by URL + git tag and is what actually deploys. If a task says "deploy this", you are creating or editing the **project** repo, not this one.

---

## 2. Task: deploy for a user

Preconditions: user has a Diploi account; `gh` is authenticated.

```bash
# 1. Scaffold the project repo (two files, nothing else)
mkdir my-aistudio-api && cd my-aistudio-api
git init

BASE=https://raw.githubusercontent.com/Silver-kun/AIStudioToAPI-Diploi/main/examples/project
curl -fsSL -o diploi.yaml "$BASE/diploi.yaml"
mkdir -p .github/workflows
curl -fsSL -o .github/workflows/Build.yaml "$BASE/.github/workflows/Build.yaml"

# 2. Point at the component (pin a tag — never #main)
sed -i 's|https://github.com/OWNER/AIStudioToAPI-Diploi#v1.0.0|https://github.com/Silver-kun/AIStudioToAPI-Diploi#v1.0.0|' diploi.yaml

# 3. Verify before pushing
python3 -c "import yaml,sys; d=yaml.safe_load(open('diploi.yaml')); assert d['diploiVersion']=='v1.0'; assert d['components'][0]['package'].count('#')==1, 'pin a tag'; print('ok:', d['components'][0]['package'])"

# 4. Publish
git add -A && git commit -m "AIStudioToAPI on Diploi"
gh repo create my-aistudio-api --public --source=. --push
```

Then **stop and hand off**. The remaining steps are dashboard actions you cannot perform:

1. Create a project from the repo at <https://diploi.com>.
2. Add the four registry secrets from **Project → Settings → Registry** to the GitHub repo:
   `DIPLOI_REGISTRY_PROJECT`, `DIPLOI_REGISTRY_HOSTNAME`, `DIPLOI_REGISTRY_USERNAME`, `DIPLOI_REGISTRY_PASSWORD`.
   Without these the `Build Components` action fails at the push step.
3. Launch the stack.
4. Complete the `/auth` login (§5).

---

## 3. Task: verify a running deployment

Run in order. Each step isolates a different failure.

```bash
URL=https://deployment-url
KEY=api-key-from-dashboard

# A. process up? (no auth required)
curl -fsS "$URL/health" && echo "  <- process OK"

# B. API key accepted?
curl -fsS "$URL/v1/models" -H "Authorization: Bearer $KEY" >/dev/null && echo "  <- key OK"

# C. Google session actually bound? THIS is the real test.
curl -fsS "$URL/v1/chat/completions" \
  -H "Authorization: Bearer $KEY" -H 'Content-Type: application/json' \
  -d '{"model":"gemini-2.5-flash","messages":[{"role":"user","content":"reply with OK"}]}'
```

Interpretation:

| Result | Meaning | Action |
|---|---|---|
| A fails | pod not running / not ready | `diploi logs aistudio` |
| A ok, B 401 | wrong key | re-read `API_KEYS` from the dashboard |
| A+B ok, C fails | **no Google account bound** | hand off to §5 — not a bug |
| C ok | fully working | done |

**A and B pass with zero accounts bound.** Never report success on A+B alone.

```bash
diploi logs aistudio                              # stream logs
diploi exec aistudio "ls -la /app/configs/auth"   # expect auth-0.json
diploi exec aistudio "env | sort"
diploi status
```

---

## 4. Task: change configuration

Decide which path applies before editing anything.

**Path 1 — value is already a `parameterGroups` param.** No code change. Tell the user to edit it in the dashboard and restart.

Params: `API_KEYS`, `WEB_CONSOLE_USERNAME`, `WEB_CONSOLE_PASSWORD`, `MAX_CONTEXTS`, `STREAMING_MODE`, `SWITCH_ON_USES`, `FAILURE_THRESHOLD`, `TZ`, `LOG_LEVEL`, `HTTP_PROXY`, `HTTPS_PROXY`, `NO_PROXY`.

**Path 2 — anything else.** Edit `environmentVariables` in this repo's `diploi.yaml`, tag a release, and have the user bump the `#vX.Y.Z` in their project repo.

```yaml
environmentVariables:
  - identifier: FORCE_THINKING
    defaultValue: true
```

Complete variable reference, with defaults and which ones are safe to change: [docs/ENVIRONMENT.md](docs/ENVIRONMENT.md).

### Constraints — violating these breaks the deployment

| Rule | Why |
|---|---|
| `PORT`, `hosts[].port`, and `containerPort` must all stay equal | mismatch leaves the ingress pointing at nothing |
| Keep `SECURE_COOKIES=true` for HTTPS deployments | Diploi terminates TLS; a non-Secure cookie is a downgrade |
| Set `SECURE_COOKIES=false` only for plain-HTTP port-forwards | otherwise console login fails silently |
| Never publish 9998, 6080 or 5901 | they bind `0.0.0.0`, and 5901 is x11vnc with `-nopw` — reaching it means driving the logged-in browser |
| Keep `MAX_CONTEXTS` × ~250 MB + 700 MB under the memory limit | otherwise OOM-kill |
| Never commit `auth-*.json` | live Google session credential |

---

## 5. Task: hand off the Google login

You cannot do this. Emit these instructions verbatim:

> The deployment is up but has no Google account attached yet, so API calls will fail until you sign in once. This takes about a minute:
>
> 1. Open your deployment URL and log in with `WEB_CONSOLE_USERNAME` (`admin`) and `WEB_CONSOLE_PASSWORD`. Both are in the Diploi dashboard under the component's parameters — the password was randomly generated at launch.
> 2. Go to `/auth`. A live Firefox window appears in your browser.
> 3. Sign in to Google there, then open **AI Studio → Build** and let it load.
> 4. Click **Save** in the toolbar above that window.
> 5. Repeat for more accounts if you want automatic rotation on quota errors.
>
> The session is stored on a persistent volume, so restarts and redeploys will not undo this.

If Google keeps challenging the sign-in from the datacenter IP, offer these in order: (a) set `HTTP_PROXY`/`HTTPS_PROXY` to a residential proxy; (b) run `npm run setup-auth` locally per [docs/LOCAL.md](docs/LOCAL.md#3-from-source) and upload the resulting `auth-0.json` from the console.

**Never ask for the user's Google password.** Never put it in a config file, an env var, or a deployment.

---

## 6. Task: upgrade the upstream version

```bash
NEW=v1.4.0

# 1. The tag must exist AND be multi-arch — Diploi builds on arm64.
docker manifest inspect ghcr.io/ibuhub/aistudio-to-api:$NEW | grep -c '"architecture": "arm64"'
# must print >= 1, otherwise STOP

# 2. Bump all three pins together
sed -i "s|ARG UPSTREAM_VERSION=.*|ARG UPSTREAM_VERSION=$NEW|" Dockerfile Dockerfile.dev
sed -i "s|image: ghcr.io/ibuhub/aistudio-to-api:.*|image: ghcr.io/ibuhub/aistudio-to-api:$NEW|" compose.yaml
grep -rn "aistudio-to-api:" Dockerfile Dockerfile.dev compose.yaml docs/ README.md

# 3. Check for new/renamed variables against docs/ENVIRONMENT.md
#    https://github.com/iBUHub/AIStudioToAPI/blob/main/.env.example

# 4. Release
git commit -am "Upstream $NEW" && git tag v1.1.0 && git push --follow-tags
```

Consumers move by editing the `#vX.Y.Z` in their own project `diploi.yaml`. Nothing auto-updates — that is deliberate.

---

## 7. Validation before any commit

```bash
# manifests parse
python3 -c "import yaml; [yaml.safe_load(open(f)) for f in ['diploi.yaml','compose.yaml','examples/project/diploi.yaml']]; print('yaml ok')"

# helm renders (templates use .Values.*, so lint via a dummy chart)
helm template t .diploi/helm --set enabled=true --set stage=production \
  --set images.app=test --set storage.data.hostPath=/tmp/x >/dev/null && echo "helm ok"

# port consistency across all three places
grep -rn "7860" diploi.yaml Dockerfile .diploi/helm/app.yaml | sed 's/^/  /'

# no secret ever committed
git ls-files | grep -Ei 'auth-[0-9]+\.json|\.env$' && echo "STOP: secret staged" || echo "clean"
```

---

## 8. Answering questions about this project

Route to the right file rather than reconstructing from memory:

| Question | File |
|---|---|
| what does X do, what is its default | [docs/ENVIRONMENT.md](docs/ENVIRONMENT.md) |
| what has to be installed, what version | [docs/DEPENDENCIES.md](docs/DEPENDENCIES.md) |
| how do I run it without Diploi | [docs/LOCAL.md](docs/LOCAL.md) |
| how do I deploy / why is it broken | [docs/DIPLOI.md](docs/DIPLOI.md) |
| what API shapes are supported | [README.md](README.md#what-you-get) |
| how does the app work internally | upstream `CLAUDE.md` in <https://github.com/iBUHub/AIStudioToAPI> |

### API surface — for generating client code

| Dialect | Endpoint | Auth header |
|---|---|---|
| OpenAI | `POST /v1/chat/completions`, `POST /v1/responses`, `GET /v1/models` | `Authorization: Bearer <key>` |
| Anthropic | `POST /v1/messages`, `POST /v1/messages/count_tokens` | `x-api-key: <key>` + `anthropic-version: 2023-06-01` |
| Gemini | `POST /v1beta/models/{model}:generateContent`, `:streamGenerateContent`, `GET /v1beta/models` | `?key=<key>` |

Model IDs are Gemini names: `gemini-2.5-pro`, `gemini-2.5-flash`, `gemini-3-flash-preview`, `gemini-3.1-pro-preview`, `imagen-4.0-generate-001`, … Call `GET /v1/models` for the live list rather than hardcoding one.

Pointing an existing SDK at a deployment:

```bash
export OPENAI_BASE_URL=https://<url>/v1        ANTHROPIC_BASE_URL=https://<url>
export OPENAI_API_KEY=<key>                    ANTHROPIC_API_KEY=<key>
```

---

## 9. Licence — check before recommending

The application is **CC BY-NC 4.0: non-commercial use only**, and it automates a Google account, which may violate Google's Terms of Service.

If a user describes a commercial deployment, say so plainly and point at the official [Gemini API](https://ai.google.dev/) instead. Do not help route production commercial traffic through this. Attribution to Ellinav, iBenzene and bbbugg must survive any redistribution — see [NOTICE](NOTICE).
