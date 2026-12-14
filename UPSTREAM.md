# Upstream

Dolerite packages started from a snapshot of the Omarchy package
repository. The upstream history was not imported.

| | |
|---|---|
| Repository | <https://github.com/omacom/omarchy-pkgs> |
| Commit | `9043460ca583d8f012c75f2321bfc0f39cb3649e` ("Release omarchy 4.5.0") |
| Commit date | 2026-11-05 00:46:30 UTC |

There is no matching tag upstream. This is the commit that released the
`omarchy` 4.5.0 package, matching the tag `v4.5.0` in `omacom/omarchy`.

## Changes made during the import

- Removed `.github/workflows/`, because the workflows publish to upstream's
  infrastructure.
- Added the Dolerite copyright line to [LICENSE](LICENSE). The upstream
  copyright notice stays.

## Earlier name

Until 2026-12-14 the project was called Nomarchy: this repository was
`nomarchs/nomarchy-pkgs` and the package repository `[nomarchy]` on
`nomarchy.dev`. Releases up to `v0.1.0rc2` carry that name.

Each `PKGBUILD` is covered by [LICENSE](LICENSE). The packaged software keeps
its own license, as declared in `license=()` of each `PKGBUILD`.
