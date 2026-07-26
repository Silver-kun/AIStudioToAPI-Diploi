# Deploying on Diploi

The complete walkthrough: launch, first login, verification, operations, troubleshooting.

Assumes nothing beyond a Diploi account. Total time is a few minutes, most of it waiting for the image pull.

---

## What Diploi does with this repo

Worth understanding before you start, because it explains the two-repo structure.

This repository is a **component** (`type: component` in `diploi.yaml`). It is a reusable package, not a deployable project.

You create a separate **project** repository whose `diploi.yaml` references this component by URL and git tag. Diploi reads that project manifest, pulls this component, builds its `Dockerfile` in GitHub Actions, pushes the image to your project's registry, and renders `.diploi/helm/*` into your deployment's Kubernetes cluster.

```
your-project-repo                 this repo (the component)
├── diploi.yaml  ──── package: ──▶ diploi.yaml       manifest
└── .github/workflows/            ├── Dockerfile     what gets built
    └── Build.yaml                └── .diploi/helm/  what gets deployed
```

If you use the dashboard's **Create Repository** button, the project repo — including `Build.yaml` and its registry secrets — is generated for you. Option B below is for doing it by hand.

---

## Launch

### Option A — dashboard

1. **Create Project +**
2. **Pick Components** → **Custom component**, paste:
   ```
   https://github.com/Silver-kun/AIStudioToAPI-Diploi#v1.0.0
   ```
   The `#v1.0.0` is the git tag. Always pin a tag; `#main` will move under you.
3. **Pick Add-ons** → skip. This component needs no database.
4. **Create Repository** — Diploi generates the project repo and installs the registry secrets.
5. **Launch Stack.**

First launch pulls a ~1.0 GB image (~2 GB unpacked — the bundled browser dominates it). Expect a few minutes.

### Option B — build the project repo yourself

```bash
mkdir my-aistudio-api && cd my-aistudio-api
git init

BASE=https://raw.githubusercontent.com/Silver-kun/AIStudioToAPI-Diploi/main/examples/project

curl -fsSL -o diploi.yaml "$BASE/diploi.yaml"
mkdir -p .github/workflows
curl -fsSL -o .github/workflows/Build.yaml "$BASE/.github/workflows/Build.yaml"

sed -i 's|OWNER|Silver-kun|' diploi.yaml

git add -A
git commit -m "AIStudioToAPI on Diploi"
gh repo create my-aistudio-api --public --source=. --push
```

Then in the dashboard: create a project from the existing repo, and add these four secrets to the GitHub repo (copy them from **Project → Settings → Registry**):

```
DIPLOI_REGISTRY_PROJECT
DIPLOI_REGISTRY_HOSTNAME
DIPLOI_REGISTRY_USERNAME
DIPLOI_REGISTRY_PASSWORD
```

Without them the `Build Components` action fails at the push step and the deployment never gets an image.

---

## First login — the one manual step

The deployment starts with **no Google account attached**. It comes up in *account binding mode*: the console is reachable, `/health` is green, but every API call fails until you sign in once. This is inherent to the design — the whole product is a driven browser session, and only you can pass Google's sign-in.

**1. Get the console password.** Diploi generated it. Dashboard → your component → parameters → `WEB_CONSOLE_PASSWORD`. Same place for `API_KEYS`.

**2. Open the deployment URL** and log in with `WEB_CONSOLE_USERNAME` (`admin`) and that password.

**3. Go to `/auth`.** A live Firefox window renders in your browser over noVNC. It is a real browser running in the pod.

**4. Sign in to Google** inside that window. Use an account you are willing to risk (see the warning at the end).

**5. Open AI Studio → Build** in the same window and let the app finish loading.

**6. Click Save** in the toolbar above the VNC view. This writes `configs/auth/auth-0.json` to the persistent volume.

**7. Repeat** for more accounts. They land as `auth-1.json`, `auth-2.json`, … and rotate automatically per `SWITCH_ON_USES` and `FAILURE_THRESHOLD`.

