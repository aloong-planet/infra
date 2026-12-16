# workers stack

Cloudflare Workers that run on a schedule and answer no request. Today there
are two, the download count Workers of agentshed and JustSnap. Each writes its
app's statistics file (agentshed ADR-0056, `docs/specs/download-count.md`;
aloong-planet-home's `docs/specs/justsnap-download-count.md`).

The stack runs through the `Terraform workers` workflow in the `production`
environment, and its state key is `workers/terraform.tfstate`. It deploys
with the `workers-deploy` token that the `apps` stack mints, read from apps'
state, never with the environment's Cloudflare token (`stacks/apps/README.md`,
"The Workers deploy token"). The one secret of the environment it binds to
its Workers is `RELEASES_READ_TOKEN` (below). The repository README covers how a
change ships, credentials and running locally.

## The download count Workers

`download-count.tf` deploys these for each app in `download_count_workers`,
`agentshed` and `justsnap`:

| Resource | Details |
|---|---|
| Workers script `<app>-download-count` | Two ES modules from aloong-planet-home at the pinned commit: `download-count-worker.mjs`, the main module, and `download-count-core.mjs` beside it, under the names the main module imports |
| Cron Trigger | Minute 31 of every hour |
| workers.dev setting | Off, previews included: the Worker answers no request |

The provider warns that it cannot destroy the Cron Trigger: "If you create
this resource, it will be present in the API until manually deleted." Whoever
removes a Worker from this stack checks in Cloudflare that its schedule is
gone too.

A Worker's bindings are the ones agentshed's `docs/ops/download-count.md`
lists ("The Worker") and `PRODUCT_NAME`, which aloong-planet-home's
`docs/specs/justsnap-download-count.md` defines, with these values:

| Binding | Value |
|---|---|
| `BUCKET` | R2 binding to the app's release bucket, from apps' `download_counts` output |
| `CF_ANALYTICS_API_TOKEN` | Secret: the app's analytics token, from apps' `download_count_tokens` output |
| `CF_ZONE_ID` | The `aloongplanet.com` zone, from apps' `download_counts` output |
| `CORE_SHA256` | The core module's pinned SHA-256 |
| `DOWNLOAD_HOST` | `https://dl.<app>.aloongplanet.com` |
| `GITHUB_REPOSITORY` | `aloong-planet/<app>` |
| `PRODUCT_NAME` | `Agentshed` or `JustSnap`: what the names of the app's disk images start with. Without it every run fails |
| `RELEASES_READ_TOKEN` | Secret: the read-only GitHub token (agentshed ADR-0057), the `production` environment's `RELEASES_READ_TOKEN`, which the workflow passes as `releases_read_token` |

Each app has its own bucket, and in it its own statistics file, run record
and cursor, so a run of one Worker that fails leaves the other app's count as
it is.

### Adding a Worker for another app

1. Add the app to the `apps` stack's `download_counts` (its README, "Adding a
   download count").
2. Add an entry to `download_count_workers` in `download-count.tf`, keyed by
   the same name, and its Worker to `tests/download-count.tftest.hcl`.
3. Add the Worker to `docs/ops/releases-read-token.md`, "Which Workers bind
   it".
4. When the pull request is merged, apply `apps` first, then this stack
   (repository README, "How a change ships").

### The read-only GitHub token

A Worker fails every run without it, so the plan fails, and nothing is
deployed, when `releases_read_token` is empty, as it is when the environment
does not hold the secret or the workflow does not pass it. It fails too when
the value does not start with `github_pat_`, the prefix of a fine-grained
personal access token, the kind ADR-0057 chose, or holds after the prefix a
character a bearer token cannot hold (RFC 6750's b64token: letters, digits
and `-._~+/`, then any `=` padding), which includes every kind of
whitespace. A space or tab inside the token, or a character outside ASCII
anywhere in it, reaches GitHub as part of it, and a newline inside it fails
the request. A space, tab or line break after it is dropped from the
request's header (a form feed or vertical tab is not), but not from the bound
value, which the Worker removes verbatim from a failure's text
(`workers/download-count/scripts/download-count-worker.mjs` in
aloong-planet-home).

