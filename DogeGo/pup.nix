# DogeGo PUP for DogeBox / silly-pups.
# Service attr name MUST match manifest container.services[0].name ("dogego").
#
# Starts the setup wizard (no -datadir / no seeded dogecoinconf.json).
# cwd is /storage/dogego so wizard default ./dogedata → /storage/dogego/dogedata.
#
# Plain HTTP: native DogeGo -notls + DOGEGO_NO_TLS. Do NOT pin
# pre-notls revs (e.g. 9d88c34). Wizard defaults force webui_tls_local + CA install,
# and omitempty JSON makes the old setup UI treat "TLS off" as "TLS on" when saving.
#
# DogeBox proxies from a private IP: set DOGEGO_TRUST_PRIVATE_CLIENTS=1.
# From v0.1.4, private clients count as local only after a dashboard PIN session.
# First-run setup, PIN status, PIN setup, and unlock stay reachable from the proxy.
# Force webui=$DBX_PUP_IP:2013 in conf + CLI (wizard defaults to localhost and
# would break the proxy right after first setup until container restart).
# DOGEGO_HEADLESS=1 / -tray=false avoid desktop tray/DBus noise in the pup.
# -firewall never: the pup has no ufw/firewalld; DogeBox opens the manifest ports.
#
# Ports (keep in sync with manifest.json exposes):
#   2013  dashboard (mainnet, or the only network)
#   2014  testnet dashboard, only when both networks are switched on
#   22556 / 44556  P2P mainnet / testnet
#   22555 / 44555  JSON-RPC mainnet / testnet
#
# Avoid pkgs.buildGoModule: DogeBox nixpkgs sets env.CGO_ENABLED, and a
# top-level CGO_ENABLED = "0" (legacy/injected) makes evaluation fail with
# overlapping env vs derivation attributes.
#
# v0.1.4-beta source lives in core/. Keep src.hash / goModules outputHash in sync
# with the pinned rev, then recompute manifest.json nixFileSha256 (LF SHA-256 of this file).
{ pkgs ? import <nixpkgs> {} }:

