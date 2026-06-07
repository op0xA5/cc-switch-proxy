# cc-switch-proxy Integration Guide

This document describes the process contract between a host application and
`cc-switch-proxy`.

The current binary is Codex-only. The local client protocol is always Codex
over OpenAI Responses-compatible endpoints. Upstream provider protocol is
selected from cc-switch provider metadata.

## Command Line

```text
cc-switch-proxy --version [--json]
cc-switch-proxy [-v|--verbose] --listen <addr:port> --provider <provider-id> [--model <model-id>] [--base-url <url>]
```

Arguments:

| Argument | Required | Description |
| --- | --- | --- |
| `--version` | no | Print version and capability metadata, then exit. Use `--json` for machine-readable metadata. |
| `--json` | no | With `--version`, print JSON. Without `--version`, it is also treated as a capability query. |
| `--help`, `-h` | no | Print usage text, then exit. |
| `--listen <addr:port>` | no | Local listen socket. Default is `127.0.0.1:0`. Port `0` asks the OS to choose a free port. |
| `--provider <id>` | yes | Provider id from `providerCatalog.providers[].id`, unless provided by environment. |
| `--model <id>` | no | Upstream model id. Defaults to provider `defaultModel`, then the first listed model. |
| `--base-url <url>` | no | Override provider upstream base URL. Defaults to provider `baseUrl`. |
| `-v`, `--verbose` | no | Enable stderr diagnostics, including masked provider config and upstream forwarding details. |

Environment fallbacks:

| Primary env | Alias | Maps to |
| --- | --- | --- |
| `CC_SWITCH_PROXY_PROVIDER` | `CC_SWITCH_PROVIDER` | `--provider` |
| `CC_SWITCH_PROXY_MODEL` | `CC_SWITCH_MODEL` | `--model` |
| `CC_SWITCH_PROXY_BASE_URL` | `CC_SWITCH_BASE_URL` | `--base-url` |
| `CC_SWITCH_PROXY_API_KEY` | `CC_SWITCH_API_KEY` | Upstream provider API key |

Precedence:

1. CLI argument.
2. Primary environment variable.
3. Alias environment variable.
4. Provider catalog default.

`CC_SWITCH_PROXY_API_KEY` / `CC_SWITCH_API_KEY` is never read from CLI. Keep
secrets in the process environment. The proxy maps this key into the config
fields upstream cc-switch adapters already read, such as `apiKey`, `api_key`,
`OPENAI_API_KEY`, `ANTHROPIC_API_KEY`, `GEMINI_API_KEY`, and
`OPENROUTER_API_KEY`.

Stdout/stderr contract:

- `--version --json` writes one JSON object to stdout and exits.
- Normal startup writes one JSON object to stdout after the TCP listener is
  bound, then keeps running.
- Diagnostics and upstream logs go to stderr only.
- Do not parse stderr for control flow.

## `--version --json`

`cc-switch-proxy --version --json` is a capability report. The host should use
it to render provider/model/reasoning settings and to generate Codex config.

Example shape:

```json
{
  "schemaVersion": 1,
  "ccSwitch": {
    "version": "3.16.1",
    "commit": "25951d8",
    "buildTime": "2026-06-06T06:14:36Z"
  },
  "proxy": {
    "name": "cc-switch-proxy",
    "version": "0.1.0",
    "clients": ["codex"],
    "status": "headless_proxy"
  },
  "client": {
    "codex": {
      "wireApi": "responses",
      "configProviderId": "cc-switch-proxy",
      "baseUrlTemplate": "http://127.0.0.1:{port}/v1",
      "configKeys": ["model", "model_provider", "model_reasoning_effort"]
    }
  },
  "reasoning": {
    "kinds": ["none", "toggle", "effort"],
    "canonicalValues": ["off", "minimal", "low", "medium", "high", "xhigh"],
    "codexConfigKey": "model_reasoning_effort"
  },
  "providerCatalog": {
    "generatedAt": "2026-06-06T06:14:36.837Z",
    "source": "src/config/codexProviderPresets.ts",
    "sourceBytes": 36129,
    "providerCount": 51,
    "providers": []
  }
}
```

