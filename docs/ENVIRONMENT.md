# Environment variables

Every variable AIStudioToAPI reads, its default, and whether this Diploi component sets it for you.

**Legend for the "Diploi" column**

| Mark | Meaning |
|---|---|
| **param** | Editable in the dashboard — declared under `parameterGroups` in `diploi.yaml` |
| **fixed** | Pinned to a Diploi-correct value under `environmentVariables` |
| — | Not set; the application default applies. Add it under `environmentVariables` if you need it |

To add or change anything: edit `diploi.yaml`, commit, push, then click **Apply changes** in the Diploi dashboard. Editing a **param** value only takes a dashboard change and a restart.

---

## Server

| Variable | Default | Diploi | Notes |
|---|---|---|---|
| `PORT` | `7860` | fixed `7860` | Must match `hosts[].port` in `diploi.yaml` and `containerPort` in the Helm template. Change all three together or the ingress points at nothing. |
| `HOST` | `0.0.0.0` | fixed `0.0.0.0` | Leave it. Binding to `127.0.0.1` makes the pod unreachable. |
| `NODE_ENV` | — | fixed `production` | Only effect in the app: `production` loads `.env`, anything else loads `.env.development`. Not a performance switch. |
| `WS_PORT` | `9998` | — | **Deprecated.** The internal websocket port is fixed at 9998 and is not configurable in current versions. |

## Authentication and access

| Variable | Default | Diploi | Notes |
|---|---|---|---|
| `API_KEYS` | `123456` | **param** — random 32-char secret | Comma-separated. Sent as `Authorization: Bearer <key>` (OpenAI/Anthropic style), `x-api-key`, or `?key=` (Gemini style). **Never leave the default reachable from the internet.** |
| `WEB_CONSOLE_USERNAME` | empty | **param** — `admin` | Optional. If both username and password are set, both are required. |
| `WEB_CONSOLE_PASSWORD` | empty | **param** — random 24-char secret | If only the password is set, the login page asks for the password alone. If neither is set, the console falls back to accepting any value from `API_KEYS`. |
| `INITIAL_AUTH_INDEX` | `0` | fixed `0` | Which `auth-N.json` to load at startup. |

## Security

| Variable | Default | Diploi | Notes |
|---|---|---|---|
| `SECURE_COOKIES` | `false` | fixed `true` (prod) / `false` (dev image) | Diploi terminates TLS at the ingress, so the session cookie must be `Secure`. **Over a plain-HTTP port-forward, `true` makes console login fail silently** — the browser accepts the login and drops the cookie. Set `false` while port-forwarding. |
| `RATE_LIMIT_MAX_ATTEMPTS` | `5` | fixed `5` | Failed console logins allowed per window. `0` disables rate limiting — not recommended. |
| `RATE_LIMIT_WINDOW_MINUTES` | `15` | fixed `15` | Window length in minutes. |

## Browser

| Variable | Default | Diploi | Notes |
|---|---|---|---|
| `CAMOUFOX_EXECUTABLE_PATH` | auto-detected per OS | fixed `/app/camoufox-linux/camoufox` | Absolute or relative. Auto-detection resolves to `camoufox-linux/`, `camoufox/` (Windows) or `camoufox-macos/` under the working directory. |
| `MAX_CONTEXTS` | `1` | **param** — `1` | Google accounts kept warm at once. Warm accounts switch instantly. ~700 MB for 1, ~950 MB for 2, ~1.1 GB for 3. `0` = unlimited — do not use `0` on a memory-capped deployment. |
| `CAMOUFOX_VERSION` | `135.0.1-beta.24` | — | Only read by `npm run setup-auth` when downloading the browser. Irrelevant in the image. |
| `CAMOUFOX_URL` | — | — | Direct zip URL, bypasses GitHub release resolution. Also a build arg on the upstream Dockerfile. |

## Request handling

| Variable | Default | Diploi | Notes |
|---|---|---|---|
| `STREAMING_MODE` | `real` | **param** — **`fake`** | See the note below — this component overrides the application default. |