let
  src = pkgs.fetchgit {
    url = "https://github.com/dogego-org/dogego.git";
    # Release v0.1.4-beta (f4365c3c942ab407baee981a095432df51945036).
    # Retagged after d09d460 for the DogeBox PIN proxy fix.
    rev = "f4365c3c942ab407baee981a095432df51945036";
    hash = "sha256-sZsPvyGPLB6zYdnDtQw96xBCfuNGujnPSmdzAUMrTVE=";
  };

  goModules = pkgs.stdenv.mkDerivation {
    name = "dogego-go-modules";
    inherit src;
    nativeBuildInputs = [
      pkgs.go_1_24
      pkgs.git
      pkgs.cacert
    ];
    impureEnvVars = pkgs.lib.fetchers.proxyImpureEnvVars ++ [
      "GIT_PROXY_COMMAND"
      "SOCKS_SERVER"
      "GOPROXY"
    ];
    configurePhase = ''
      runHook preConfigure
      export GOCACHE=$TMPDIR/go-cache
      export GOPATH=$TMPDIR/go
      cd core
      runHook postConfigure
    '';
    buildPhase = ''
      runHook preBuild
      export GIT_SSL_CAINFO=$NIX_SSL_CERT_FILE
      go mod vendor
      mkdir -p vendor
      runHook postBuild
    '';
    installPhase = ''
      runHook preInstall
      cp -r --reflink=auto vendor $out
      runHook postInstall
    '';
    dontFixup = true;
    outputHashMode = "recursive";
    outputHash = "sha256-Kn2LzA+41WJ3gsSlCUQcO1nIiErY8nbh0ZkpVJ95bkQ=";
  };

  dogego_bin = pkgs.stdenv.mkDerivation {
    pname = "dogego";
    version = "0.1.4";
    inherit src;

    nativeBuildInputs = [ pkgs.go_1_24 ];

    dontConfigure = true;

    # v0.1.4 already keeps a non-loopback -webui in the saved conf
    # (ui.alignWebUIWithListen and the post-wizard refresh in cmd/dogego).
    # Do not postPatch those files. The old patch targets are gone and Nix would stop the build.

    buildPhase = ''
      runHook preBuild
      export GOCACHE=$TMPDIR/go-cache
      export GOPATH=$TMPDIR/go
      export GO111MODULE=on
      export GOTOOLCHAIN=local
      export CGO_ENABLED=0
      export GOPROXY=off
      export GOSUMDB=off
      cd core
      rm -rf vendor
      cp -r --reflink=auto ${goModules} vendor
      go build -mod=vendor -trimpath -ldflags="-s -w" -o dogego ./cmd/dogego
      runHook postBuild
    '';

    installPhase = ''
      runHook preInstall
      mkdir -p $out/bin
      cp dogego $out/bin/dogego
      runHook postInstall
    '';
  };

  dogego = pkgs.writeShellScriptBin "run.sh" ''
    set -euo pipefail

    WORKDIR="/storage/dogego"
    WEBUI_PORT="2013"
    BIND="''${DBX_PUP_IP:-0.0.0.0}"
    WEBUI="''${BIND}:''${WEBUI_PORT}"

    mkdir -p "$WORKDIR/dogedata" \
      "$WORKDIR/.config/DogeGo" \
      "$WORKDIR/.local/share" \
      "$WORKDIR/.cache"
    chmod -R u+rwX "$WORKDIR" || true

    # Drop stale conf from older pup builds that enabled local HTTPS / CA install.
    if [ -f "$WORKDIR/dogecoinconf.json" ]; then
      if [ ! -d "$WORKDIR/dogedata/mainnet" ] \
         && [ ! -d "$WORKDIR/dogedata/testnet" ] \
         && [ ! -d "$WORKDIR/mainnet" ] \
         && [ ! -d "$WORKDIR/testnet" ]; then
        rm -f "$WORKDIR/dogecoinconf.json"
        rm -f "$WORKDIR/.config/DogeGo/dogecoinconf.json"
      fi
    fi
    # Keep conf aligned with the pup IP: wizard defaults write localhost:2013, which
    # breaks the DogeBox reverse proxy after setup until the container restarts.
    # A loopback "rpc" value cannot be reached on the published host port.
    #
    # When both networks are switched on, DogeGo keeps one conf per network in the
    # data folder (dogecoinconf.mainnet.json, dogecoinconf.testnet.json) plus
    # instances.json, and starts testnet as a second process from its own conf.
    # That conf says localhost:2014, which the DogeBox proxy cannot reach, so the
    # same alignment puts mainnet on $DBX_PUP_IP:2013 and testnet on $DBX_PUP_IP:2014.
    #
    # "firewall": "never" because a pup has no ufw or firewalld of its own. DogeBox
    # opens the ports listed in manifest.json on the host. Without it the dashboard
    # shows a "Firewall - action needed" banner that nobody can act on in here.
    align_one_conf() {
      _conf="$1"
      if [ ! -f "$_conf" ]; then
        return 0
      fi
      if ! command -v ${pkgs.python3}/bin/python3 >/dev/null 2>&1; then
        return 0
      fi
      ${pkgs.python3}/bin/python3 - "$_conf" "$BIND" "$WORKDIR" <<'PY' || true
import json, os, sys
path, bind, workdir = sys.argv[1], sys.argv[2], sys.argv[3]

def load(p):
    try:
        with open(p, encoding="utf-8") as f:
            return json.load(f)
    except Exception:
        return None

def save(p, doc):
    with open(p, "w", encoding="utf-8") as f:
        json.dump(doc, f, indent=2)
        f.write("\n")

def rebind_rpc(addr):
    addr = (addr or "").strip()
    if not addr or ":" not in addr:
        return addr
    host, port = addr.rsplit(":", 1)
    host = host.strip().strip("[]").lower()
    if host in ("127.0.0.1", "localhost", "::1"):
        return "0.0.0.0:" + port
    return addr

def align_conf(p, port):
    conf = load(p)
    if not isinstance(conf, dict):
        return None
    webui = bind + ":" + port
    changed = False
    for k, v in (
        ("webui", webui),
        ("webui_tls_local", False),
        ("rpc_tls_local", False),
        ("local_tls_trust_ca", False),
        ("no_tls", True),
        ("tray", False),
        ("nobrowser", True),
        ("firewall", "never"),
    ):
        if conf.get(k) != v:
            conf[k] = v
            changed = True
    for k in ("webui_tls_cert", "webui_tls_key", "rpc_tls_cert", "rpc_tls_key"):
        if conf.pop(k, None) is not None:
            changed = True
    new_rpc = rebind_rpc(conf.get("rpc", ""))
    if new_rpc and conf.get("rpc") != new_rpc:
        conf["rpc"] = new_rpc
        changed = True
    if changed:
        save(p, conf)
        print("DogeGo pup: aligned conf", p, "webui=", webui, "rpc=", conf.get("rpc", ""))
    return conf

def align_instances(p):
    doc = load(p)
    if not isinstance(doc, dict) or not isinstance(doc.get("instances"), list):
        return
    changed = False
    for entry in doc["instances"]:
        if not isinstance(entry, dict):
            continue
        net = str(entry.get("network") or "").strip().lower()
        want = bind + (":2014" if net in ("testnet", "reboottestnet") else ":2013")
        if entry.get("webui") != want:
            entry["webui"] = want
            changed = True
    if changed:
        save(p, doc)
        print("DogeGo pup: aligned", p)

conf = align_conf(path, "2013")
if conf is None:
    raise SystemExit(0)
# Both networks on: instances.json exists in the data folder.
datadir = str(conf.get("datadir") or "").strip()
if datadir:
    datadir = os.path.normpath(os.path.join(workdir, datadir))
    instances = os.path.join(datadir, "instances.json")
    if os.path.isfile(instances):
        align_conf(os.path.join(datadir, "dogecoinconf.mainnet.json"), "2013")
        align_conf(os.path.join(datadir, "dogecoinconf.testnet.json"), "2014")
        align_instances(instances)
PY
    }
    align_one_conf "$WORKDIR/dogecoinconf.json" || true
    align_one_conf "$WORKDIR/.config/DogeGo/dogecoinconf.json" || true

    cd "$WORKDIR"

    echo "DogeGo pup: HTTP webui=$WEBUI workdir=$WORKDIR (native -notls, trust private clients, headless)"
    exec ${pkgs.coreutils}/bin/env \
      HOME="$WORKDIR" \
      XDG_CONFIG_HOME="$WORKDIR/.config" \
      XDG_DATA_HOME="$WORKDIR/.local/share" \
      XDG_CACHE_HOME="$WORKDIR/.cache" \
      DOGEGO_NO_TLS=1 \
      DOGEGO_NOTLS=1 \
      DOGEGO_TRUST_PRIVATE_CLIENTS=1 \
      DOGEGO_HEADLESS=1 \
      ${dogego_bin}/bin/dogego node \
        -webui "$WEBUI" \
        -nobrowser \
        -tray=false \
        -firewall never \
        -notls
  '';

  monitor = pkgs.stdenv.mkDerivation {
    pname = "dogego-monitor";
    version = "0.1.1";
    src = ./monitor;
    nativeBuildInputs = [ pkgs.go_1_24 ];
    dontConfigure = true;
    buildPhase = ''
      export GOCACHE=$TMPDIR/go-cache
      export GOPATH=$TMPDIR/go
      export GO111MODULE=off
      export CGO_ENABLED=0
      go build -trimpath -ldflags="-s -w" -o monitor monitor.go
    '';
    installPhase = ''
      mkdir -p $out/bin
      cp monitor $out/bin/monitor
    '';
  };
in
{
  inherit dogego monitor;
}
