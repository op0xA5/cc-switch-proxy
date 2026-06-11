# Release Build Notes

This repository builds `cc-switch-proxy` by downloading upstream `cc-switch`,
applying local patches, generating provider metadata, and compiling the
`src-tauri` Rust binary target.

## Make Targets

```text
make build
make build-target TARGET_TRIPLE=<rust-target>
make package-target TARGET_TRIPLE=<rust-target>
make package-all RELEASE_TARGETS="<target> <target> ..."
make github-release RELEASE_TARGETS="<target> <target> ..." RELEASE_TAG=<tag>
```

`package-target` writes `dist/cc-switch-proxy-<proxy-version>-<target>.tar.gz`.
The archive is install-prefix friendly:

```text
bin/cc-switch-proxy
lib/share/cc-switch/BUILDINFO.txt
lib/share/cc-switch/CC-SWITCH-LICENSE
lib/share/cc-switch/README.txt
```

For example, extracting to `/usr/local` installs the executable at
`/usr/local/bin/cc-switch-proxy` and metadata at
`/usr/local/lib/share/cc-switch`.

`github-release` creates a GitHub Release if the tag does not exist, or uploads
archives to an existing release with `--clobber`.

## Suggested Target Triples

Build on native runners when possible:

```text
aarch64-apple-darwin
x86_64-apple-darwin
x86_64-unknown-linux-gnu
aarch64-unknown-linux-gnu
x86_64-pc-windows-msvc
aarch64-pc-windows-msvc
```

Cross-compiling this crate from one host can fail because upstream `cc-switch`
pulls in Tauri and platform-native dependencies even though `cc-switch-proxy`
is a headless binary. Prefer GitHub Actions matrix builds on macOS, Ubuntu, and
Windows runners. Use local cross-compilation only after the target linker and
native dependencies are known to work.

## Required Local Tools

- Rust toolchain and Cargo.
- Rust targets, for example:

```sh
rustup target add aarch64-apple-darwin
rustup target add x86_64-apple-darwin
```

- Node.js, used by `scripts/extract-codex-provider-catalog.mjs`.
- `tar`, `git`, and standard POSIX shell tools.
- GitHub CLI `gh` for `make github-release`.

## GitHub Release Preparation

Before running `make github-release`, prepare:

- A GitHub remote with push access.
- `gh auth login`, or `GITHUB_TOKEN` with `contents:write`.
- A release tag, for example:

```sh
make github-release RELEASE_TAG=cc-switch-proxy-v0.1.0-cc-switch-3.16.1
```

Optional variables:

```text
GH_REPO=owner/repo
RELEASE_DRAFT=true
RELEASE_PRERELEASE=true
RELEASE_NOTES_FILE=path/to/notes.md
```

## Notes

- The default `RELEASE_TARGETS` is the current Rust host target only.
- Pass `RELEASE_TARGETS` explicitly for multi-platform packaging.
- Windows artifacts are still packed as `.tar.gz` as requested.
- Code signing, macOS notarization, and Windows signing are not handled here.
