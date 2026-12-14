# DogeGo on DogeBox

Installs **[DogeGo](https://github.com/dogego-org/dogego)** (Go Dogecoin full node + web dashboard) on DogeBox via this silly-pups source.

## Why TLS was still enabling

Older pins (`9d88c34` and earlier) **do not** implement `-notls`. The wizard always defaulted to `webui_tls_local` + OS CA install. Nix `postPatch` workarounds were fragile, and the old setup UI treated missing `webui_tls_local` in JSON (`omitempty`) as “TLS on”, so saving the wizard could turn HTTPS back on.

This pup pins DogeGo **v0.1.1-beta** (`c5437e318bc7282ae0ccbdb42f815be322f0c41d`, native `-notls` / `DOGEGO_NO_TLS`) and starts with:

```bash
DOGEGO_NO_TLS=1 DOGEGO_NOTLS=1 dogego node -webui $DBX_PUP_IP:2013 -nobrowser -notls
```

## Setup

Source is built from `https://github.com/dogego-org/dogego`. The Go module root is `core/` (`cd core` in `pup.nix`). v0.1.1 already keeps a non-loopback `-webui` after the setup wizard, so `pup.nix` does not patch `main.go` or `setup.go`.

There is **no DogeBox pup config UI**. The pup starts the DogeGo **setup wizard** over **plain HTTP**. Use datadir `./dogedata` (under `/storage/dogego`) and finish setup in the web UI.

`manifest.json` → `container.build.nixFileSha256` is the **LF-normalized SHA-256 of `pup.nix` only**. After changing `src.rev`, refresh `src.hash` and `goModules.outputHash` from the Nix `got: sha256-...` errors, then recompute `nixFileSha256`.

### Manual equivalent

```bash
cd /storage/dogego && DOGEGO_NO_TLS=1 dogego node -webui $DBX_PUP_IP:2013 -nobrowser -notls
```

Wizard default data dir is `./dogedata` → `/storage/dogego/dogedata`.

If an old install already wrote `webui_tls_local: true` into `dogecoinconf.json`, this entrypoint clears those flags on start (or delete the conf and re-run the wizard).
