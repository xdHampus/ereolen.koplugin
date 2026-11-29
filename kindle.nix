# The plugin as a directory you can drop straight onto a jailbroken Kindle.
#
#   nix build .#kindle
#   cp -rL result/ereolen.koplugin /path/to/Kindle/koreader/plugins/
#
# Same Lua as the ordinary package, with the soft-float ARM build of the
# wrapper from ./kindle. The .so goes in lib/, the only place KOReader's
# plugin loader looks for a C module.
{ lib, stdenvNoCC, ereolenWrapperKindle }:

stdenvNoCC.mkDerivation {
  pname = "ereolen-koplugin-kindle";
  version = "0.1.0";

  src = ./.;

  dontConfigure = true;
  dontBuild = true;

  # Host fixup tools must not touch the ARM shared object.
  dontStrip = true;
  dontPatchELF = true;

  installPhase = ''
    runHook preInstall
    mkdir -p "$out/ereolen.koplugin/lib"
    cp ereolen.koplugin/*.lua "$out/ereolen.koplugin/"
    cp ${ereolenWrapperKindle}/lib/libereolenwrapper.so "$out/ereolen.koplugin/lib/"
    runHook postInstall
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    so="$out/ereolen.koplugin/lib/libereolenwrapper.so"
    test -f "$so"
    test -f "$out/ereolen.koplugin/main.lua"
    test -f "$out/ereolen.koplugin/_meta.lua"

    # From a file, not a pipe: pipefail plus an early-exiting grep -q.
    ${lib.getExe' ereolenWrapperKindle.kindleToolchain "arm-kindlepw2-linux-gnueabi-readelf"} \
      -h "$so" > header.txt
    grep -q 'soft-float ABI' header.txt \
      || { echo "the bundled wrapper is not a soft-float ARM build"; exit 1; }

    echo "--- shipping:"
    ls "$out/ereolen.koplugin"
    runHook postInstallCheck
  '';

  meta = with lib; {
    description = "ereolen.koplugin bundled with the Kindle (kindlepw2) build of libereolenwrapper";
    homepage = "https://github.com/xdHampus/ereolen.koplugin";
    license = licenses.lgpl3Plus;
    platforms = [ "x86_64-linux" ];
  };
}