> ### `STREAMING_MODE` — why this component defaults to `fake`
>
> `real` passes Google's SSE stream straight through. `fake` buffers the whole
> reply, then replays it to the client as a normal SSE stream. Either way the
> client sees `data:` chunks and `[DONE]`; only time-to-first-token differs.
>
> **Tested against a live AI Studio Build account, `real` failed and `fake`
> worked.** Every streamed request returned:
>
> ```json
> {"error":{"code":403,"message":"Proxy browser error: Google API returned error:
>  403 PERMISSION_DENIED ... \"The caller does not have permission\""}}
> ```
>
> Reproducible across `gemini-2.5-flash` and `gemini-2.5-pro`, while
> non-streaming requests on the same session succeeded every time. Switching to
> `fake` made streaming work immediately.
>
> That matters because most OpenAI-compatible clients send `stream: true` by
> default — with `real`, a fresh deployment looks broken on the first request.
> So this component ships `fake`.
>
> **Caveat: one account, one point in time.** Whether `real` works may depend on
> the account's AI Studio Build entitlements or on upstream changes. If yours
> supports `real`, switch it in the dashboard and get faster first tokens.
> `fake` costs you nothing but latency, and it always works.
| `MAX_RETRIES` | `3` | fixed `3` | Retries per failed request. |
| `RETRY_DELAY` | `2000` | fixed `2000` | Milliseconds between retries. |
| `STREAM_TIMEOUT_MS` | `60000` | fixed `60000` | Max gap between streamed chunks. Ceiling 300000. |
| `FAKE_STREAM_TIMEOUT_MS` | `300000` | fixed `300000` | Total timeout for buffered/non-streaming responses. Ceiling 300000. |
| `SAFETY_SETTINGS_THRESHOLD` | `OFF` | fixed `OFF` | Applied only when the incoming request carries no `safetySettings`. One of `HARM_BLOCK_THRESHOLD_UNSPECIFIED`, `BLOCK_LOW_AND_ABOVE`, `BLOCK_MEDIUM_AND_ABOVE`, `BLOCK_ONLY_HIGH`, `BLOCK_NONE`, `OFF`. |

## Feature forcing

Each overrides the corresponding per-request client setting for **every** request. All default to `false`, all fixed to `false` here.

| Variable | Effect when `true` |
|---|---|
| `FORCE_THINKING` | thinking mode always on |
| `FORCE_WEB_SEARCH` | web search always attached |
| `FORCE_CODE_EXECUTION` | code execution always attached |
| `FORCE_URL_CONTEXT` | URL context always attached |

## Account rotation

| Variable | Default | Diploi | Notes |
|---|---|---|---|
| `SWITCH_ON_USES` | `40` | **param** — `40` | Rotate to the next account after N requests. `0` disables usage-based rotation. |
| `FAILURE_THRESHOLD` | `3` | **param** — `3` | Rotate after N consecutive failures. `0` disables failure-based rotation. |
| `IMMEDIATE_SWITCH_STATUS_CODES` | `429,503` | fixed `429,503` | Upstream status codes that trigger an immediate switch. Empty disables. |
| `ENABLE_AUTH_UPDATE` | `true` | fixed `true` | Refresh `auth-N.json` after each successful login/switch and every 24 h. Keeps sessions alive; requires a writable auth directory (this component provides one). |

## Statistics and UI

| Variable | Default | Diploi | Notes |
|---|---|---|---|
| `ENABLE_USAGE_STATS` | `true` | fixed `true` | When `false`, stats are neither read nor written and `/api/usage-stats` returns an empty payload. |
| `CHECK_UPDATE` | `true` | fixed `true` | Console pings the GitHub API for a newer release on page load. Set `false` in an air-gapped or egress-filtered deployment. |
| `ICON_URL` | `/AIStudio_logo.svg` | — | Custom favicon. Any format, any size, or an external URL. |
| `VERSION` | from `package.json` | — | Overrides the version string shown in the console. Set as a build arg upstream. |

## Logging

