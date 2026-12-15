#!/usr/bin/env bash
# Fails when a file in Casks/ differs from what scripts/render_cask.sh writes for its version and
# sha256, i.e. when a cask was edited by hand instead of through the template.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT
mkdir -p "${work}/scripts"
cp "${root}/scripts/render_cask.sh" "${root}/scripts/render_ai_disk_keeper.sh" "${work}/scripts/"

status=0
for cask in "${root}"/Casks/*.rb
do
  token="$(basename "${cask}" .rb)"
  version="$(sed -n 's/^  version "\(.*\)"$/\1/p' "${cask}")"
  sha256="$(sed -n 's/^  sha256 "\(.*\)"$/\1/p' "${cask}")"
  case "${token}" in
    ai-disk-keeper) renderer=render_ai_disk_keeper.sh ;;
    *) renderer=render_cask.sh ;;
  esac
  bash "${work}/scripts/${renderer}" "${token}" "${version}" "${sha256}" >/dev/null
  if ! diff -u "${work}/Casks/${token}.rb" "${cask}"
  then
    echo "Casks/${token}.rb differs from scripts/render_cask.sh: change the template and render again" >&2
    status=1
  fi
done
exit "${status}"
