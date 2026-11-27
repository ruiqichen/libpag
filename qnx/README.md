# QNX AArch64 build

This port cross-compiles a static libpag archive for QNX 7.1 AArch64 with Qt 6.7 and OpenGL ES. It was based on upstream commit `ef3fa3db8a532967ba3c21aa0a22005be51ccfe3`.

Start from a Git checkout of the desired release tag. Initialize your QNX SDP environment so that `qcc`, `q++`, `QNX_HOST`, and `QNX_TARGET` are available. Install CMake, Ninja, Git, curl, tar, and GNU patch. Point `QT_TARGET_PATH` to the QNX Qt installation and `QT_HOST_PATH` to the matching host Qt installation. The host path defaults to `gcc_64/` inside the target installation.

```sh
export QT_TARGET_PATH=/path/to/qnx/qt6
export QT_HOST_PATH=/path/to/host/qt6
./qnx/libpag-build.sh /path/to/build-libpag-qnx
```

The script builds from the checked-out commit, fetches dependency source archives at pinned revisions, and applies the QNX patch to the staged sources. Use a separate build directory when switching revisions.

The `sdk/` subdirectory of the build directory contains `include/pag/`, `lib/libpag.a`, and `licenses/`. Link the archive together with Qt 6 OpenGL, `c++fs`, and `z` on QNX. Keep the included license notices when redistributing the SDK.
