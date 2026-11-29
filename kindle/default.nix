# libereolenwrapper.so cross-built for soft-float Kindles.
#
# The same recipe as ereolenWrapper's cross/kobo, with a different toolchain,
# float ABI and KOReader release; see that directory's README for why each
# dependency is handled the way it is. In short: koxtoolchain's prebuilt
# compiler, Lua headers only (KOReader's LuaJIT provides the symbols), libcurl
# static and PIC, and TLS linked dynamically against the LibreSSL that KOReader
# itself ships.
#
# Target: "kindlepw2", i.e. KOReader's build for the Paperwhite 2 and later on
# firmware older than 5.16.3. Newer firmware runs the hard-float "kindlehf"
# build, which this does not cover.
{ lib
, stdenv
, stdenvNoCC
, fetchurl
, autoPatchelfHook
, unzip
, cmake
, symlinkJoin
, lua5_1
, nlohmann_json
, luabridge
, src
}:

let
  triple = "arm-kindlepw2-linux-gnueabi";
  cflags = "-O2 -fPIC -march=armv7-a -mfpu=neon -mfloat-abi=softfp";
  toolchainFile = ./kindle.cmake;

  # KOReader's LibreSSL is the link target, so these two move together. The
  # build asserts that the header version matches.
  koreaderVersion = "v2026.07.1";
  libresslVersion = "4.3.2";

  # Where KOReader keeps its CA bundle on a Kindle. Only curl's compiled-in
  # fallback: the plugin calls ereol.ApiEnv.setCaBundle() with the real path.
  caBundle = "/mnt/us/koreader/data/ca-bundle.crt";

  # What the device can resolve. glibc: the toolchain sysroot is 2.12.2, the
  # floor across the kindlepw2 range. C++ runtime: the libstdc++ KOReader
  # v2026.07.1 ships.
  abiCeiling = {
    GLIBC = "2.12";
    GLIBCXX = "3.4.33";
    CXXABI = "1.3.15";
  };

  # Read readelf output from a file, never a pipe: stdenv sets pipefail, and an
  # early-exiting `grep -q` would kill readelf with SIGPIPE.
  assertArm = file: ''
    ${toolchain}/bin/${triple}-readelf -h "${file}" > headers.txt 2>/dev/null
    grep -q 'Machine:.*ARM' headers.txt || { echo "${file} is not ARM"; exit 1; }
  '';

  toolchain = stdenv.mkDerivation rec {
    pname = "koxtoolchain-kindlepw2";
    version = "2025.05";
    src = fetchurl {
      url = "https://github.com/koreader/koxtoolchain/releases/download/${version}/kindlepw2.tar.gz";
      hash = "sha256-Xlxhlw0kWY/sUMPWCdDrl3VwUg1U0850hm3IfDcjhQY=";
    };
    sourceRoot = "x-tools/${triple}";
    # Patch the x86_64 host binaries; autoPatchelf skips the ARM sysroot.
    nativeBuildInputs = [ autoPatchelfHook ];
    buildInputs = [ stdenv.cc.cc.lib ];
    dontStrip = true;
    dontConfigure = true;
    dontBuild = true;
    installPhase = ''
      runHook preInstall
      mkdir -p "$out"
      cp -a . "$out/"
      chmod -R u+w "$out"
      runHook postInstall
    '';
    doInstallCheck = true;
    installCheckPhase = ''
      runHook preInstallCheck
      echo 'int f(int x){return x+1;}' > probe.c
      "$out/bin/${triple}-gcc" -shared -fPIC -o probe.so probe.c
      "$out/bin/${triple}-readelf" -h probe.so > probe.txt
      grep -q 'soft-float ABI' probe.txt || { echo "toolchain is not soft-float"; exit 1; }
      "$out/bin/${triple}-readelf" -h "$out/${triple}/sysroot/lib/libc-2.12.2.so" > libc.txt
      grep -q 'Machine:.*ARM' libc.txt || { echo "sysroot libc is not ARM"; exit 1; }
      runHook postInstallCheck
    '';
    meta = {
      description = "Prebuilt ${triple} toolchain from koreader/koxtoolchain";
      homepage = "https://github.com/koreader/koxtoolchain";
      license = lib.licenses.gpl3Plus;
      platforms = [ "x86_64-linux" ];
      sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    };
  };

  # LibreSSL headers from upstream, libssl/libcrypto from the KOReader release.
  libresslSdk = stdenvNoCC.mkDerivation {
    pname = "kindle-libressl-sdk";
    version = libresslVersion;
    srcs = [
      (fetchurl {
        url = "https://ftp.openbsd.org/pub/OpenBSD/LibreSSL/libressl-${libresslVersion}.tar.gz";
        hash = "sha256-7fAa7iTGXWnmqe/LnUS82mgv+dTzu72V55Th36kIR7U=";
      })
      (fetchurl {
        url = "https://github.com/koreader/koreader/releases/download/${koreaderVersion}/koreader-kindlepw2-${koreaderVersion}.zip";
        hash = "sha256-6h9XXFRJKixnnRKLfzIQ/X1qh+X1of8fen/iCA/2j4Y=";
      })
    ];
    nativeBuildInputs = [ unzip ];
    unpackPhase = ''
      runHook preUnpack
      for s in $srcs; do
        case "$s" in
          *.tar.gz) tar xf "$s" ;;
          *.zip)    unzip -q "$s" 'koreader/libs/*' -d koreader-release ;;
        esac
      done
      runHook postUnpack
    '';
    dontConfigure = true;
    dontBuild = true;
    dontStrip = true;
    dontPatchELF = true;
    installPhase = ''
      runHook preInstall
      mkdir -p "$out/include" "$out/lib"
      cp -r libressl-${libresslVersion}/include/openssl "$out/include/"
      cp -L koreader-release/koreader/libs/libssl.so.60 \
            koreader-release/koreader/libs/libcrypto.so.57 "$out/lib/"
      chmod -R u+w "$out"
      ln -s libssl.so.60    "$out/lib/libssl.so"
      ln -s libcrypto.so.57 "$out/lib/libcrypto.so"
      runHook postInstall
    '';
    doInstallCheck = true;
    installCheckPhase = ''
      runHook preInstallCheck
      grep -q '"LibreSSL ${libresslVersion}"' "$out/include/openssl/opensslv.h" \
        || { echo "header version is not ${libresslVersion}"; exit 1; }
      runHook postInstallCheck
    '';
  };

  curl = stdenvNoCC.mkDerivation rec {
    pname = "curl-kindle";
    version = "8.21.0";
    src = fetchurl {
      url = "https://curl.se/download/curl-${version}.tar.xz";
      hash = "sha256-qhtmpw6s6D3GJFCHRWRsCK5WHeUSq0A63/uTrIf8cuY=";
    };
    nativeBuildInputs = [ toolchain ];
    configurePlatforms = [ ];
    configureFlags = [
      "--host=${triple}"
      "--with-openssl=${libresslSdk}"
      "--with-pic"
      "--with-ca-bundle=${caBundle}"
      "--disable-shared"
      "--enable-static"
      "--without-zlib"
      "--without-brotli"
      "--without-zstd"
      "--without-libpsl"
      "--without-nghttp2"
      "--without-libidn2"
      "--without-librtmp"
      "--disable-ldap"
      "--disable-ldaps"
      "--disable-manual"
      "--disable-docs"
    ];
    env.CFLAGS = cflags;
    buildPhase = ''
      runHook preBuild
      make -j"$NIX_BUILD_CORES" -C lib
      runHook postBuild
    '';
    installPhase = ''
      runHook preInstall
      make -C lib install
      make -C include install
      # cpr's FindCURL needs curl-config to learn the supported protocols.
      mkdir -p "$out/lib/pkgconfig" "$out/bin"
      cp libcurl.pc "$out/lib/pkgconfig/"
      install -m 755 curl-config "$out/bin/"
      runHook postInstall
    '';
    dontStrip = true;
    dontPatchELF = true;
    doInstallCheck = true;
    installCheckPhase = ''
      runHook preInstallCheck
      "$out/bin/curl-config" --protocols > protocols.txt
      grep -qx HTTPS protocols.txt || { echo "libcurl built without HTTPS"; exit 1; }
      ${assertArm "$out/lib/libcurl.a"}
      runHook postInstallCheck
    '';
  };

  cpr = stdenvNoCC.mkDerivation rec {
    pname = "cpr-kindle";
    version = "1.14.2";
    src = fetchurl {
      url = "https://github.com/libcpr/cpr/archive/refs/tags/${version}.tar.gz";
      hash = "sha256-ubUptHCDv+gLuoVcpTCNEtdnrnx7YprvXvAYxDQ89is=";
    };
    nativeBuildInputs = [ cmake toolchain curl ];
    KINDLE_TC = toolchain;
    KINDLE_PREFIX = curl;
    cmakeFlags = [
      "-DCMAKE_TOOLCHAIN_FILE=${toolchainFile}"
      "-DCPR_USE_SYSTEM_CURL=ON"
      "-DCPR_BUILD_TESTS=OFF"
      "-DCPR_ENABLE_SSL=OFF"
      "-DBUILD_SHARED_LIBS=OFF"
      "-DCMAKE_POSITION_INDEPENDENT_CODE=ON"
      "-DCMAKE_C_FLAGS=-DCURL_STATICLIB"
      "-DCMAKE_CXX_FLAGS=-DCURL_STATICLIB"
    ];
    dontStrip = true;
    dontPatchELF = true;
    doInstallCheck = true;
    installCheckPhase = ''
      runHook preInstallCheck
      ${assertArm "$out/lib/libcpr.a"}
      runHook postInstallCheck
    '';
  };

  # One find root for CMake; the header-only deps are arch-independent.
  prefix = symlinkJoin {
    name = "kindle-prefix";
    paths = [ curl cpr nlohmann_json lua5_1 luabridge ];
  };
