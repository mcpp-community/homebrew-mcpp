#!/usr/bin/env bash
# update-formula.sh — point Formula/mcpp-m.rb at an upstream mcpp release.
#
#   ./scripts/update-formula.sh            # latest published release
#   ./scripts/update-formula.sh 2026.12.19.1
#
# Rewrites exactly two things: `version`, and the block between `# BEGIN
# release` and `# END release`, for the form the release has:
#
#   the openkal bundle (mcpp 2026.12.19.1 on)  one url/sha256 for every host;
#                                              the runners need macOS 14
#   platform archives (earlier releases)       macOS arm64, Linux x86_64 and
#                                              Linux aarch64, each its url/sha256
#
# Everything else in the formula is hand-maintained and left untouched; its
# `install` takes either tree.
#
# The sha256 values come from the `.sha256` sidecars upstream publishes next
# to every asset — the same ones install.sh verifies against. We never
# re-hash a downloaded tarball here: that would attest to what we happened to
# download, not to what upstream released.
set -euo pipefail

REPO="mcpp-community/mcpp"
BASE="https://github.com/${REPO}/releases/download"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FORMULA="${ROOT}/Formula/mcpp-m.rb"

# Authenticated API calls when a token is around (CI): the anonymous rate
# limit is 60/h per IP and shared with every other job on the runner.
api() {
    if [[ -n "${GH_TOKEN:-${GITHUB_TOKEN:-}}" ]]; then
        curl -fsSL -H "Authorization: Bearer ${GH_TOKEN:-${GITHUB_TOKEN}}" "$@"
    else
        curl -fsSL "$@"
    fi
}

VERSION="${1:-}"
if [[ -z "$VERSION" ]]; then
    # Buffer the response instead of piping into `grep -m1`: an early-exiting
    # reader closes the pipe under curl, which then fails with error 23 and
    # takes the whole `pipefail` pipeline down with it.
    latest_json=$(api "https://api.github.com/repos/${REPO}/releases/latest")
    VERSION=$(printf '%s\n' "$latest_json" | grep '"tag_name"' | head -1 \
              | sed -E 's/.*"v?([^"]+)".*/\1/')
    [[ -n "$VERSION" ]] || { echo "error: cannot resolve latest release" >&2; exit 1; }
fi
VERSION="${VERSION#v}"
echo ":: target version ${VERSION}"

fetch_sha() {  # $1 = asset name; the sidecar's digest, or nothing when there is none
    local url="${BASE}/v${VERSION}/${1}.sha256"
    local out
    out=$(curl -fsSL "$url" 2>/dev/null) || return 1
    # Sidecar format: "<sha256>  <filename>"
    awk '{print $1; exit}' <<<"$out"
}
check_sha() { [[ "$1" =~ ^[0-9a-f]{64}$ ]] || { echo "error: bad sha256 '$1'" >&2; exit 1; }; }
url_of() { echo "${BASE}/v${VERSION}/$1"; }

BLOCK=$(mktemp)
TMP=$(mktemp)
trap 'rm -f "$TMP" "$BLOCK"' EXIT

if SHA_BUNDLE=$(fetch_sha "mcpp-${VERSION}-openkal-bundle.tar.gz"); then
    check_sha "$SHA_BUNDLE"
    echo ":: openkal bundle  ${SHA_BUNDLE}"
    FORM=bundle
    cat > "$BLOCK" <<EOF
  # BEGIN release -- scripts/update-formula.sh writes this block for the form
  # the release has: one openkal bundle (mcpp 2026.12.19.1 on), or a platform
  # archive per host (earlier releases).
  #
  # The openkal bundle runs on macOS 14 and later (its runners state that
  # floor), on Apple silicon and Intel, and on Linux x86_64 and aarch64.
  on_macos do
    depends_on macos: :sonoma
  end

  url "$(url_of "mcpp-${VERSION}-openkal-bundle.tar.gz")"
  sha256 "${SHA_BUNDLE}"
  # END release
