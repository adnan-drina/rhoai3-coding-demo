# Showback

Stage 040 can export measured MaaS usage for a time window. The export is not an invoice: it stays unpriced
(`../showback-ratecard.json` is the reviewed unpriced rate card it requires). The priced showback tabs belong to the
optional [showback demo](../showback-demo/README.md); the product's MaaS **Usage** tab comes from `040-maas-platform`.

| Script | When to run |
|---|---|
| `export-usage.sh --from UTC --to UTC --output FILE` | When you need raw governed usage for an explicit UTC window (1 minute to 89 days): tokens, authorized and limited calls per user, subscription and model from the native RHOAI Thanos, through a local port-forward. Read-only on the cluster. Writes a private CSV and `FILE.json` coverage receipt (mode 0600) and refuses to overwrite either; they contain identities, so keep them out of Git. For everyday usage, the dashboard **Usage** page's **Export as CSV** is the native path. |

The per-user columns need attributed MaaS usage telemetry: `040-maas-platform` declares `spec.telemetry` with
`captureUser: true` on `MaasTenantConfig default-tenant`. Without it the user dimension stays empty.
