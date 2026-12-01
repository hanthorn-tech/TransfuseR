#!/usr/bin/env bash
# Build the TransfuseR for Linux desktop package (stand-alone, no Docker, no administrator rights):
#   scripts/package-linux.sh --fetch <downloads folder>            fetch the Linux builds of the bundled programs
#   scripts/package-linux.sh <downloads folder> <data file .tfr> <output folder>
#
# The downloads folder holds (x86-64 Linux):
#   apt/                 PostgreSQL 16 packages from the Ubuntu archive (postgresql-16, postgresql-client-16, libpq5, libpq-dev .deb files)
#   jre.tgz              Eclipse Temurin 21 JRE
#   keycloak.zip         Keycloak 26.0.8 (platform-independent)
#   node.txz             Node.js 22 for Linux
#   pandoc.tgz           pandoc for Linux
#   tinytex.tgz          TinyTeX, for the PDF reports
# The web application is built here as a self-contained server (NEXT_OUTPUT=standalone) from the committed sources (HEAD).
# R itself is not bundled: setup uses the R installed on the computer and installs the R packages from CRAN.
set -euo pipefail
cd "$(dirname "$0")/.."
DOCKER=${DOCKER:-docker}
TARGET=x86_64-linux-gnu

if [ "${1:-}" = "--fetch" ]; then
  d=${2:?"usage: scripts/package-linux.sh --fetch <downloads folder>"}; mkdir -p "$d/apt"
  get() { [ -s "$d/$2" ] || curl -sSfL -o "$d/$2" "$1"; echo "  $2"; }
  ( cd "$d/apt" && apt-get download postgresql-16 postgresql-client-16 libpq5 libpq-dev )
  get "https://github.com/adoptium/temurin21-binaries/releases/download/jdk-21.0.13%2B9/OpenJDK21U-jre_x64_linux_hotspot_21.0.13_9.tar.gz" jre.tgz
  get https://nodejs.org/dist/v22.23.5/node-v22.23.5-linux-x64.tar.xz node.txz
  get https://github.com/jgm/pandoc/releases/download/3.14/pandoc-3.14-linux-amd64.tar.gz pandoc.tgz
  get https://github.com/rstudio/tinytex-releases/releases/download/v2026.11/TinyTeX-v2026.11.tar.gz tinytex.tgz
  get https://github.com/keycloak/keycloak/releases/download/26.0.8/keycloak-26.0.8.zip keycloak.zip
  exit 0
fi

dl=${1:?"usage: scripts/package-linux.sh <downloads folder> <data file .tfr> <output folder>"}; data=${2:?"data file"}; outdir=${3:?"output folder"}
for f in apt jre.tgz keycloak.zip node.txz pandoc.tgz tinytex.tgz; do [ -e "$dl/$f" ] || { echo "$dl/$f is missing: run scripts/package-linux.sh --fetch $dl"; exit 1; }; done
[ -s "$data" ] || { echo "$data is missing"; exit 1; }
build=$(head -1 VERSION); slug=$(echo "$build" | tr ' ' '-')
name="TransfuseR-Linux-$slug"
stage=$(mktemp -d); trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/app" "$stage/tools" "$stage/pkg/$name/payload" "$stage/pkg/$name/data"

echo "1. Web application (self-contained server)"
git archive HEAD web | tar -x -C "$stage"
$DOCKER run --rm -v "$stage/web:/app" -w /app -e NEXT_TELEMETRY_DISABLED=1 -e NEXT_OUTPUT=standalone node:22-bookworm-slim \
  sh -c "npm install --no-audit --no-fund >/dev/null 2>&1 && npm run build >/dev/null && chown -R $(id -u):$(id -g) /app"
cp -r "$stage/web/.next/standalone" "$stage/app/web"
mkdir -p "$stage/app/web/.next"; cp -r "$stage/web/.next/static" "$stage/app/web/.next/static"
[ -d "$stage/web/public" ] && cp -r "$stage/web/public" "$stage/app/web/public"
rm -rf "$stage/app/web/node_modules/@img" "$stage/app/web/node_modules/sharp"
if find "$stage/app/web" -name '*.node' | grep -q .; then echo "A native module is left in the web application:"; find "$stage/app/web" -name '*.node'; exit 1; fi
# The Node.js binary used here must match the bundled runtime (Node.js 22) for native modules; the app uses none.

echo "2. Dashboard, reports and importers (R)"
git archive HEAD r shiny reports VERSION LICENSE THIRD-PARTY-NOTICES.md SECURITY.md | tar -x -C "$stage/app"
rm -rf "$stage/app/r/tests" "$stage/app/reports/out"

