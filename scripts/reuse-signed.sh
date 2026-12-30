#!/usr/bin/env bash
# Puts the signed rsm-release.exe of the newest release at the given path when nothing it is built from
# has changed since, because a file that is already signed is never signed again (docs/CODE_SIGNING.md).
#
#   scripts/reuse-signed.sh output.exe
#
# Leaves no file there when it changed or nothing is published. Fails, before anything is signed, when the
# published file should be usable but is not. RSM_RESIGN=true signs it again on purpose.
set -euo pipefail
out="$1"
repo="${GITHUB_REPOSITORY:?}"
signer="CN=James Paull, O=James Paull, L=New Bedford, S=ma, C=US"
if [ "${RSM_RESIGN:-}" = true ]; then echo "Signing rsm-release.exe again, as asked."; exit 0; fi
tag="$(gh api "repos/$repo/releases?per_page=100" --jq '[.[]|select(.draft|not)][0].tag_name // ""')"
if [ -z "$tag" ]; then echo "Nothing is published yet."; exit 0; fi
git fetch -q --depth=1 origin "+refs/tags/$tag:refs/tags/$tag"

# The packages of this module that the program is built from. Go is compared below. A package from
# another module would need go.sum compared too, so then the file counts as changed.
module="$(go list -m)"
deps="$(GOOS=windows GOARCH=amd64 go list -deps -f '{{if not .Standard}}{{.ImportPath}}{{end}}' ./cmd/rsm-release | tr -d '\r')"
paths=()
while read -r p; do
  case "$p" in
    "$module"/*) paths+=("${p#"$module"/}");;
    "") ;;
    *) paths+=(go.sum);;
  esac
done <<<"$deps"
changed="$(git diff --name-only --ignore-cr-at-eol "refs/tags/$tag" -- "${paths[@]}" ':(exclude)*_test.go')"
if [ -n "$changed" ]; then echo "rsm-release.exe changed since $tag:"; echo "$changed"; exit 0; fi

work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
gh release download "$tag" --repo "$repo" --pattern '*-windows-x64.zip*' --dir "$work"
(cd "$work" && sha256sum -c --quiet ./*.sha256 && { python3 -c 1 2>/dev/null && py=python3 || py=python; "$py" -m zipfile -e ./*.zip x; })
file="$(find "$work/x" -name rsm-release.exe)"
[ -f "$file" ] || { echo "::error::Nothing was signed. $tag has no rsm-release.exe to reuse."; exit 1; }
was="$(go version "$file" | tr -d '\r' | sed 's/.*: //')"
now="$(go env GOVERSION | tr -d '\r')"
if [ "$was" != "$now" ]; then echo "rsm-release.exe of $tag was built with $was, now $now is used."; exit 0; fi
native="$file"; if command -v cygpath >/dev/null; then native="$(cygpath -w "$file")"; fi
status="$(RSM_FILE="$native" powershell.exe -NoProfile -NonInteractive -Command '$s = Get-AuthenticodeSignature -FilePath $env:RSM_FILE; "$($s.Status)|$([bool]$s.TimeStamperCertificate)|$($s.SignerCertificate.Subject)"' | tr -d '\r')"
if [ "$status" != "Valid|True|$signer" ]; then
  echo "::error::Nothing was signed. rsm-release.exe has not changed since $tag, but the signed one there cannot be reused ($status). Find out why, or run the workflow by hand with resign."
  exit 1
fi
cp "$file" "$out"
echo "The signed rsm-release.exe of $tag is reused."
