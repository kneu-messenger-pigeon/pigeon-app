#!/usr/bin/env bash
# Rebuilds the tables of README.md between the "Start service list" and "End service list"
# markers and between the "Start packages list" and "End packages list" markers.
#
# Services are the ghcr.io images of docker-compose.base.yml, commented-out ones included.
# An image the pigeon monorepo builds (one listed in its build/images) links to its directory
# there; any other image links to the repository of its name. Packages are the directories of
# pkg/ in the monorepo and the other modules with "kneu" in their path that its go.mod requires.
# Each row shows the badges of the README of its directory or repository.
#
# The monorepo is read from a partial clone, which fetches only the files read. If it cannot
# be cloned, README.md is left as it is: the deploy must not fail because of its README.
set -e

ORG=kneu-messenger-pigeon
MONOREPO=$ORG/pigeon
BRANCH=main

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

if ! git clone --quiet --depth 1 --filter=blob:none --no-checkout --branch "$BRANCH" \
  "https://github.com/$MONOREPO.git" "$tmp/pigeon"; then
  echo "Cannot clone $MONOREPO: README.md is left as it is" >&2
  exit 0
fi

# a file of the monorepo, empty if it is not there
monorepo_file() { git -C "$tmp/pigeon" show "HEAD:$1" 2>/dev/null || true; }

# "<image> <directory>" of each image the monorepo builds
monorepo_file build/images | grep -vE '^[[:space:]]*(#|$)' | awk '{ print $1, $2 }' >"$tmp/images" || true

# the README of a repository other than the monorepo, empty if it cannot be read
repository_readme() { curl --fail -s "https://raw.githubusercontent.com/$1/$BRANCH/README.md" || true; }

# a table row: name, link and README content
row() {
  local build_badge codecov_badge
  build_badge=$(grep "actions/workflows/.*/badge.svg" <<<"$3" || true)
  codecov_badge=$(grep "https://codecov.io/.*/badge.svg" <<<"$3" || true)
  echo "| [$1]($2) | ${build_badge} | ${codecov_badge} |"
}

service_rows() {
  local image dir
  grep -o "ghcr\.io/$ORG/[^:[:space:]]*" docker-compose.base.yml | sed "s|ghcr\.io/$ORG/||" |
    while read -r image; do
      >&2 echo "Put service ${image} to readme"
      dir=$(awk -v image="$image" '$1 == image { print $2 }' "$tmp/images")
      if [ -n "$dir" ]; then
        row "$image" "https://github.com/$MONOREPO/tree/$BRANCH/$dir" "$(monorepo_file "$dir/README.md")"
      else
        row "$image" "https://github.com/$ORG/$image" "$(repository_readme "$ORG/$image")"
      fi
    done
}

package_rows() {
  local dir module
  git -C "$tmp/pigeon" ls-tree -d --name-only HEAD pkg/ | sort | while read -r dir; do
    >&2 echo "Put package ${dir} to readme"
    row "${dir#pkg/}" "https://github.com/$MONOREPO/tree/$BRANCH/$dir" "$(monorepo_file "$dir/README.md")"
  done

  monorepo_file go.mod | grep -o "github\.com/\S*kneu\S*" | grep -vxF "github.com/$MONOREPO" |
    sed 's|^github\.com/||' | sort -u | while read -r module; do
      >&2 echo "Put package ${module} to readme"
      row "$module" "https://github.com/$module" "$(repository_readme "$module")"
    done
}

serviceListStarted=false
packagesListStarted=false

serviceListWritten=false
packagesListWritten=false

while IFS= read -r LINE; do
  if ! $serviceListStarted && ! $packagesListStarted; then
    echo "$LINE"
  fi

  if [ "$LINE" == "[comment]: <> (Start service list)" ]; then
    serviceListStarted=true
    echo ""
    echo "| Service | Release status | Codecov |"
    echo "|---------|----------------|---------|"
    service_rows
    echo ""
    serviceListWritten=true

  elif [ "$LINE" == "[comment]: <> (End service list)" ]; then
    serviceListStarted=false
    echo "$LINE"
  fi

  if [ "$LINE" == "[comment]: <> (Start packages list)" ]; then
    packagesListStarted=true
    echo ""
    echo "| Package | Release status | Codecov |"
    echo "|---------|----------------|---------|"
    package_rows
    echo ""
    packagesListWritten=true

  elif [ "$LINE" == "[comment]: <> (End packages list)" ]; then
    packagesListStarted=false
    echo "$LINE"
  fi

done <README.md >tmp.README.md

if ! $serviceListWritten; then
  echo "Service list was not written. Start tag not found"
  exit 15
fi

if ! $packagesListWritten; then
  echo "Packages list was not written. Start tag not found"
  exit 16
fi

rm README.md && mv tmp.README.md README.md