JSON Schema:

```json
{
  "$schema": "https://json-schema.org/draft/2020-12/schema",
  "type": "object",
  "required": ["schemaVersion", "ccSwitch", "proxy", "client", "reasoning", "providerCatalog"],
  "additionalProperties": true,
  "properties": {
    "schemaVersion": { "type": "integer", "const": 1 },
    "ccSwitch": {
      "type": "object",
      "required": ["version", "commit", "buildTime"],
      "additionalProperties": true,
      "properties": {
        "version": { "type": "string" },
        "commit": { "type": "string" },
        "buildTime": { "type": "string" }
      }
    },
    "proxy": {
      "type": "object",
      "required": ["name", "version", "clients", "status"],
      "additionalProperties": true,
      "properties": {
        "name": { "type": "string" },
        "version": { "type": "string" },
        "clients": { "type": "array", "items": { "type": "string" } },
        "status": { "type": "string" }
      }
    },
    "client": {
      "type": "object",
      "required": ["codex"],
      "additionalProperties": true,
      "properties": {
        "codex": {
          "type": "object",
          "required": ["wireApi", "configProviderId", "baseUrlTemplate", "configKeys"],
          "additionalProperties": true,
          "properties": {
            "wireApi": { "type": "string", "const": "responses" },
            "configProviderId": { "type": "string" },
            "baseUrlTemplate": { "type": "string" },
            "configKeys": { "type": "array", "items": { "type": "string" } }
          }
        }
      }
    },
    "reasoning": {
      "type": "object",
      "required": ["kinds", "canonicalValues", "codexConfigKey"],
      "additionalProperties": true,
      "properties": {
        "kinds": {
          "type": "array",
          "items": { "enum": ["none", "toggle", "effort"] }
        },
        "canonicalValues": {
          "type": "array",
          "items": { "enum": ["off", "minimal", "low", "medium", "high", "xhigh"] }
        },
        "codexConfigKey": { "type": "string", "const": "model_reasoning_effort" }
      }
    },
    "providerCatalog": {
      "type": "object",
      "required": ["source", "sourceBytes", "providerCount", "providers"],
      "additionalProperties": true,
      "properties": {
        "generatedAt": { "type": "string" },
        "source": { "type": "string" },
        "sourceBytes": { "type": "integer" },
        "providerCount": { "type": "integer" },
        "providers": {
          "type": "array",
          "items": { "$ref": "#/$defs/provider" }
        }
      }
    }
  },
  "$defs": {
    "provider": {
      "type": "object",
      "required": ["id", "name", "apiFormat", "models"],
      "additionalProperties": true,
      "properties": {
        "id": { "type": "string" },
        "name": { "type": "string" },
        "category": { "type": ["string", "null"] },
        "apiFormat": { "type": "string" },
        "baseUrl": { "type": ["string", "null"] },
        "defaultModel": { "type": ["string", "null"] },
        "models": {
          "type": "array",
          "items": { "$ref": "#/$defs/model" }
        },
        "ccSwitchReasoning": { "type": ["object", "null"] }
      }
    },
    "model": {
      "type": "object",
      "required": ["id", "reasoning"],
      "additionalProperties": true,
      "properties": {
        "id": { "type": "string" },
        "displayName": { "type": ["string", "null"] },
        "contextWindow": { "type": ["integer", "null"] },
        "reasoning": { "$ref": "#/$defs/modelReasoning" }
      }
    },
    "modelReasoning": {
      "type": ["object", "null"],
      "required": ["kind", "default", "options", "effectiveLevel"],
      "additionalProperties": true,
      "properties": {
        "kind": { "enum": ["none", "toggle", "effort"] },
        "default": { "type": ["string", "null"] },
        "options": {
          "type": "array",
          "items": { "type": "string" }
        },
        "effectiveLevel": { "type": "boolean" }
      }
    }
  }
}
```

