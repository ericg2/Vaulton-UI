#!/usr/bin/env bash
# Run the Flutter test suite with real compilers ahead of ccache symlinks.
#
# Some Linux images place /usr/lib64/ccache (which contains clang/gcc/cc
# symlinks to ccache) before /usr/bin in PATH. Flutter's native-asset build
# resolves those symlinks and invokes ccache directly, so compiler flags such
# as -fPIC are parsed as ccache options and the build fails. Prepending /usr/bin
# keeps the real compiler binaries in front for this command only.
set -euo pipefail
export PATH="/usr/bin:$PATH"
exec flutter test "$@"