| Variable | Default | Diploi | Notes |
|---|---|---|---|
| `LOG_LEVEL` | `INFO` | **param** — `INFO` | `INFO` or `DEBUG`. `DEBUG` is verbose — it logs browser automation steps. Useful when the VNC login misbehaves. |
| `TZ` | system | **param** — `UTC` | IANA name, e.g. `Asia/Kolkata`, `America/New_York`. Affects log timestamps and displayed times. |

## Outbound proxy

| Variable | Default | Diploi | Notes |
|---|---|---|---|
| `HTTP_PROXY` | empty | **param** — empty | e.g. `http://user:pass@host:port`. Set this when the deployment cannot reach Google directly, or when Google blocks sign-in from the datacenter IP. |
| `HTTPS_PROXY` | empty | **param** — empty | Normally the same value as `HTTP_PROXY`. |
| `NO_PROXY` | empty | **param** — empty | Comma-separated bypass list. `localhost`, `127.0.0.1` and `0.0.0.0` are always bypassed automatically — only add extra hosts here. |

## Setup-script variables (CLI only)

Read exclusively by `npm run setup-auth` / `setup-auth-batch` / `save-auth` when generating session files on your own machine. **None of these are used by the server**, and none belong in a Diploi deployment.

| Variable | Purpose |
|---|---|
| `SETUP_AUTH_EMAIL`, `SETUP_AUTH_PASSWORD` | credentials to type into the Google sign-in form |
| `SETUP_AUTH_TOTP_SECRET` | TOTP secret for 2FA |
| `SETUP_AUTH_RECOVERY_EMAIL` | recovery address, for the "verify it's you" prompt |
| `SETUP_AUTH_NON_INTERACTIVE` | run without prompts |
| `SETUP_AUTH_HEADLESS` | run the browser headless |
| `SETUP_AUTH_ACCOUNT` | which account slot to write |
| `SETUP_AUTH_LANG` | UI language for the sign-in flow |
| `SETUP_AUTH_LOGIN_TIMEOUT_MS` | login timeout |
| `SETUP_AUTH_DEBUG_UI` | keep the browser visible for debugging |
| `SETUP_AUTH_BATCH_CSV` | CSV of accounts for batch setup |
| `SETUP_AUTH_BATCH_ACCOUNTS` | inline account list |
| `SETUP_AUTH_BATCH_DELAY_MS` | delay between batch logins |
| `SETUP_AUTH_BATCH_CONTINUE_ON_ERROR` | keep going after a failed account |
| `SETUP_AUTH_BATCH_LANG` | batch UI language |
| `AUTO_FILL_EMAIL`, `AUTO_FILL_PWD` | legacy aliases for `SETUP_AUTH_EMAIL` / `SETUP_AUTH_PASSWORD` |

Putting a Google password in a deployment's environment gains you nothing — the server never reads these.

---

## Variables injected by Diploi

Set by the platform, not by you. Available to the container:

| Variable | Contents |
|---|---|
| `APP_PUBLIC_URL` | public hostname of the `app` host |
| `STAGE` | `development`, `staging` or `production` |

`${DIPLOI_NAMESPACE}` is available for interpolation inside `diploi.yaml` (useful for in-cluster service addresses). `${generate-random-password:N}` generates a secret on first launch — this component uses it for `API_KEYS` and `WEB_CONSOLE_PASSWORD`.

---

## Changing configuration

**On Diploi**

```bash
# structural change (new variable, changed pin)
$EDITOR diploi.yaml
git commit -am "Set FORCE_THINKING=true" && git push
# then: Dashboard -> Apply changes
```

A value already declared as a **param** needs no commit — edit it in the dashboard and restart the component.

**Locally**

```bash
cp .env.example .env
$EDITOR .env
docker compose up -d --force-recreate
```

**Verify what the running process actually sees**

```bash
# Diploi (via the CLI, once you have a shell)
env | grep -E 'API_KEYS|MAX_CONTEXTS|SECURE_COOKIES|STREAMING_MODE'

# Docker
docker exec aistudio-to-api env | sort
```
