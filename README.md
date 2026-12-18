# homebrew-mcpp

Homebrew tap for [**mcpp**](https://github.com/mcpp-community/mcpp) — a modern,
module-first C++23 build & package management tool.

```sh
brew install mcpp-community/mcpp/mcpp-m
```

That single command taps this repository and installs mcpp; no separate
`brew tap` step is needed.

## Homebrew 6: trust the tap once

Homebrew 6 refuses to load a formula from an untrusted third-party tap. The
fully-qualified command above is exempt — Homebrew reads it as explicit intent
— but every **other** spelling is refused until you trust the tap:

```
Refusing to load formula mcpp-community/mcpp/mcpp-m from untrusted tap
mcpp-community/mcpp.
```

```sh
brew trust mcpp-community/mcpp
```

After that, the short forms and upgrades work:

```sh
brew install mcpp-m        # the formula
brew install mcpp-bin      # alias
brew upgrade mcpp-m
mcpp --version             # the command is always `mcpp`
```

Measured on macOS 14.8.7 / 15.7.7 / 26.5.2 with Homebrew 6.0.5 / 6.0.12 /
6.0.13: the fully-qualified install returns 0 on all three, `brew install
mcpp-m` and `brew install mcpp-community/mcpp/mcpp` return 1 until
`brew trust`, and 0 after. Upstream CI asserts the gate from both sides
(`ci-fresh-install.yml`, job `macos-brew-fresh`).

Removal is the usual `brew uninstall mcpp-m`.

## Why `mcpp-m` and not `mcpp`

`mcpp` in homebrew-core is [Matsui's C preprocessor](https://formulae.brew.sh/formula/mcpp),
an unrelated project that has held the name for years. A tap cannot take a name
that core already owns without the two sharing a Cellar directory, so the
formula is `mcpp-m` — the same reason upstream ships `mcpp-bin` / `mcpp-m` on
the AUR rather than `mcpp`.

`Aliases/` maps both `mcpp` and `mcpp-bin` to this formula, so
`brew install mcpp-community/mcpp/mcpp` also resolves here once the tap is
installed **and trusted** (see above — under Homebrew 6 the alias resolves
correctly and is then refused for lack of trust, which reads as the alias being
broken). Plain `brew install mcpp` (unqualified) still means the preprocessor —
that name belongs to core and always will.

## What gets installed, and where

The formula ships the **prebuilt release artifact** — byte-identical to what
upstream's `install.sh` one-liner downloads, verified against the `.sha256`
sidecar published beside it. From mcpp 2026.12.19.1 on that is the openkal
bundle: mcpp is an ok image, and the bundle's launcher starts this machine's
runner with the image of its architecture. The formula keeps only what this
machine runs.

| Path | Contents | Owner |
| --- | --- | --- |
| `$(brew --prefix)/bin/mcpp` | launcher script | Homebrew |
| `<Cellar>/mcpp-m/<ver>/libexec/bin/mcpp` | the bundle's launcher | Homebrew |
| `<Cellar>/mcpp-m/<ver>/libexec/lib/<arch>/mcpp.oke` | mcpp, the ok image of this architecture | Homebrew |
| `<Cellar>/mcpp-m/<ver>/libexec/libexec/okrun/<os>-<arch>/okrun` | the platform's runner for this machine | Homebrew |
| `~/.mcpp/` | registry, caches, logs, **toolchains** | you |

A release before the bundle is a platform archive: `libexec/bin/mcpp` is the
program and `libexec/registry/bin/xlings` the xlings released with it.

### Why a launcher instead of a plain symlink

mcpp takes `MCPP_HOME` from the directory it was installed into. Linked
straight into `bin`, that is the Cellar — so mcpp would write its registry,
caches and every downloaded toolchain into the versioned Cellar directory, and
`brew upgrade` would drop all of it on the next release.

The launcher pins the home, deferring to anything you exported yourself:

```sh
export MCPP_HOME="${MCPP_HOME:-$HOME/.mcpp}"
```

(a release before the bundle is also told of its xlings, through
`MCPP_VENDORED_XLINGS`). So per-user state lives in `~/.mcpp` and survives
upgrades; `rm -rf ~/.mcpp` resets mcpp without touching the Homebrew
installation.

## Platform support

| Platform | Status |
| --- | --- |
| macOS arm64 (Apple silicon), macOS 14+ | supported |
| macOS x86_64 (Intel), macOS 14+ | supported from mcpp 2026.12.19.1 (the bundle's runner); no artifact before it |
| Linux x86_64 / aarch64 (Homebrew on Linux) | supported |

The macOS runners state `minos 14.0`, which the formula declares as
`depends_on macos: :sonoma`.

First `mcpp build` downloads a toolchain (LLVM on macOS) into `~/.mcpp`. That
is a one-time cost per user, not per upgrade.

## Maintenance

`version` and the block between `# BEGIN release` and `# END release` in
`Formula/mcpp-m.rb` are machine-owned — don't hand-edit them. The script writes
the block for the form the release has: the bundle's one `url` and `sha256`, or
the three platform archives of a release before it.

```sh
./scripts/update-formula.sh              # follow upstream's latest release
./scripts/update-formula.sh 2026.12.19.1  # pin an exact version
```

The script reads the `.sha256` sidecars upstream publishes (it never re-hashes
a tarball it downloaded itself, which would only attest to its own download)
and aborts rather than commit a partially-rewritten formula.

`.github/workflows/bump-formula.yml` runs it on three triggers:

| Trigger | When |
| --- | --- |
| `repository_dispatch` (`mcpp-release`) | upstream's release pipeline pings this repo the moment a release finishes |
| `schedule` (daily) | catch-up, so the tap stays current even if the upstream ping is not configured |
| `workflow_dispatch` | manual pin or re-run |

## Other ways to install mcpp

- `xlings install mcpp` — upstream's recommended path, all platforms
- `curl -fsSL https://github.com/mcpp-community/mcpp/releases/latest/download/install.sh | bash`
- Arch Linux: `yay -S mcpp-bin`

## License

The formula and scripts here are Apache-2.0, matching
[mcpp](https://github.com/mcpp-community/mcpp) itself.
