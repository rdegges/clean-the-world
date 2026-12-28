# Toolchain for Clean the World: Godot (run, test, export), Blender (models),
# NumPy/SciPy (textures, audio), ffmpeg (encoding, capture).
FROM fedora:44
ARG GODOT_VERSION=4.8
RUN dnf -y install --setopt=install_weak_deps=False \
      blender mesa-vulkan-drivers mesa-dri-drivers mesa-libGL mesa-libEGL vulkan-loader vulkan-tools \
      xorg-x11-server-Xvfb libX11 libXcursor libXinerama libXrandr libXi libXext libxkbcommon-x11 \
      fontconfig alsa-lib pulseaudio-libs python3-numpy python3-scipy python3-pillow \
      ffmpeg-free unzip curl git jq procps-ng \
  && dnf clean all
RUN set -eux; \
  case "$(uname -m)" in aarch64) A=arm64;; x86_64) A=x86_64;; esac; \
  B=https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}-stable; \
  F=Godot_v${GODOT_VERSION}-stable_linux.$A; \
  mkdir /tmp/g; cd /tmp/g; \
  curl -fsSLO $B/$F.zip; curl -fsSLO $B/SHA512-SUMS.txt; \
  grep " $F.zip\$" SHA512-SUMS.txt | sha512sum -c -; \
  unzip -q $F.zip; install -m755 $F /usr/local/bin/godot; \
  cd /; rm -rf /tmp/g
# Export templates, only for the platforms we ship.
RUN set -eux; \
  B=https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}-stable; \
  F=Godot_v${GODOT_VERSION}-stable_export_templates.tpz; D=/opt/templates/${GODOT_VERSION}.stable; \
  mkdir -p /tmp/g $D; cd /tmp/g; \
  curl -fsSLO $B/$F; curl -fsSLO $B/SHA512-SUMS.txt; \
  grep " $F\$" SHA512-SUMS.txt | sha512sum -c -; \
  unzip -q -j $F templates/version.txt templates/macos.zip templates/linux_release.x86_64 templates/linux_release.arm64 \
    templates/windows_release_x86_64.exe templates/windows_release_x86_64_console.exe -d $D; \
  cd /; rm -rf /tmp/g
ENV HOME=/tmp/home XDG_RUNTIME_DIR=/tmp/run
RUN mkdir -p /tmp/home/.local/share/godot /tmp/run && ln -s /opt/templates /tmp/home/.local/share/godot/export_templates && chmod -R 777 /tmp/home /tmp/run
WORKDIR /work