EOF
else
    SHA_MAC=$(fetch_sha "mcpp-${VERSION}-macosx-arm64.tar.gz") || { echo "error: ${VERSION} has neither a bundle nor a macosx-arm64 sidecar" >&2; exit 1; }
    SHA_X64=$(fetch_sha "mcpp-${VERSION}-linux-x86_64.tar.gz") || { echo "error: no linux-x86_64 sidecar at ${VERSION}" >&2; exit 1; }
    SHA_ARM=$(fetch_sha "mcpp-${VERSION}-linux-aarch64.tar.gz") || { echo "error: no linux-aarch64 sidecar at ${VERSION}" >&2; exit 1; }
    for s in "$SHA_MAC" "$SHA_X64" "$SHA_ARM"; do check_sha "$s"; done
    echo ":: macosx-arm64  ${SHA_MAC}"
    echo ":: linux-x86_64  ${SHA_X64}"
    echo ":: linux-aarch64 ${SHA_ARM}"
    FORM=archives
    cat > "$BLOCK" <<EOF
  # BEGIN release -- scripts/update-formula.sh writes this block for the form
  # the release has: one openkal bundle (mcpp 2026.12.19.1 on), or a platform
  # archive per host (earlier releases).
  on_macos do
    # The release publishes an arm64-only macOS archive, built with minos 14.0.
    depends_on arch: :arm64
    depends_on macos: :sonoma

    url "$(url_of "mcpp-${VERSION}-macosx-arm64.tar.gz")"
    sha256 "${SHA_MAC}"
  end

  on_linux do
    on_intel do
      url "$(url_of "mcpp-${VERSION}-linux-x86_64.tar.gz")"
      sha256 "${SHA_X64}"
    end
    on_arm do
      url "$(url_of "mcpp-${VERSION}-linux-aarch64.tar.gz")"
      sha256 "${SHA_ARM}"
    end
  end
  # END release
EOF
fi

# The version line, and the release block replaced whole.
awk -v ver="$VERSION" -v block="$BLOCK" '
/^[ \t]*# BEGIN release/ { while ((getline line < block) > 0) print line; skip = 1; next }
skip && /^[ \t]*# END release/ { skip = 0; next }
skip { next }
/^[ \t]*version "/ { ind = $0; sub(/[^ \t].*$/, "", ind); print ind "version \"" ver "\""; next }
{ print }
' "$FORMULA" > "$TMP"

# Post-conditions. A silently-unmatched pattern would leave the formula
# pointing at the previous release with a fresh version string — the one
# failure mode that still installs, and installs the wrong thing.
count() { grep -cF "$1" "$TMP" || true; }
[[ "$(count "version \"${VERSION}\"")" == 1 ]] || { echo "error: version not rewritten" >&2; exit 1; }
[[ "$(count "# BEGIN release")" == 1 && "$(count "# END release")" == 1 ]] || { echo "error: the release block is not one block" >&2; exit 1; }
if [[ "$FORM" == bundle ]]; then
    [[ "$(count "/v${VERSION}/mcpp-${VERSION}-openkal-bundle.tar.gz")" == 1 ]] || { echo "error: expected the bundle url at ${VERSION}" >&2; exit 1; }
    [[ "$(count "sha256 \"${SHA_BUNDLE}\"")" == 1 ]] || { echo "error: sha256 ${SHA_BUNDLE} not placed" >&2; exit 1; }
else
    [[ "$(count "/v${VERSION}/mcpp-${VERSION}-")" == 3 ]] || { echo "error: expected 3 urls at ${VERSION}" >&2; exit 1; }
    for s in "$SHA_MAC" "$SHA_X64" "$SHA_ARM"; do
        [[ "$(count "sha256 \"${s}\"")" == 1 ]] || { echo "error: sha256 ${s} not placed" >&2; exit 1; }
    done
fi
if command -v ruby >/dev/null 2>&1; then
    ruby -c "$TMP" >/dev/null \
        || { echo "error: rewritten formula is not valid Ruby" >&2; exit 1; }
fi

if cmp -s "$TMP" "$FORMULA"; then
    echo ":: already at ${VERSION} — nothing to do"
    exit 0
fi
cat "$TMP" > "$FORMULA"
echo ":: Formula/mcpp-m.rb updated to ${VERSION} (${FORM})"
