# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Overview

This is a multi-host NixOS configuration using Nix flakes, managed via the [Blueprint](https://github.com/numtide/blueprint) framework. It covers 4 machines: **morpheus** (desktop/server), **neo** (laptop), **oracle** (VM), and **trinity** (minimal).

## Applying Configuration

```bash
# Switch the running system to a host config
nixos-rebuild switch --flake .#HOST

# Or from GitHub directly
nixos-rebuild switch --flake github:Lyndeno/nix-config#HOST

# Build without switching
nixos-rebuild build --flake .#HOST
```

## Development Environment

```bash
# Enter dev shell (provides agenix, statix, deadnix + git hooks)
nix develop

# Or use direnv (auto-activates via .envrc)
direnv allow
```

## Linting and Formatting

These run automatically as git pre-commit hooks when inside `nix develop`:

```bash
# Format Nix files
alejandra .

# Lint Nix files
statix check .

# Find dead code
deadnix .

# Run all checks explicitly
nix flake check
```

## Secrets Management (agenix)

Secrets are Age-encrypted `.age` files in `secrets/`. Access control is defined in `secrets/secrets.nix` using public keys from `pubKeys.nix`.

```bash
# Edit a secret (must be in nix develop shell)
agenix -e secrets/some-secret.age

# Re-key all secrets (after adding a new host key)
agenix -r
```

Secrets are referenced in modules via `age.secrets.<name>.file` and the decrypted path is available at `config.age.secrets.<name>.path`.

## Architecture

### Blueprint Framework

Blueprint auto-discovers and exposes:
- `modules/nixos/*/default.nix` → `flake.nixosModules.<name>`
- `modules/home/*/default.nix` → `flake.homeModules.<name>`
- `hosts/*/configuration.nix` → NixOS system outputs

### Host Configuration Pattern

Each host lives in `hosts/<name>/configuration.nix` and follows this pattern:

```nix
{inputs, flake, ...}: {
  imports = [
    inputs.disko.nixosModules.default
    ./disko.nix
    (with flake.nixosModules; [ common module1 module2 ])
  ];
  networking.hostName = "hostname";
  system.stateVersion = "XX.YY";
}
```

### Module Pattern

Modules in `modules/nixos/` and `modules/home/` each have a `default.nix`. They receive standard NixOS args plus `inputs` and `flake`. Use `lib.mkDefault` for overrideable values and `lib.mkIf` for conditional logic.

### Key Modules

- **common** (nixos) — Base system config: Stylix theming, systemd, security, Tailscale, Nix settings
- **desktop** (nixos) — GNOME/Wayland setup; **niri** — Niri Wayland compositor
- **server** (nixos) — Server hardening and base services
- **localProxy** (nixos) — nginx reverse proxy; services declare `services.localProxy.subDomains.<name>`
- **kanidm** (nixos) — Single sign-on; services declare `services.sso.apps.<name>`
- **lsanche** (home) — User-level config: Git, SSH keys pulled from `pubKeys.nix`
- **shell** (home) — Fish shell + Starship, Atuin, Bat, Eza, FZF

### Theming

Stylix is used globally for theming. Base color scheme is Gruvbox Dark Hard with the Sedona wallpaper (from the `wallpapers` flake input).

### Adding a New Secret

1. Add the secret file path and recipient public keys to `secrets/secrets.nix`
2. Run `agenix -e secrets/<name>.age` to create/edit the encrypted file
3. Reference in a module: `age.secrets.<name>.file = ../../secrets/<name>.age;`
4. Use the decrypted path: `config.age.secrets.<name>.path`

### Adding a Service to morpheus

**Before writing the module, ask the user** (skip anything they already answered):

1. **Local proxy** — should it be served at `<name>.<domain>`? If so, set `services.localProxy.subDomains.<name>`.
2. **Kanidm** — should it use single sign-on? If so, check what the service supports, recommend one, and
   declare it in `services.sso.apps.<name>`:
   - **OIDC login** — the service supports OpenID Connect: set `callbacks`, plus its own login settings.
   - **Gate** — it does not: set `gate.enable`. Needs the local proxy. Make sure the service listens on
     localhost only, and ask whether any app or API client needs a path left outside the gate (`gate.bypass`).
   - **Tile only** — it keeps its own login: leave both unset.
3. **Access** — who should have it? Groups default to `<name>_users`; add people, or the `family` group, in
   `hosts/morpheus/sso.nix`.

Keep all of this in the service's own module, not in `modules/nixos/kanidm`. The options are documented in
`modules/nixos/kanidm/apps.nix` and `gate.nix`.

### Adding a New Host

1. Create `hosts/<name>/configuration.nix` (and optionally `disko.nix`, `README.md`)
2. Set `hostMeta.description` and `hostMeta.specs` in the host config (used by the generated README)
3. Add host SSH key to `pubKeys.nix`
4. Add the key to relevant secrets in `secrets/secrets.nix`
5. Re-key secrets: `agenix -r`
6. Regenerate `README.md` (see "Generated README" below)

### Generated README (regenerate `README.md`)

The **Hosts / NixOS Modules / Home Manager Modules / Packages** sections of `README.md`
are **generated** from the config by `packages/readme.nix` and validated by `checks/readme.nix`
(same generate-and-drift-check pattern as `.mergify.yml`). Content outside the
`<!-- BEGIN/END GENERATED:* -->` markers is hand-written and preserved.

The generator sources each description from:
- **Hosts** — the `hostMeta.{description,specs}` option (set per host).
- **Modules** — a top-of-file `# meta.description = "..."` comment in each `default.nix`.
- **Packages** — the package's `meta.description` attribute (x86_64 set; config-generators
  `readme`/`mergify`/`hydra-spec` are excluded).