Both checks are preconditions on the Workers, not a validation on the
variable, because whether a failing validation prints a sensitive value
depends on the Terraform version and on where the value comes from, and the
logs are public. Terraform 1.16.6 prints a value set in a `.tfvars` or a test
file, and not one from `TF_VAR_`, the workflow's source; 1.11.2 printed one
from `TF_VAR_` too. A failing precondition printed nothing of it in either.

Terraform does not create the token. What it is, how long it may last, and
how it is made, stored and renewed are in its runbook,
`docs/ops/releases-read-token.md`.

### The pinned modules

`download-count.tf` pins an aloong-planet-home commit and the SHA-256 of each
module at that commit. The modules are in `workers/download-count/scripts/`
there (agentshed ADR-0058). The plan fetches each module from
`raw.githubusercontent.com` at that commit and fails at its postcondition
when the content's hash is not the pinned one, so nothing is deployed.

Both Workers run the same modules. To change them, merge the
aloong-planet-home pull request first. Then, in one pull request here, set the commit to its merge commit and both hashes
to the output of this command at that commit in aloong-planet-home:

```sh
shasum -a 256 workers/download-count/scripts/download-count-worker.mjs workers/download-count/scripts/download-count-core.mjs
```

`tests/download-count.tftest.hcl` writes the same hashes out, so change them
there too.

When a hash is wrong, that test fails in the pull request's `Check` run, and
its output gives the fetched content's hash beside the pinned one. In a
Plan's log `scripts/redact.sh` replaces every 32-character hex run, so each
hash shows as `<id><id>` and the commit as `<id>` and its last 8 characters.

### Accepting a gap

When every run fails because its cursor is older than the analytics hold
(agentshed's runbook, "A stalled Worker count"), a pull request adds a
binding `ACCEPT_GAP_FROM`, plain text, set to that cursor, to that app's
Worker alone, and adds it to the bindings `tests/download-count.tftest.hcl`
expects of that Worker; otherwise `Check` fails. The list of bindings is
shared, so join it on with
`concat([...], each.key == "<app>" ? [{ ... }] : [])`, never in the list
itself, where the other app's Worker would get it too. The next run accepts
the gap. The pull request after that removes the
binding again, from both.

### After an apply

The first apply needs apps' outputs, so apps is applied first (repository
README, "How a change ships"). After each apply, check the run record's
newest entries, one an hour with `key` `stats/downloads.json` and `written`
true, with the command in agentshed's runbook ("What a Worker run does") and
the one in JustSnap's (aloong-planet-home's
`docs/ops/justsnap-download-count.md`).

### Tests

`tests/download-count.tftest.hcl` plans the stack against a mock Cloudflare
provider and stand-ins for apps' outputs, with the modules fetched for real.
It checks that the pinned modules are what is uploaded, that either module
with other content is refused, and each Worker's bindings, schedule and
workers.dev setting. It also checks that the tokens read from apps' state are
sensitive: the state does not keep apps' sensitive mark, so this stack marks
them again (`apps.tf`). The read-only GitHub token is sensitive too, and the
plan refuses it empty, of another kind, with a trailing newline, with a
space inside it or with a no-break space after it. It does
not show which token the provider uses, or whether Cloudflare accepts the
upload. A Plan does not show them either: the provider does not check its
token, and planning new resources calls no API. The first Apply shows both.
Whether GitHub accepts the read-only token shows only in the check its
runbook makes before the token is stored (`docs/ops/releases-read-token.md`)
and in each Worker's run record after the Apply. `moved.tf` keeps agentshed's
Worker, which was declared alone before JustSnap had one, from being created
again. The tests check its addresses, from a state that holds the Worker at
the old ones (`tests/alone/`). They do not show a replacement the provider
itself forces, as it does when a script's name changes; the Plan does.