Compatibility rules:

- Treat unknown fields as forward-compatible additions.
- Branch on `schemaVersion` before assuming field semantics.
- Use provider ids and model ids exactly as returned. Do not normalize case.
- A provider with no models can be displayed but cannot be selected until the
  host supplies an explicit model.

## Startup JSON

After normal startup, the proxy writes one JSON object to stdout:

```json
{
  "status": "listening",
  "client": "codex",
  "provider": "deepseek",
  "model": "deepseek-v4-flash",
  "address": "127.0.0.1",
  "port": 59114,
  "baseUrl": "http://127.0.0.1:59114/v1",
  "healthUrl": "http://127.0.0.1:59114/health"
}
```

JSON Schema:

```json
{
  "$schema": "https://json-schema.org/draft/2020-12/schema",
  "type": "object",
  "required": ["status", "client", "provider", "model", "address", "port", "baseUrl", "healthUrl"],
  "additionalProperties": true,
  "properties": {
    "status": { "type": "string", "const": "listening" },
    "client": { "type": "string", "const": "codex" },
    "provider": { "type": "string" },
    "model": { "type": ["string", "null"] },
    "address": { "type": "string" },
    "port": { "type": "integer", "minimum": 1, "maximum": 65535 },
    "baseUrl": { "type": "string" },
    "healthUrl": { "type": "string" }
  }
}
```

Host startup sequence:

1. Pick a provider and model from `--version --json`.
2. Start `cc-switch-proxy` with `--listen 127.0.0.1:0`.
3. Read exactly one line from stdout and parse it as startup JSON.
4. Optionally poll `healthUrl` until it returns HTTP 200.
5. Generate Codex config using `baseUrl`, `client.codex.wireApi`, and
   `client.codex.configProviderId`.
6. Start `codex app-server`.
7. Keep `cc-switch-proxy` alive for the lifetime of the Codex process.

## Codex `config.toml` And Auth Guidance

Codex user configuration lives at `~/.codex/config.toml` by default, or under
`$CODEX_HOME/config.toml` when `CODEX_HOME` is set. Project overrides can live
at `.codex/config.toml`, but they are only loaded for trusted projects.

For an embedded host, prefer a dedicated `CODEX_HOME` managed by the host. This
keeps generated proxy settings isolated from the user's personal Codex config.

Generate these fields from `--version --json` and startup JSON:

```toml
model = "<selected-model-id>"
model_provider = "cc-switch-proxy"

[model_providers.cc-switch-proxy]
name = "CC Switch Proxy"
base_url = "http://127.0.0.1:<proxy-port>/v1"
wire_api = "responses"
```

Mapping:

| Codex config key | Source |
| --- | --- |
| `model` | selected `providerCatalog.providers[].models[].id`, or selected explicit model |
| `model_provider` | `client.codex.configProviderId` |
| `[model_providers.<id>]` | `<id>` is `client.codex.configProviderId` |
| `name` | host-defined display name, for example `CC Switch Proxy` |
| `base_url` | startup JSON `baseUrl`; equivalent to `client.codex.baseUrlTemplate` with `{port}` replaced |
| `wire_api` | `client.codex.wireApi`, currently `responses` |
| `model_reasoning_effort` | selected reasoning option, following the rules below |

Do not put upstream provider credentials in Codex config. The upstream key
belongs to the `cc-switch-proxy` process environment:

```sh
CC_SWITCH_API_KEY=...
```

Do not set `env_key`, `requires_openai_auth`, or `[model_providers.*.auth]`
for the local `cc-switch-proxy` provider unless a future proxy version adds
local authentication. When no auth fields are present, Codex treats the custom
provider as not requiring local authentication.