echo "3. Bundled programs"
# PostgreSQL 16 from the Ubuntu archive packages, unpacked in the Ubuntu layout so that the binaries find their share files
# by their own location. The shared libraries it needs (other than the glibc core every desktop has) go to one folder.
dpkg-deb -x "$dl"/apt/postgresql-16_*.deb "$stage/tools/pgsql"
dpkg-deb -x "$dl"/apt/postgresql-client-16_*.deb "$stage/tools/pgsql"
dpkg-deb -x "$dl"/apt/libpq5_*.deb "$stage/tools/pgsql"
dpkg-deb -x "$dl"/apt/libpq-dev_*.deb "$stage/tools/pgsql"   # headers for compiling RPostgres
bundle="$stage/tools/pgsql/usr/lib/x86_64-linux-gnu-bundle"; mkdir -p "$bundle"
lib16="$stage/tools/pgsql/usr/lib/postgresql/16/lib"
for b in "$stage"/tools/pgsql/usr/lib/postgresql/16/bin/*; do
  LD_LIBRARY_PATH="$stage/tools/pgsql/usr/lib/x86_64-linux-gnu:$lib16" ldd "$b" 2>/dev/null
done | awk '/=>/ {print $3}' | grep '^/' | sort -u | while read -r f; do
  case "$(basename "$f")" in
    libc.so*|libm.so*|libdl.so*|libpthread.so*|librt.so*|libresolv.so*|libgcc_s.so*|libstdc++*|ld-linux*|linux-vdso*) ;;
    *) cp -L "$f" "$bundle/" ;;
  esac
done
cp -L "$stage/tools/pgsql/usr/lib/x86_64-linux-gnu/libpq.so.5" "$bundle/"
ln -sf libpq.so.5 "$bundle/libpq.so"
x="$stage/x"; mkdir -p "$x/jre" "$x/kc" "$x/node" "$x/pandoc" "$x/tex"
tar -xzf "$dl/jre.tgz" -C "$x/jre";            mv "$x"/jre/jdk-*-jre "$stage/tools/jre"
unzip -q "$dl/keycloak.zip" -d "$x/kc";        mv "$x"/kc/keycloak-* "$stage/tools/keycloak"
tar -xJf "$dl/node.txz" -C "$x/node";          mv "$x"/node/node-*-linux-x64 "$stage/tools/node"
tar -xzf "$dl/pandoc.tgz" -C "$x/pandoc";      mv "$x"/pandoc/pandoc-* "$stage/tools/pandoc"
tar -xzf "$dl/tinytex.tgz" -C "$x/tex";        mv "$x/tex/.TinyTeX" "$stage/tools/TinyTeX"
rm -rf "$x"
[ -x "$stage/tools/jre/bin/java" ] && [ -x "$stage/tools/keycloak/bin/kc.sh" ] && [ -x "$stage/tools/node/bin/node" ] \
  && [ -x "$stage/tools/pandoc/bin/pandoc" ] && [ -x "$stage/tools/TinyTeX/bin/x86_64-linux/pdflatex" ] \
  && [ -x "$stage/tools/pgsql/usr/lib/postgresql/16/bin/initdb" ] \
  || { echo "A bundled program is not where the setup expects it."; exit 1; }

echo "4. Package"
(cd "$stage" && tar -czf "pkg/$name/payload/app.tar.gz" app && tar -czf "pkg/$name/payload/tools.tar.gz" tools)
cp linux/transfuser.sh "$stage/pkg/$name/"
chmod 755 "$stage/pkg/$name/transfuser.sh"
# The demonstration sign-in password is not kept in the repository: it is passed in when the package is built.
demo_pw=${TFR_DEMO_PASSWORD:?"set TFR_DEMO_PASSWORD to the demonstration account password (DEMO_PASSWORD in the demo .env)"}
sed "s|{{DEMO_PASSWORD}}|$demo_pw|" linux/README.txt > "$stage/pkg/$name/README.txt"
grep -q "$demo_pw" "$stage/pkg/$name/README.txt" || { echo "The password was not written to the README."; exit 1; }
cp "$data" "$stage/pkg/$name/data/transfuser-data.tfr"
mkdir -p "$outdir"; outdir=$(cd "$outdir" && pwd)
rm -f "$outdir/$name.tar.gz"
(cd "$stage/pkg" && tar -czf "$outdir/$name.tar.gz" "$name")
sha=$(sha256sum "$outdir/$name.tar.gz" | cut -d' ' -f1)
echo "$sha  $name.tar.gz" > "$outdir/$name.tar.gz.sha256"
echo "   $outdir/$name.tar.gz  $(du -h "$outdir/$name.tar.gz" | cut -f1)  sha256 $sha"