**Sessions persist.** The component declares a 1 GiB volume mounted at `/app/configs/auth` and `/app/data`, so a restart or redeploy does not cost you the login. Without that volume — for example in a plain `docker run` with no `-v` — you would repeat this every restart.

### If you already have session files

Upload them from the console instead of doing the VNC flow: the account page accepts individual `auth-N.json` files or a zip bundle. Handy for moving a working deployment.

---

## Verify

```bash
URL=https://your-deployment-url
KEY=your-api-key-from-the-dashboard

# 1. process is alive — no auth required
curl -s "$URL/health"

# 2. key is accepted and models are listed
curl -s "$URL/v1/models" -H "Authorization: Bearer $KEY" | head -40

# 3. end-to-end through a real Google session
curl -s "$URL/v1/chat/completions" \
  -H "Authorization: Bearer $KEY" \
  -H 'Content-Type: application/json' \
  -d '{"model":"gemini-2.5-flash","messages":[{"role":"user","content":"reply with OK"}]}'
```

Step 3 is the only one that proves the account binding worked. Steps 1 and 2 pass even with no account attached.

---

## Operating it

### Logs

```bash
diploi logs aistudio          # 'aistudio' is the identifier from your diploi.yaml
```

Set `LOG_LEVEL=DEBUG` in the dashboard and restart to see browser automation detail. Revert afterwards — DEBUG is noisy.

### Shell

```bash
diploi exec aistudio "ls -la /app/configs/auth"
diploi exec aistudio "df -h /app/data"
diploi exec aistudio "env | sort"
```

### Status

```bash
diploi status
```

### Changing configuration

Values declared as **params** (`API_KEYS`, `WEB_CONSOLE_*`, `MAX_CONTEXTS`, `STREAMING_MODE`, `SWITCH_ON_USES`, `FAILURE_THRESHOLD`, `TZ`, `LOG_LEVEL`, the proxy trio) are edited in the dashboard and applied with a restart — no commit.

Anything else is a change to `diploi.yaml` in the component repo: edit, tag a new version, bump the `#vX.Y.Z` in your project repo, push, then **Apply changes**.

### Custom domain

`supportsAdditionalHosts` is enabled, so you can attach domains in the dashboard: <https://docs.diploi.com/deploying/custom-domain>. Keep `SECURE_COOKIES=true` — the ingress terminates TLS for custom domains too.

### Disk

