# mcpp — modern C++23 build & package management tool.
#
# This formula ships the SAME prebuilt release artifact that upstream's
# `install.sh` one-liner downloads (mcpp-community/mcpp → release.yml): the
# openkal bundle from mcpp 2026.12.19.1 on, a platform archive before it.
#
# Why `mcpp-m` and not `mcpp`: homebrew-core already owns the name `mcpp`
# (Matsui's C preprocessor). Same collision as Arch, where upstream ships
# `mcpp-bin` / `mcpp-m`. `Aliases/` maps both of those spellings here, so
# `brew install mcpp-community/mcpp/mcpp` works too once the tap is present.
#
# version and the release block (url / sha256 and what they require) are
# rewritten by scripts/update-formula.sh — the bump workflow owns them, so
# don't hand-edit them.
class McppM < Formula
  desc "Modern C++23 build and package management tool (module-first)"
  homepage "https://github.com/mcpp-community/mcpp"
  version "2026.12.18.1"
  license "Apache-2.0"

  # mcpp keeps its package index in sync over git.
  depends_on "git"

  # BEGIN release -- scripts/update-formula.sh writes this block for the form
  # the release has: one openkal bundle (mcpp 2026.12.19.1 on), or a platform
  # archive per host (earlier releases).
  on_macos do
    # The release publishes an arm64-only macOS archive, built with minos 14.0.
    depends_on arch: :arm64
    depends_on macos: :sonoma

    url "https://github.com/mcpp-community/mcpp/releases/download/v2026.12.18.1/mcpp-2026.12.18.1-macosx-arm64.tar.gz"
    sha256 "b638e29cb49647fbe2bc4dee9b08115c7d8bab95fcc02251284614018e0d3803"
  end

  on_linux do
    on_intel do
      url "https://github.com/mcpp-community/mcpp/releases/download/v2026.12.18.1/mcpp-2026.12.18.1-linux-x86_64.tar.gz"
      sha256 "e8ff962b8b75fdf490343888c67735002b5ab209149f97723d9e870dc6e33a32"
    end
    on_arm do
      url "https://github.com/mcpp-community/mcpp/releases/download/v2026.12.18.1/mcpp-2026.12.18.1-linux-aarch64.tar.gz"
      sha256 "d4e3f62535bc4bcfb952454b7a2c1a69d57de44e7425f3c90732b8386bb6efa1"
    end
  end
  # END release

  livecheck do
    url :homepage
    strategy :github_latest
  end

  def install
    # The release is a self-contained tree. Keep it under libexec and put a
    # launcher on PATH — see the wrapper comment below for why a plain
    # `bin.install` would break every write mcpp makes.
    bundle = File.directory?("libexec/okrun")
    if bundle
      # The openkal bundle: mcpp is an ok image, and the bundle's launcher
      # (bin/mcpp) starts this machine's runner with the image of its
      # architecture. Only what this machine runs is kept.
      arch = Hardware::CPU.arm? ? "aarch64" : "x86_64"
      host = "#{OS.mac? ? "macos" : "linux"}-#{arch}"
      (libexec/"bin").install "bin/mcpp"
      (libexec/"lib").install "lib/#{arch}"
      (libexec/"libexec/okrun").install "libexec/okrun/#{host}"
    else
      libexec.install "bin"
      libexec.install "registry" if File.directory?("registry")
    end

    # mcpp WRITES at runtime: registry, BMI/metadata caches, logs and every
    # toolchain it downloads (hundreds of MB). It takes MCPP_HOME from the
    # directory it was installed into, so it would be the Cellar version dir —
    # `brew upgrade` would then silently drop every installed toolchain.
    # Pin the home, deferring to a value the user already exported. Mirrors
    # the Arch launcher (upstream tools/aur). An archive release also carries
    # an xlings, which its mcpp is told of.
    #
    # bin.mkpath first: nothing has created <prefix>/bin at this point (the
    # payload went to libexec), and Homebrew's Pathname#write does not make
    # parent directories — write_env_script mkpaths by hand for this reason.
    bin.mkpath
    xlings = bundle ? "" : %Q(export MCPP_VENDORED_XLINGS="${MCPP_VENDORED_XLINGS:-#{libexec}/registry/bin/xlings}"\n)
    (bin/"mcpp").write <<~SH
      #!/bin/sh
      export MCPP_HOME="${MCPP_HOME:-$HOME/.mcpp}"
      #{xlings}exec "#{libexec}/bin/mcpp" "$@"
    SH
    chmod 0755, bin/"mcpp"

    prefix.install "LICENSE" if File.exist?("LICENSE")
    doc.install "README.md" if File.exist?("README.md")
  end

  def caveats
    <<~EOS
      mcpp keeps per-user state in ~/.mcpp (registry, caches, toolchains).
      Override with MCPP_HOME=<dir>; remove ~/.mcpp to reset.

      The first `mcpp build` downloads a toolchain (LLVM on macOS) and may
      take a while. It is cached in ~/.mcpp and survives `brew upgrade`.

      Homebrew 6 gates third-party taps. You reached this formula through a
      fully-qualified name, which Homebrew reads as explicit intent — but
      `brew install mcpp-m`, `brew install mcpp-community/mcpp/mcpp` and
      `brew upgrade mcpp-m` are refused as "untrusted tap" until you run:

        brew trust mcpp-community/mcpp
    EOS
  end

  test do
    assert_match version.to_s, shell_output("#{bin}/mcpp --version")
    assert_match "Usage:", shell_output("#{bin}/mcpp --help")

    # The launcher must pin MCPP_HOME outside the Cellar, or `brew upgrade`
    # would take the user's toolchains with it. Asserted statically: the
    # commands that would print the resolved home (`mcpp self env`) bootstrap
    # the sandbox over the network, which has no place in a formula test.
    launcher = (bin/"mcpp").read
    assert_match(/MCPP_HOME="\$\{MCPP_HOME:-\$HOME\/\.mcpp\}"/, launcher)
    assert_predicate libexec/"bin/mcpp", :executable?
  end
end
