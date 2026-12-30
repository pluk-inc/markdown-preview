#!/bin/sh
set -eu

export HOMEBREW_NO_INSTALL_CLEANUP=1 HOMEBREW_NO_ENV_HINTS=1
brew install odin
odin version

defaults write -g AppleLanguages -array en-US