The public Codex manual documents `auth.json` or OS credential storage for
Codex login cache. It does not document `auth.toml` as a stable integration
surface. A host should not generate or mutate `auth.toml` for this proxy
integration.

If the host uses a dedicated `CODEX_HOME` and the target Codex build requires
an API-key login record before starting `codex app-server`, the host may seed a
placeholder `auth.json` in that private `CODEX_HOME`:

```json
{
  "auth_mode": "apikey",
  "OPENAI_API_KEY": "sk-cc-switch-proxy"
}
```

Use this only as a local Codex bootstrap placeholder:

- Do not write this into the user's global `~/.codex/auth.json`.
- Do not store the upstream provider key here.
- Keep upstream credentials in the `cc-switch-proxy` process environment.
- Treat the exact `auth.json` shape as a Codex implementation detail, not a
  public stable schema.
- Prefer no Codex auth file at all when the active custom provider works
  without local authentication.

With this placeholder, Codex may send `Authorization: Bearer
sk-cc-switch-proxy` to the local proxy. `cc-switch-proxy` currently ignores
client-to-proxy auth and uses only its own upstream provider environment
variables.

## Reasoning And `model_reasoning_effort`

Codex exposes `model_reasoning_effort` as the config key for models that
support reasoning effort. `cc-switch-proxy --version --json` normalizes
provider/model reasoning into:

```json
{
  "kind": "effort",
  "default": "high",
  "options": ["minimal", "low", "medium", "high", "xhigh"],
  "effectiveLevel": true
}
```

Display rules:

| `reasoning.kind` | UI behavior | Codex config behavior |
| --- | --- | --- |
| `none` | Hide reasoning selector. | Omit `model_reasoning_effort`. |
| `toggle` | Show Off/On. Use `default` or the first non-`off` option for On. | For On, write `model_reasoning_effort = "<on-value>"`. For Off, omit `model_reasoning_effort`. |
| `effort` | Show a selector with `options` in returned order. | Write `model_reasoning_effort = "<selected-option>"`, unless selected option is `off`, in which case omit it. |

Use `reasoning.default` as the initial selected value when it is present in
`reasoning.options`. Otherwise use:

1. `high` if present.
2. `medium` if present.
3. The first non-`off` option.
4. Off / no config if no non-`off` option exists.

`effectiveLevel` tells the host whether the options represent real graded
effort levels:

- `true`: present as a level selector such as Minimal, Low, Medium, High,
  XHigh.
- `false`: present as provider-specific behavior. For `toggle`, use Off/On
  rather than implying a graded level.

Recommended labels:

| Canonical value | Suggested UI label |
| --- | --- |
| `off` | Off |
| `minimal` | Minimal |
| `low` | Low |
| `medium` | Medium |
| `high` | High |
| `xhigh` | Extra high |

Example for an effort model:

```toml
model = "openai/gpt-5.5"
model_reasoning_effort = "high"
model_provider = "cc-switch-proxy"

[model_providers.cc-switch-proxy]
name = "CC Switch Proxy"
base_url = "http://127.0.0.1:59114/v1"
wire_api = "responses"
```

Example for a non-reasoning model:

```toml
model = "ark-code-latest"
model_provider = "cc-switch-proxy"

[model_providers.cc-switch-proxy]
name = "CC Switch Proxy"
base_url = "http://127.0.0.1:59114/v1"
wire_api = "responses"
```

## Host Implementation Checklist

- Cache the `--version --json` result by binary path and version, but refresh
  after replacing the binary.
- Render providers from `providerCatalog.providers`.
- Render models from `provider.models`; use `defaultModel` as initial choice
  when present.
- Render reasoning from the selected model's `reasoning`.
- Start proxy with `--listen 127.0.0.1:0`.
- Read startup JSON from stdout and keep stderr separate for logs.
- Write Codex config into a host-owned `CODEX_HOME` when possible.
- Start `codex app-server` with that `CODEX_HOME`.
- Terminate `cc-switch-proxy` when the Codex session ends.
