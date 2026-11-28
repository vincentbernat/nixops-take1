{
  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-26.11";
    nixpkgs-small.url = "github:nixos/nixpkgs/nixos-26.11-small";
  };
  outputs = { self, nixpkgs, ... }@inputs:
    let
      systems = nixpkgs.lib.systems.flakeExposed;
      forAllSystems = nixpkgs.lib.genAttrs systems;
      # Bash associative array mapping host names to a package from the nixpkgs
      # of the host (useful if arch is different)
      hostPackages = attr: nixpkgs.lib.concatMapStringsSep " "
        (s:
          let
            name = builtins.head (nixpkgs.lib.splitString "." s.name);
            meta = self.colmena.meta;
            pkg = (meta.nodeNixpkgs.${name} or meta.nixpkgs).${attr};
          in
          "[${name}]=${pkg} [${s.name}]=${pkg}")
        (nixpkgs.lib.importJSON ./cdktf.json).servers.value;
      perSystem = forAllSystems (system: {
        pkgs = import nixpkgs {
          inherit system;
          overlays = [ self.overlays.default ];
        };
      });
    in
    {
      packages = forAllSystems (system: perSystem.${system}.pkgs.luffy);
      devShells = forAllSystems (system:
        let
          inherit (perSystem.${system}) pkgs;
        in
        {
          default = pkgs.mkShell {
            name = "nixops-take1";
            buildInputs = with pkgs; [
              curl
              dnsutils
              hurl
              jq
              colordiff
              wdiff
              colmena
              nix
            ];
          };
        });
      apps = forAllSystems (system:
        let
          inherit (perSystem.${system}) pkgs;
        in
        {
          compare = {
            type = "app";
            meta.description = "Compare host derivations between two revisions";
            program = nixpkgs.lib.getExe (pkgs.writeShellApplication {
              name = "compare";
              runtimeInputs = with pkgs; [ colmena coreutils git jq nix-diff ];
              text = ''
                tmp=$(mktemp -d)
                trap 'rm -rf "$tmp"; git worktree prune' EXIT
                expr='{ nodes, lib, ... }: lib.mapAttrs (n: v: v.config.system.build.toplevel.drvPath) nodes'
                hosts() {
                  git worktree add --quiet --detach "$tmp/$1" "$2"
                  (cd "$tmp/$1" && colmena eval -E "$expr") > "$tmp/$1.json"
                }
                hosts old "''${1:-HEAD~1}"
                hosts new "''${2:-HEAD}"
                status=0
                while IFS=$'\t' read -r host old new; do
                  status=1
                  echo "=== $host"
                  if [ "$old" = - ]; then
                    echo "added"
                  elif [ "$new" = - ]; then
                    echo "removed"
                  else
                    nix-diff "$old" "$new"
                  fi
                done < <(jq -rn --slurpfile old "$tmp/old.json" --slurpfile new "$tmp/new.json" '
                  ($old[0] | keys) + ($new[0] | keys) | unique[] as $h
                  | select($old[0][$h] != $new[0][$h])
                  | [$h, $old[0][$h] // "-", $new[0][$h] // "-"] | @tsv')
                exit "$status"
              '';
            });
          };
          deploy = {
            type = "app";
            meta.description = "Deploy hosts one by one, reboot when needed and run tests";
            program = nixpkgs.lib.getExe (pkgs.writeShellApplication {
              name = "deploy";
              runtimeInputs = with pkgs; [ colmena coreutils dnsutils gawk hurl iproute2 jq openssh ];
              text =
                let
                  dix = hostPackages "dix";
                in
                ''
                  # Arguments starting with "-" are options for "colmena apply".
                  # Others are hosts.
                  opts=()
                  for arg; do
                    shift
                    case $arg in
                      -*) opts+=("$arg") ;;
                      *) set -- "$@" "$arg" ;;
                    esac
                  done
                  # shellcheck disable=SC2046
                  [ $# -gt 0 ] || set -- $(jq -r '.servers.value[].name | split(".")[0]' cdktf.json)

                  declare -A dix=(${dix})

                  # Build and copy everything first, in parallel. Built systems
                  # are in .gcroots/node-NAME.
                  colmena apply push --keep-result "''${opts[@]}" --on "$(IFS=,; echo "$*")"

                  for node in "$@"; do
                    target=$(jq -er --arg node "$node" '.servers.value[].name | select(split(".")[0] == $node)' cdktf.json)
                    system=$(readlink .gcroots/node-"$node")
                    echo "### $node"
                    nix-copy-closure --use-substitutes --to "root@$target" "''${dix[$node]}"
                    # shellcheck disable=SC2029
                    ssh "root@$target" "''${dix[$node]}"/bin/dix --color always diff /run/current-system "$system"

                    # Reboot when kernel, initrd, modules or NixOS version are
                    # not the same as the booted system.
                    same=$(ssh "root@$target" sh -s -- "$system" <<'EOF'
                  for f in initrd kernel kernel-modules; do
                    [ "$(readlink /run/booted-system/$f)" = "$(readlink "$1/$f")" ] || { echo no; exit; }
                  done
                  [ "$(cat /run/booted-system/nixos-version)" = "$(cat "$1/nixos-version")" ] || { echo no; exit; }
                  echo yes
                  EOF
                    )
                    case $same in
                      yes) colmena apply switch "''${opts[@]}" --on "$node" ;;
                      *) colmena apply boot --reboot "''${opts[@]}" --on "$node" ;;
                    esac
                    ./tests "$node".luffy.cx
                  done
                '';
            });
          };
          certificates = {
            type = "app";
            meta.description = "Request TLS certificates and store them in pass";
            program = nixpkgs.lib.getExe (pkgs.writeShellApplication {
              name = "certificates";
              runtimeInputs = with pkgs; [ colmena coreutils diffutils findutils gnused jq lego openssl ];
              text = ''
                umask 077

                # With --staging, request all certificates from the staging
                # environment and do not store them.
                staging=0
                case "''${1:-}" in
                  --staging) staging=1 ;;
                  "") ;;
                  *)
                    echo "Usage: $0 [--staging]" >&2
                    exit 1
                    ;;
                esac

                email=${nixpkgs.lib.concatStringsSep "@" [ "letsencrypt" "vincent.bernat.ch" ]}
                pass=personal/nixops/tls
                server=acme-v02.api.letsencrypt.org
                if [ "$staging" -eq 1 ]; then
                  server=acme-staging-v02.api.letsencrypt.org
                fi

                tmp=$(mktemp -d)
                trap 'rm -rf "$tmp"' EXIT

                # Hosts find the certificate with its first name, so it should be
                # the same on all of them.
                expr='{ nodes, lib, ... }: lib.zipAttrsWith
                  (cert: lists:
                    let names = lib.sort
                      (a: b: lib.stringLength a < lib.stringLength b || (lib.stringLength a == lib.stringLength b && a < b))
                      (lib.unique (lib.concatLists lists));
                    in if lib.all (l: builtins.head l == builtins.head names) lists then names
                    else throw (cert + ": first name is not the same on all hosts"))
                  (lib.mapAttrsToList (_: n: n.config.luffy.caddy.certificates) nodes)'
                colmena eval -E "$expr" \
                  | jq -r 'to_entries[] | [.key, (.value | join(" "))] | @tsv' \
                  > "$tmp/certificates.tsv"

                RFC2136_TSIG_SECRET=$(pass show personal/nixops/dns/acme.luffy.cx/tsig/update.acme.luffy.cx)
                export RFC2136_TSIG_SECRET
                export RFC2136_NAMESERVER=nsupdate.luffy.cx:53
                export RFC2136_TSIG_KEY=update.acme.luffy.cx.
                export RFC2136_TSIG_ALGORITHM=hmac-sha256.
                export RFC2136_SEQUENCE_INTERVAL=5

                # Lego state (account and certificates) is stored in pass as a
                # JSON object mapping each file path to its content.
                state="$tmp/lego"
                mkdir "$state"
                if [ "$staging" -eq 0 ] && pass show "$pass/lego" > "$tmp/lego.json" 2> /dev/null; then
                  jq -r 'keys[]' "$tmp/lego.json" | while read -r path; do
                    mkdir -p "$(dirname "$state/$path")"
                    jq -j --arg path "$path" '.[$path]' "$tmp/lego.json" > "$state/$path"
                  done
                fi

                status=0
                while IFS=$'\t' read -r cert names; do
                  read -ra list <<< "$names"
                  args=()
                  for name in "''${list[@]}"; do
                    args+=(--domains "$name")
                  done
                  file="$state"/certificates/''${list[0]//\*/_}

                  # With an account and a previous certificate with the same names,
                  # lego renews it when ARI says so or when less than 30 days are
                  # left. Otherwise, request a new one.
                  action=(run)
                  if [ -d "$state/accounts" ] && [ -f "$file.crt" ] \
                      && [ "$(openssl x509 -in "$file.crt" -noout -ext subjectAltName \
                              | sed -e 1d -e 's/ //g' | tr , '\n' | sed 's/^DNS://' \
                              | sort | paste -sd ' ')" \
                           = "$(tr ' ' '\n' <<< "$names" | sort | paste -sd ' ')" ]; then
                    action=(renew --no-random-sleep)
                  fi

                  echo "### $cert: $names"
                  if ! lego --accept-tos --server "https://$server/directory" --email "$email" \
                      --path "$state" --key-type ec256 --dns rfc2136 \
                      "''${args[@]}" "''${action[@]}"; then
                    status=1
                    continue
                  fi
                  [ "$staging" -eq 0 ] || continue
                  (cd "$state" && find . -type f -printf '%P\0' | xargs -0 -n1 jq -Rs '{(input_filename): .}') \
                    | jq -sS add > "$tmp/new.json"
                  if ! cmp -s "$tmp/new.json" "$tmp/lego.json"; then
                    pass add -m -f "$pass/lego" < "$tmp/new.json" > /dev/null
                    mv "$tmp/new.json" "$tmp/lego.json"
                  fi
                done < "$tmp/certificates.tsv"
                exit "$status"
              '';
            });
          };
          sync-webserver = {
            type = "app";
            meta.description = "Copy /data/webserver from one host to another";
            program = nixpkgs.lib.getExe (pkgs.writeShellApplication {
              name = "sync-webserver";
              runtimeInputs = with pkgs; [ coreutils rsync socat ];
              text =
                let
                  inherit (nixpkgs) lib;
                  volumeHosts = lib.concatMap
                    (s: lib.optionals (builtins.elem "web-volume" s.tags)
                      [ s.name (builtins.head (lib.splitString "." s.name)) ])
                    (lib.importJSON ./cdktf.json).servers.value;
                  volumeSites = builtins.attrNames (import ./tags/web-volume.nix).services.caddy.virtualHosts;
                in
                ''
                  if [ $# -lt 2 ]; then
                    cat <<EOF >&2
                  Usage: $0 SOURCE DESTINATION [RSYNC OPTIONS...]

                  For dry-run, use --dry-run --itemize-changes. If the first character
                  is ".", it means the file content won't be updated. Check rsync manual
                  for more information.
                  EOF
                    exit 1
                  fi
                  src=$1
                  dst=$2
                  shift 2
                  dir=/data/webserver/.
                  args=(-a --delete "$@")

                  # Some sites are only on hosts with the web-volume tag.
                  volumeHosts=(${lib.escapeShellArgs volumeHosts})
                  volumeSites=(${lib.escapeShellArgs volumeSites})
                  for host in "$src" "$dst"; do
                    case " ''${volumeHosts[*]} " in
                      *" $host "*) ;;
                      *)
                        for site in "''${volumeSites[@]}"; do
                          args+=(--exclude "/$site/")
                        done
                        break
                        ;;
                    esac
                  done

                  relay=
                  tmp=$(mktemp -d)
                  trap 'kill "$relay" 2> /dev/null || true; rm -rf "$tmp"' EXIT

                  # Rsync cannot copy between two remote hosts. The rsync
                  # client runs on the source and talks to the rsync server on
                  # the destination through a socket forwarded with SSH.
                  # See https://vincent.bernat.ch/en/blog/2021-rsync-ssh-two-remotes
                  declare -A rsync=(${hostPackages "rsync"}) socat=(${hostPackages "socat"})
                  for host in "$src" "$dst"; do
                    nix-copy-closure --use-substitutes --to "root@$host" "''${rsync[$host]}" "''${socat[$host]}"
                  done

                  # Get the command line of the rsync server.
                  mkdir "$tmp/empty"
                  rsync -e "sh -c 'echo \"\$@\" > $tmp/server' echo" \
                    "''${args[@]}" "$tmp/empty/." "remote:$dir" 2> /dev/null || true
                  read -ra server < "$tmp/server"
                  server=("''${server[@]:1}")
                  if [ "''${server[0]:-}" != rsync ]; then
                    echo "Cannot get the command line of the rsync server" >&2
                    exit 1
                  fi
                  server[0]=''${rsync[$dst]}/bin/rsync

                  cat > "$tmp/relay" <<EOF
                  #!/bin/sh
                  exec ssh $(printf '%q' "root@$dst") $(printf '%q ' "''${server[@]}")
                  EOF
                  chmod +x "$tmp/relay"
                  socat "UNIX-LISTEN:$tmp/rsync.sock" "EXEC:$tmp/relay" &
                  relay=$!
                  while [ ! -S "$tmp/rsync.sock" ]; do
                    kill -0 "$relay"
                    sleep 0.1
                  done

                  sock=/tmp/sync-webserver-$RANDOM$RANDOM.sock
                  srcRsync=''${rsync[$src]}/bin/rsync
                  srcSocat=''${socat[$src]}/bin/socat
                  ssh -o ExitOnForwardFailure=yes -o StreamLocalBindUnlink=yes \
                    -R "$sock:$tmp/rsync.sock" "root@$src" \
                    "$(printf '%q ' "$srcRsync" -e "sh -c '$srcSocat stdio unix-connect:$sock'" \
                         "''${args[@]}" "$dir" "remote:$dir"); status=\$?; rm -f $sock; exit \$status"
                  wait "$relay"
                '';
            });
          };
        });
      # Packages we build ourselves, available as `pkgs.luffy.*'.
      overlays.default = final: prev: {
        luffy = final.lib.packagesFromDirectoryRecursive {
          inherit (final) callPackage;
          directory = ./packages;
        };
      };
      colmena = import ./network.nix {
        inherit inputs;
      };
      # Same as colmena.lib.makeHive, using the source of pkgs.colmena so the
      # hive always matches the colmena binary.
      colmenaHive = import "${self.colmena.meta.nixpkgs.colmena.src}/src/nix/hive/eval.nix" {
        rawHive = self.colmena;
        hermetic = true;
      };
    };
}
