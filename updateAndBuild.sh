#!/bin/bash
#
# Pull everything — advancing every submodule to its master tip rather than
# staying at the pinned gitlinks — and build it.

set -e

cd "$(dirname "$0")"

git pull --ff-only
git submodule update --init --recursive
git submodule foreach git checkout master
git submodule foreach git pull --ff-only
# No npm here: the build runs "npm ci" itself whenever the frontend's
# package.json or package-lock.json changed (see libs/PKI/PKI/PKI.csproj).
#dotnet build PKICLI.slnx --configuration Release
dotnet build PKICLI.slnx
