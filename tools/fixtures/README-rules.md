# Rules fixtures (Phase 2)

Hallpass rules are a **single JSON document** (`RulesURL`), not one rule per line like `list.txt`. The threat **list** stays `list.txt`; **rules** add allows, denials, audits, and DNS exceptions on top of feed-generated rules.

## Cookbook hosting

Publish beside the existing list on **prod** or use the **dev** worker (same files, safe to break for Hallpass testing):

| URL | File |
|-----|------|
| `https://cookbook.oldsalt.zone/rules.json` | `cookbook-rules.json` (this folder) |
| `https://cookbook.oldsalt.zone/rules.json.sha256` | hex SHA-256 of `rules.json` (same pattern as `list.txt.sha256`) |
| `https://cookbook-dev.oldsalt.zone/rules.json` | dev bucket (see [cookbook `dev/README.md`](https://github.com/just-an-oldsalt/cookbook/blob/main/dev/README.md)) |
| `https://cookbook-dev.oldsalt.zone/rules.json.sha256` | dev SHA sidecar |

```sh
RULES=tools/fixtures/cookbook-rules.json
shasum -a 256 "$RULES" | awk '{print $1}' > /tmp/rules.json.sha256
# upload rules.json and rules.json.sha256 to cookbook static host
```

MDM example (alongside list keys):

```xml
<key>RulesURL</key>
<string>https://cookbook.oldsalt.zone/rules.json</string>
<key>RulesSHA256URL</key>
<string>https://cookbook.oldsalt.zone/rules.json.sha256</string>
```

## What `cookbook-rules.json` exercises

1. **Connection allow** — `346JJCHZP7:com.apple.Terminal` → `198.51.100.0/24` should override feed **silent_deny** on that CIDR when the list blocks TEST-NET.
2. **DNS domain deny + hostname allow** — `rules-test.oldsalt.zone` sinkholed; `api.rules-test.oldsalt.zone` still resolves (Workshop-style exception).
3. **Audit** — outbound TCP 443 to `rules-test.oldsalt.zone` logged, never blocked.

Adjust signing IDs and names to match your test host. Regenerate SHA after any edit.

## Local dev (no cookbook)

Use `tools/list-server.py` with a copy of `cookbook-rules.json` in the served directory and point `RulesURL` at `http://127.0.0.1:8765/rules.json`.