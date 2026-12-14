default:
    @just --list

alias s := switch

[macos]
switch:
    # sudo darwin-rebuild switch --flake .
    nh darwin switch .
[macos]
update:
    brew update
    nix flake update --commit-lock-file

[linux]
switch:
    # sudo nixos-rebuild switch --flake .
    nh os switch .
[linux]
boot:
    sudo nixos-rebuild boot --flake .
[linux]
update:
    nix flake update --commit-lock-file

# Refresh the pinned official Codex CLI bundles for Linux.
update-codex:
    #!/usr/bin/env bash
    set -euo pipefail
    pin=pkgsLinux/codex-bin/release.json
    updated=$(mktemp "$pin.XXXXXX")
    trap 'rm -f "$updated"' EXIT

    curl -fsSL --max-time 30 https://api.github.com/repos/openai/codex/releases/latest |
      jq -e --slurpfile pin "$pin" '
        if .draft or .prerelease or (.tag_name | test("^rust-v[0-9]+\\.[0-9]+\\.[0-9]+$") | not) then
          error("Expected a stable Codex release tag")
        else
          .
        end
        | . as $release
        | {
            version: (.tag_name | ltrimstr("rust-v")),
            assets: ($pin[0].assets | with_entries(
              .value.name as $name
              | .value.sha256 = (
                  first($release.assets[]
                    | select(.name == $name and .state == "uploaded")
                    | .digest
                    | strings
                    | select(test("^sha256:[0-9a-f]{64}$"))
                    | ltrimstr("sha256:"))
                  // error("Missing SHA-256 for \($name)")
                )
            ))
          }
      ' > "$updated"

    if ! cmp -s "$pin" "$updated"; then
      chmod 0644 "$updated"
      mv -f "$updated" "$pin"
    fi
    printf 'Pinned Codex CLI %s for Linux.\n' "$(jq -r .version "$pin")"

# Garbage-collect the Nix store
gc age='7':
    nix-collect-garbage --delete-older-than {{ age }}d

deploy:
    nix run nixpkgs#nh -- os switch .#terminus --target-host joseph@terminus --build-host joseph@terminus --use-substitutes