in
stdenvNoCC.mkDerivation {
  pname = "ereolenwrapper-kindle";
  version = "0.1.0";

  inherit src;

  nativeBuildInputs = [ cmake toolchain curl ];

  KINDLE_TC = toolchain;
  KINDLE_PREFIX = prefix;

  # Build type stays Release (the hook's default): the project only defines
  # flags for Release and Debug, and "None" would mean -O0.
  cmakeFlags = [
    "-DCMAKE_TOOLCHAIN_FILE=${toolchainFile}"
    "-DENABLE_LUA=ON"
    "-DENABLE_LUA_LINK=OFF"
    "-DENABLE_TESTING=OFF"
    "-DENABLE_INSTALL=OFF"
    "-DCMAKE_PREFIX_PATH=${prefix}"
    "-DLUA_INCLUDE_DIR=${prefix}/include"
    "-DLUABRIDGE_INCLUDE_DIRS=${prefix}/include"
  ];

  # Flags with spaces must go through cmakeFlagsArray. --no-as-needed keeps
  # libssl/libcrypto in DT_NEEDED: libcurl.a, which uses them, comes later on
  # the link line.
  preConfigure = ''
    cmakeFlagsArray+=(
      "-DCMAKE_CXX_FLAGS=-Wall -Wextra -DCURL_STATICLIB"
      "-DCMAKE_SHARED_LINKER_FLAGS=-L${libresslSdk}/lib -Wl,--no-as-needed -lssl -lcrypto"
    )
  '';

  installPhase = ''
    runHook preInstall
    mkdir -p "$out/lib"
    cp src/main/libereolenwrapper.so "$out/lib/"
    ${toolchain}/bin/${triple}-strip "$out/lib/libereolenwrapper.so"
    runHook postInstall
  '';

  dontStrip = true;
  dontPatchELF = true;

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    so="$out/lib/libereolenwrapper.so"
    readelf="${toolchain}/bin/${triple}-readelf"

    $readelf -h "$so" > header.txt
    grep -q 'Machine:.*ARM' header.txt || { echo "not an ARM object"; exit 1; }
    grep -q 'soft-float ABI' header.txt \
      || { echo "not soft-float: will not load into kindlepw2 KOReader"; exit 1; }

    $readelf -d "$so" > dynamic.txt
    echo "--- DT_NEEDED:"
    grep NEEDED dynamic.txt
    for want in libssl.so.60 libcrypto.so.57; do
      grep -q "$want" dynamic.txt || { echo "$want missing from DT_NEEDED"; exit 1; }
    done

    echo "--- highest symbol version required per family:"
    $readelf -V "$so" > versions.txt 2>/dev/null
    fail=0
    check() {
      local family="$1" ceiling="$2" got
      got=$(grep -oE "\b''${family}_[0-9.]+" versions.txt | sed "s/''${family}_//" \
              | sort -u -V | tail -1)
      [ -n "$got" ] || { echo "  $family: (none required)"; return; }
      echo "  $family: needs $got, device has $ceiling"
      if [ "$(printf '%s\n%s\n' "$got" "$ceiling" | sort -V | tail -1)" != "$ceiling" ]; then
        echo "  ^ too new for the device"
        fail=1
      fi
    }
    check GLIBC   "${abiCeiling.GLIBC}"
    check GLIBCXX "${abiCeiling.GLIBCXX}"
    check CXXABI  "${abiCeiling.CXXABI}"
    [ "$fail" -eq 0 ] || exit 1

    $readelf --dyn-syms -W "$so" > dynsyms.txt
    grep -q 'luaopen_libereolenwrapper' dynsyms.txt \
      || { echo "luaopen_libereolenwrapper not exported"; exit 1; }
    runHook postInstallCheck
  '';

  passthru = { kindleToolchain = toolchain; inherit libresslSdk curl cpr; };

  meta = {
    description = "libereolenwrapper.so cross-built for soft-float Kindles (KOReader Lua C module)";
    homepage = "https://github.com/xdHampus/ereolenWrapper";
    license = lib.licenses.lgpl3Plus;
    platforms = [ "x86_64-linux" ];
  };
}
