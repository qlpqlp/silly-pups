# DogeGo on DogeBox

Installs **[DogeGo](https://github.com/dogego-org/dogego)** (Go Dogecoin full node + web dashboard) on DogeBox via this silly-pups source.

## Why TLS was still enabling

Older pins (`9d88c34` and earlier) **do not** implement `-notls`. The wizard always defaulted to `webui_tls_local` + OS CA install. Nix `postPatch` workarounds were fragile, and the old setup UI treated missing `webui_tls_local` in JSON (`omitempty`) as “TLS on”, so saving the wizard could turn HTTPS back on.

This pup pins DogeGo **v0.1.5-beta** (`a0a6aeaa41e532cf882921e2bd205de87b1a3780`, native `-notls` / `DOGEGO_NO_TLS`) and starts with:

```bash
DOGEGO_NO_TLS=1 DOGEGO_NOTLS=1 dogego node -webui $DBX_PUP_IP:2013 -nobrowser -tray=false -firewall never -notls
```

## Setup

Source is built from `https://github.com/dogego-org/dogego`. The Go module root is `core/` (`cd core` in `pup.nix`). v0.1.5 already keeps a non-loopback `-webui` after the setup wizard, so `pup.nix` does not patch `main.go` or `setup.go`.

There is **no DogeBox pup config UI**. The pup starts the DogeGo **setup wizard** over **plain HTTP**. Use datadir `./dogedata` (under `/storage/dogego`) and finish setup in the web UI. Set a 6-digit dashboard PIN. From v0.1.5, DogeGo treats the DogeBox proxy as local only after that PIN session. First-run setup, PIN status, PIN setup, and unlock stay reachable from the proxy. Wallet backup and settings writes otherwise return 403.

`manifest.json` → `container.build.nixFileSha256` is the **LF-normalized SHA-256 of `pup.nix` only**. After changing `src.rev`, refresh `src.hash` and `goModules.outputHash` from the Nix `got: sha256-...` errors, then recompute `nixFileSha256`.

## Ports

| Port | What | When |
|------|------|------|
| 2013 | Dashboard | Always (mainnet, or the only network you run) |
| 2014 | Testnet dashboard | Only when both networks are switched on |
| 22556 / 44556 | P2P mainnet / testnet | When that network runs |
| 22555 / 44555 | JSON-RPC mainnet / testnet | When that network runs |

`manifest.json` exposes all of them. DogeBox gives each dashboard its own link on the pup page.

### Running mainnet and testnet together

DogeGo runs testnet as a second process with its own conf (`dogedata/dogecoinconf.testnet.json`) and its own dashboard on port 2014. v0.1.5-beta keeps the mainnet listen host for that dashboard, so a non-loopback mainnet address becomes the same host on port 2014. If an older conf still says `localhost:2014`, the entrypoint rewrites it to `$DBX_PUP_IP:2014` on start.

1. Switch both networks on (setup wizard, or Settings → Networks).
2. **Restart the pup once** from DogeBox.
3. Open the second web UI link (port 2014) on the pup page. v0.1.5-beta's network badge uses the host the browser is already on.

## Firewall banner

A pup has no `ufw` or `firewalld` of its own, so DogeGo used to show "Firewall - action needed" on the dashboard. Nothing is wrong: DogeBox opens the manifest ports on the host. The pup now starts DogeGo with `-firewall never` and keeps `"firewall": "never"` in the conf, so the banner is gone. On an older pup version, **Dismiss** is safe.

### Manual equivalent

```bash
cd /storage/dogego && DOGEGO_NO_TLS=1 dogego node -webui $DBX_PUP_IP:2013 -nobrowser -firewall never -notls
```

Wizard default data dir is `./dogedata` → `/storage/dogego/dogedata`.

If an old install already wrote `webui_tls_local: true` into `dogecoinconf.json`, this entrypoint clears those flags on start (or delete the conf and re-run the wizard).
