#!/bin/sh
# Lists the walk classes an iPhone walks, one a line: every class of Apps/Apple/UITests, a file named for it, but those
# that walk the wide window, which override `layout` with `.wide` as PaneWalks does and every walk of which an iPhone
# skips. The override is looked for with the file's `//` comments taken out and its lines joined, so it is found
# however it is spread over lines (#237). The classes left out are named on standard error. The workflow `Walks` runs
# a job for each class this prints.
#
# usage: scripts/walk-classes.sh [DIRECTORY]
#   DIRECTORY  where the walk classes are, Apps/Apple/UITests unless given
set -eu

dir=${1:-"$(dirname "$0")/../Apps/Apple/UITests"}
wide='(class|static) var layout *: *Layout *\{ *(return )?(Layout)?\.wide *\}'
left=""
for file in "$dir"/*Walks.swift; do
  [ -f "$file" ] || { echo "walk-classes: no walk class in $dir" >&2; exit 1; }
  class=$(basename "$file" .swift)
  if sed 's://.*$::' "$file" | tr -s '[:space:]' ' ' | grep -qE -- "$wide"; then
    left="$left $class"
  else
    echo "$class"
  fi
done
echo "walk-classes: left out, walking the wide window:${left:- none}" >&2
