#!/bin/zsh
# Lädt Sunshine in einer festen Version, wendet den Patch an und baut beide Programme nach dist/.
set -e
cd "${0:A:h}"
COMMIT=44f9ed981ea80b55648623a37338ed15181b8164
VERSION=2026.1202.2141
JOBS=${JOBS:-$(sysctl -n hw.ncpu)}

BREW=$(brew --prefix)
SUN=$BREW/opt/sunshine-beta
[[ -d $SUN/sunshine/assets/web ]] || { echo "Bitte zuerst sunshine-beta über Homebrew installieren (siehe README)."; exit 1; }
for p in cmake ninja pkg-config git swiftc; do command -v $p >/dev/null || { echo "Es fehlt: $p (siehe README)"; exit 1; }; done

mkdir -p build dist
SRC=build/sunshine
if [[ ! -f $SRC/.patch-fertig ]] || ! cmp -s patches/sunshine-teams.patch $SRC/.patch-fertig; then
  rm -rf $SRC
  git init -q $SRC
  git -C $SRC remote add origin https://github.com/LizardByte/Sunshine.git
  git -C $SRC fetch -q --depth 1 origin $COMMIT
  git -C $SRC checkout -q FETCH_HEAD
  git -C $SRC submodule update -q --init --recursive --depth 1
  git -C $SRC apply "$PWD/patches/sunshine-teams.patch"
  cp patches/sunshine-teams.patch $SRC/.patch-fertig
fi

export BRANCH= BUILD_VERSION=$VERSION COMMIT
cmake -S $SRC -B $SRC/build -G Ninja -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_PREFIX_PATH=$BREW -DOPENSSL_ROOT_DIR=$BREW/opt/openssl@4 -DCMAKE_INSTALL_PREFIX=$SUN \
  -DSUNSHINE_ASSETS_DIR=sunshine/assets -DSUNSHINE_BUILD_HOMEBREW=ON \
  -DBOOST_USE_STATIC=OFF -DBUILD_DOCS=OFF -DBUILD_TESTS=OFF -DNPM=/usr/bin/true
nice ninja -C $SRC/build -j$JOBS sunshine

APP="dist/Sunshine Teams.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp $SRC/build/sunshine "$APP/Contents/MacOS/sunshine-teams"
cp $SRC/build/Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - --identifier local.sunshine-teams.host "$APP"

# Manche Versionen der Command Line Tools enthalten eine doppelte Moduldatei. Sie wird nur für diesen Bau ausgeblendet.
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
D=/Library/Developer/CommandLineTools/usr/include/swift
EXTRA=()
if [[ -f $D/module.modulemap && -f $D/bridging.modulemap ]]; then
  : > "$T/leer.modulemap"
  cat > "$T/overlay.yaml" <<Y
{"version":0,"case-sensitive":"false","roots":[{"type":"directory","name":"$D","contents":[{"type":"file","name":"module.modulemap","external-contents":"$T/leer.modulemap"}]}]}
Y
  EXTRA=(-vfsoverlay "$T/overlay.yaml" -Xcc -ivfsoverlay -Xcc "$T/overlay.yaml" -module-cache-path "$T/cache")
fi
swiftc -swift-version 5 -O "${EXTRA[@]}" TeamZeiger.swift -o dist/TeamZeiger
cp steuerseite.html dist/
echo "Fertig. Weiter mit ./installieren.sh"
