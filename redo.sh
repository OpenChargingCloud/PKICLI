#!/bin/sh
#
# Re-register the submodules listed in .gitmodules (e.g. after recreating a
# repository from a working tree without submodule gitlinks).

set -e

git config -f .gitmodules --get-regexp '^submodule\..*\.path$' |
    while read -r path_key path
    do
        url_key=$(printf '%s\n' "$path_key" | sed 's/\.path$/.url/')
        url=$(git config -f .gitmodules --get "$url_key")
        git submodule add "$url" "$path"
    done