The component asks for 1 GiB. A session file is a few hundred KB; `usage-stats.jsonl` grows slowly with traffic. If it ever fills, resize the deployment disk (<https://docs.diploi.com/deploying/resize-disk>) — **one-way, you cannot shrink it back** — or set `ENABLE_USAGE_STATS=false`.

---

## Troubleshooting

### Console login accepts the password and returns to the login page

`SECURE_COOKIES=true` over plain HTTP. The browser silently drops a `Secure` cookie on an insecure origin.

Use the HTTPS deployment URL. If you are deliberately on a plain-HTTP port-forward, set `SECURE_COOKIES=false` and restart.

### `no valid authentication sources` / every API call fails

No account bound. Do the `/auth` flow above. Confirm the file landed:

```bash
diploi exec aistudio "ls -la /app/configs/auth"
# expect auth-0.json
```

### The VNC screen is black or never connects

`/vnc` is a websocket upgrade proxied through port 7860. Check in order:

1. `diploi logs aistudio` — look for `[VNC:Xvfb]`, `[VNC:x11vnc]`, `[VNC:Proxy]` lines. `Not installed` means the image is wrong.
2. Reload the page. The session is torn down and rebuilt on each request to `/auth`.
3. Confirm you reached it over HTTPS — a mixed-content page blocks the `wss://` upgrade.

### Firefox starts, then dies immediately

`/dev/shm` too small. The Helm template mounts 512 MiB as an in-memory `emptyDir`; if you edited `.diploi/helm/app.yaml`, restore that volume. Under plain Docker, pass `--shm-size=1g`.

### Pod OOM-killed

`MAX_CONTEXTS` is too high for the deployment size. Each warm account costs roughly 250 MB beyond the first (~700 MB → ~950 MB → ~1.1 GB). Lower it to `1` or move to a larger deployment.

### Google blocks sign-in or asks for endless verification

Datacenter IPs are treated as suspicious. Options, best first:

1. Sign in from the VNC session once and let `ENABLE_AUTH_UPDATE=true` keep it alive.
2. Set `HTTP_PROXY` / `HTTPS_PROXY` to a residential egress proxy.
3. Generate `auth-N.json` locally with `npm run setup-auth` (see [LOCAL.md](LOCAL.md)) and upload it from the console.

### 429 / 503 from Google

Account quota. `IMMEDIATE_SWITCH_STATUS_CODES=429,503` rotates automatically — but rotation needs somewhere to rotate *to*. Add a second account and set `MAX_CONTEXTS=2` so the switch is instant instead of a cold re-login.

### Streaming responses truncate or hang

Set `STREAMING_MODE=fake` — the reply is buffered and replayed, which survives intermediaries that kill long-lived connections. Costs you time-to-first-token. Also check `STREAM_TIMEOUT_MS` (default 60000, ceiling 300000).

### Build fails in GitHub Actions

- Registry secrets missing or wrong — see Option B above.
- Upstream image tag does not exist:
  ```bash
  docker manifest inspect ghcr.io/ibuhub/aistudio-to-api:v1.3.5
  ```
- Non-arm64 base image. Diploi builds on `ubuntu-24.04-arm`; the upstream image is multi-arch, so this only bites if you swapped the base.

### Session lost after a redeploy

The volume is not mounted. Check `storage:` in `diploi.yaml` and the `subPath` mounts in `.diploi/helm/app.yaml`, then:

```bash
diploi exec aistudio "mount | grep -E 'configs/auth|/app/data'"
```

---

## Design notes

Choices in `.diploi/helm/app.yaml` that are deliberate — changing them will break things in non-obvious ways.

| Choice | Reason |
|---|---|
| `strategy: Recreate` | RollingUpdate briefly runs two pods. Both would open the same hostPath auth directory and the same Camoufox profile, corrupting the stored session. |
| Readiness probe, no liveness probe | Browser-context init and account switches are slow. A liveness probe would restart the pod mid-switch and never converge. |
| `terminationGracePeriodSeconds: 30` | Firefox needs time to flush session state; `ENABLE_AUTH_UPDATE` writes on shutdown. |
| `initContainer` reusing the app image | Creates `auth/` and `stats/` subPaths on the volume without pulling a second image. |
| `/dev/shm` as `emptyDir{medium: Memory}` | The only way to give a Kubernetes pod a large shared-memory segment. |
| Single host on 7860 | The APIs, the console and the noVNC websocket all share the port, so one ingress is enough. |

---

## Security

- **`auth-N.json` is a live Google session.** Anyone with the file is signed in as that account. It sits on the deployment volume; treat access to the deployment as access to the account.
- **Rotate `API_KEYS`** if a key leaks. Comma-separated, so you can add a new key and drop the old one without downtime.
- **Never commit a session file.** `.gitignore` blocks `auth-*.json`, `configs/auth/` and `auth/`, but a `git add -f` defeats that.
- **Keep the console behind its password.** It can download session files.
- **Use an expendable Google account.** Automating an account may violate Google's Terms of Service, and enforcement lands on the account you signed in with — not on this software.

---

## Links

- Diploi docs — <https://docs.diploi.com>
- `diploi.yaml` reference — <https://docs.diploi.com/reference/diploi-yaml>
- GitHub Action reference — <https://docs.diploi.com/reference/github-action>
- Diploi CLI — <https://docs.diploi.com/reference/diploi-cli>
- Custom domains — <https://docs.diploi.com/deploying/custom-domain>
- Upstream project — <https://github.com/iBUHub/AIStudioToAPI>
