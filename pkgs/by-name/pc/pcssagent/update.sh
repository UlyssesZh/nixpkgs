#!/usr/bin/env nix-shell
#!nix-shell -i bash -p curl gnused nix jq common-updater-scripts

set -euo pipefail

url='https://download.se.com/files?p_enDocType=Software+-+Release&p_Doc_Ref=SPD-PCSS_LNX_EN'

# The unqualified URL serves the latest release. Inspect Content-Disposition
# without downloading the archive, then fetch the filename-qualified URL.
filename=$(curl --fail --silent --show-error --location --head "$url" |
    sed -nE 's/^[Cc]ontent-[Dd]isposition:.*(pcssagent-[0-9.]+-[0-9]+-EN\.x86_64\.tar\.gz).*/\1/p' |
    tail -n1)
pattern='^pcssagent-([0-9]+\.[0-9]+\.[0-9]+-[0-9]+)-EN\.x86_64\.tar\.gz$'
if [[ ! $filename =~ $pattern ]]; then
    echo "Could not determine the latest pcssagent release filename: $filename" >&2
    exit 1
fi
version=${BASH_REMATCH[1]}
source_url="$url&p_File_Name=$filename"

current_version=$(nix --extra-experimental-features nix-command eval --raw -f . pcssagent.version)
if [[ $version == "$current_version" ]]; then
    echo "pcssagent is up to date ($version)"
    exit 0
fi

hash=$(nix --extra-experimental-features nix-command store prefetch-file --json "$source_url" | jq -r .hash)
update-source-version pcssagent "$version" "$hash"
