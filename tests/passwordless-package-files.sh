#!/bin/bash
# Build both pairs from a synthetic source tree: the sudo grant command, its
# library, boot cleanup and revocation hook ship from settings, and no path
# ships from both packages, which pacman would refuse to install together.
# The stable pair also builds older pinned sources, which predate the hook and
# keep the grant command in the runtime.
set -euo pipefail

BUILD_ROOT=$(realpath "${BASH_SOURCE[0]%/*}/..")
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
fixture=$scratch/src/dolerite

mapfile -t files < "$BUILD_ROOT/tests/fixtures/settings-source-files"
files+=(
  bin/dolerite-update
  default/libalpm/hooks/00-dolerite-update-guard.hook
  default/libalpm/hooks/10-dolerite-hyprland-reload-pause.hook
  default/libalpm/hooks/90-dolerite-hyprland-reload-resume.hook
  install/dolerite-base.packages
  themes/fixture/colors.toml
  migrations/1788163635.sh
  shell/shell.qml
  version
)
for path in "${files[@]}"; do
  mkdir -p "$(dirname "$fixture/$path")"
  printf 'fixture for %s\n' "$path" > "$fixture/$path"
done
# The aarch64 recipe parses the HOOKS line.
cp "$BUILD_ROOT/tests/fixtures/settings-boot/dolerite_hooks-v4.0.4.conf" "$fixture/etc/mkinitcpio.conf.d/dolerite_hooks.conf"

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

hook=usr/share/libalpm/hooks/05-dolerite-passwordless-revoke.hook
boot_cleanup=etc/tmpfiles.d/dolerite-nopasswd-sudo.conf

build_recipe() { # build_recipe <recipe> <arch> <source> <output name>
  (
    export CARCH=$2 DOLERITE_SRC=$3
    export srcdir=${3%/dolerite} pkgdir=$scratch/$4
    backup=()
    # shellcheck disable=SC1090 # Exercise each recipe's actual package function.
    source "$BUILD_ROOT/pkgbuilds/$1/PKGBUILD"
    package
    printf '%s\n' "${depends[@]}" >"$scratch/$4.depends"
    printf '%s\n' "${provides[@]}" >"$scratch/$4.provides"
  ) >/dev/null
}

assert_disjoint() { # assert_disjoint <arch> <runtime output> <settings output>
  local overlap
  overlap=$(comm -12 <(cd "$scratch/$2-$1" && find . ! -type d | sort) <(cd "$scratch/$3-$1" && find . ! -type d | sort))
  [[ -z $overlap ]] || fail "$1: shipped by both $2 and $3:"$'\n'"$overlap"
}

for pair in dolerite:dolerite-settings; do
  runtime_recipe=${pair%%:*} settings_recipe=${pair#*:}

  # The scriptlets are what clear the hook's marker, and
  # passwordless-package-lifecycle.py only tests the file, not that it ships.
  registered=$(CARCH=x86_64 && source "$BUILD_ROOT/pkgbuilds/$settings_recipe/PKGBUILD" && echo "${install:-}")
  [[ $registered == "$settings_recipe.install" ]] ||
    fail "$settings_recipe does not register $settings_recipe.install"

  # The runtime needs the library settings provides, but only once installed:
  # the per-package builds resolve the top-level depends against what the
  # repository already publishes.
  build_depends=$(CARCH=x86_64 && source "$BUILD_ROOT/pkgbuilds/$runtime_recipe/PKGBUILD" && printf '%s\n' "${depends[@]}")
  ! grep -Fxq dolerite-security-functions <<<"$build_depends" ||
    fail "$runtime_recipe asks for dolerite-security-functions before building, which a published settings may not provide"

  for target_arch in x86_64 aarch64; do
    for recipe in "$runtime_recipe" "$settings_recipe"; do
      build_recipe "$recipe" "$target_arch" "$fixture" "$recipe-$target_arch"
    done
    runtime=$scratch/$runtime_recipe-$target_arch
    settings=$scratch/$settings_recipe-$target_arch

    for helper in dolerite-sudo-passwordless dolerite-security-functions; do
      cmp -s "$fixture/bin/$helper" "$settings/usr/bin/$helper" && [[ -x $settings/usr/bin/$helper ]] ||
        fail "$target_arch: $settings_recipe does not ship /usr/bin/$helper"
      [[ $(readlink "$settings/usr/share/dolerite/bin/$helper") == "/usr/bin/$helper" ]] ||
        fail "$target_arch: $settings_recipe does not link /usr/share/dolerite/bin/$helper"
    done
    cmp -s "$fixture/default/libalpm/hooks/05-dolerite-passwordless-revoke.hook" "$settings/$hook" &&
      [[ $(stat -c %a "$settings/$hook") == 644 ]] ||
      fail "$target_arch: $settings_recipe does not ship /$hook"
    cmp -s "$fixture/$boot_cleanup" "$settings/$boot_cleanup" ||
      fail "$target_arch: $settings_recipe does not ship /$boot_cleanup"
    [[ -x $runtime/usr/bin/dolerite-update && -f $runtime/usr/share/libalpm/hooks/00-dolerite-update-guard.hook ]] ||
      fail "$target_arch: $runtime_recipe lost its own commands or hooks"
    grep -Fxq dolerite-security-functions "$runtime.depends" ||
      fail "$target_arch: the $runtime_recipe package does not require dolerite-security-functions"
    grep -Fxq dolerite-security-functions "$settings.provides" ||
      fail "$target_arch: the $settings_recipe package does not provide dolerite-security-functions"

    assert_disjoint "$target_arch" "$runtime_recipe" "$settings_recipe"
    echo "PASS: $target_arch: $settings_recipe owns the sudo grant lifecycle and shares no file with $runtime_recipe"
  done
done

# An older pinned source (v4.0.6) has the grant command but no library or
# revocation hook: the stable runtime keeps shipping it, and settings neither
# takes it over nor provides the library.
legacy=$scratch/legacy/dolerite
mkdir -p "$(dirname "$legacy")"
cp -a "$fixture" "$legacy"
rm "$legacy/bin/dolerite-security-functions" "$legacy/default/libalpm/hooks/05-dolerite-passwordless-revoke.hook"
for target_arch in x86_64 aarch64; do
  for recipe in dolerite dolerite-settings; do
    build_recipe "$recipe" "$target_arch" "$legacy" "legacy-$recipe-$target_arch"
  done
  runtime=$scratch/legacy-dolerite-$target_arch
  settings=$scratch/legacy-dolerite-settings-$target_arch

  cmp -s "$legacy/bin/dolerite-sudo-passwordless" "$runtime/usr/bin/dolerite-sudo-passwordless" ||
    fail "$target_arch: dolerite dropped dolerite-sudo-passwordless for a source that predates the hook"
  [[ ! -e $settings/usr/bin/dolerite-sudo-passwordless && ! -e $settings/$hook ]] ||
    fail "$target_arch: dolerite-settings took over the grant command from a source that predates the hook"
  ! grep -Fxq dolerite-security-functions "$runtime.depends" ||
    fail "$target_arch: dolerite requires dolerite-security-functions from a source that does not ship it"
  ! grep -Fxq dolerite-security-functions "$settings.provides" ||
    fail "$target_arch: dolerite-settings provides dolerite-security-functions from a source that does not ship it"

  assert_disjoint "$target_arch" legacy-dolerite legacy-dolerite-settings
  echo "PASS: $target_arch: a source that predates the hook keeps the grant command in dolerite"
done
