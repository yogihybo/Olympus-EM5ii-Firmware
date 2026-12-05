#!/bin/sh
cd "$(dirname "$0")"
python3 em5ii_patch.py "$@"
printf "
Press Enter to close. "
read _
