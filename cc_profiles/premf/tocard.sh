#!/bin/sh
# tocard.sh BUILDDIR CARD : copies the slices to the dev card under commands-card.txt's names; never overwrites, verifies.
cd "$1"; paste -d' ' commands.txt commands-card.txt | tr -d '\r' | while read _ _ s a l _ _ d a2 l2; do
  [ -e "$2/$d" ] && { echo "EXISTS $d (not copied)"; continue; }
  cp -n "$s" "$2/$d"; cmp -s "$s" "$2/$d" && [ "$a$l" = "$a2$l2" ] && printf '%s ok, ' "$d" || echo "$d BAD"; done; sync; echo