It **fails to build** if any listed host/module/package is missing its description, so a new one
can't merge undocumented. Whenever you add a host/module/package — or edit any of these
descriptions — regenerate and verify:

```bash
install -m 644 "$(nix build --no-link --print-out-paths .#readme)" README.md
nix build .#checks.x86_64-linux.readme
```

### Adding or Removing a Package (regenerate `.mergify.yml`)

Packages live in `packages/<name>.nix` and checks in `checks/<name>.nix`; Blueprint exposes
them as `pkgs.<name>` and flake checks. Every package needs a `meta.description` (for the
generated README). The CI merge-queue config `.mergify.yml` is **generated**
from `packages/mergify.nix` (off `flake.checks`) and validated by `checks/mergify.nix`.

**IMPORTANT:** Whenever you add or remove a file in `packages/` or `checks/`, or change the
`passthru.tests` of any of them (each test becomes its own check), you MUST regenerate
`.mergify.yml` in the same commit — otherwise the `mergify` CI check fails and the merge queue
blocks. Regenerate and verify with:

```bash
# Regenerate the committed config from the generator package
install -m 644 "$(nix build --no-link --print-out-paths .#mergify)" .mergify.yml

# Verify it matches (this is exactly what CI runs; adjust arch if needed)
nix build .#checks.x86_64-linux.mergify
```

Commit the updated `.mergify.yml` alongside the package/check change.

### Adding or Removing a Package (regenerate `.mergify.yml`)

Packages live in `packages/<name>.nix` and checks in `checks/<name>.nix`; Blueprint exposes
them as `pkgs.<name>` and flake checks. The CI merge-queue config `.mergify.yml` is **generated**
from `packages/mergify.nix` (off `flake.checks`) and validated by `checks/mergify.nix`.

**IMPORTANT:** Whenever you add or remove a file in `packages/` or `checks/`, or change the
`passthru.tests` of any of them (each test becomes its own check), you MUST regenerate
`.mergify.yml` in the same commit — otherwise the `mergify` CI check fails and the merge queue
blocks. Regenerate and verify with:

```bash
# Regenerate the committed config from the generator package
install -m 644 "$(nix build --no-link --print-out-paths .#mergify)" .mergify.yml

# Verify it matches (this is exactly what CI runs; adjust arch if needed)
nix build .#checks.x86_64-linux.mergify
```

Commit the updated `.mergify.yml` alongside the package/check change.
