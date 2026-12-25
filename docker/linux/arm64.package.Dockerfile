# syntax=docker/dockerfile:1

FROM --platform=linux/arm64 ubuntu:20.04 AS base

ARG GPG_KEY_ID

ENV PATH="/opt/flutter/bin:${PATH}"
ENV FLUTTER_VERSION="3.47.8"
ENV GPG_KEY_ID=${GPG_KEY_ID}
ENV DEBIAN_FRONTEND=noninteractive

RUN apt update && apt upgrade -y && \
    apt install -y wget curl git unzip xz-utils zip libglu1-mesa clang cmake ninja-build pkg-config libgtk-3-dev build-essential patchelf gnupg

FROM base AS extension

RUN echo 'deb [trusted=yes] https://repo.goreleaser.com/apt/ /' | tee /etc/apt/sources.list.d/goreleaser.list && \
    apt update && \
    apt install -y nfpm

FROM extension AS flutter

RUN git clone --branch "${FLUTTER_VERSION}" --depth 1 https://github.com/flutter/flutter.git /opt/flutter

RUN useradd -m -u 1000 builder && \
    chown -R builder:builder /opt/flutter && \
    mkdir -p /app && \
    chown -R builder:builder /app

USER builder
WORKDIR /app

RUN git config --global --add safe.directory /opt/flutter && \
    flutter config --no-analytics && \
    flutter precache --linux

COPY --chown=builder:builder . .

FROM flutter AS cache
RUN cd sitemarker && flutter pub get

FROM cache AS build
WORKDIR /app/sitemarker

RUN export VERSION=$(grep '^version:' pubspec.yaml | awk '{print $2}' | cut -d '+' -f1) && \
    dart run build_runner build && \
    flutter build linux --release --split-debug-info=sitemarker-linux-arm64-$VERSION-debuginfo && \
    if [ -f build/linux/arm64/release/bundle/lib/libdartjni.so ]; then \
      patchelf --remove-rpath build/linux/arm64/release/bundle/lib/libdartjni.so; \
    fi

FROM build AS package
WORKDIR /app/sitemarker

RUN echo "export VERSION=$(grep '^version:' pubspec.yaml | awk '{print $2}' | cut -d '+' -f1)" > /tmp/get_app_version.sh

# Tarball + Debuginfo
RUN . /tmp/get_app_version.sh && \
    mkdir -p build/linux/arm64/release/bundle/data && \
    echo "binary" > build/linux/arm64/release/bundle/data/package_format.txt && \
    tar -cJf sitemarker-${VERSION}-arm64.tar.xz build/linux/arm64/release/bundle && \
    tar -cJf sitemarker-${VERSION}-arm64-DEBUGINFO.tar.xz sitemarker-linux-arm64-$VERSION-debuginfo

# Package as deb
RUN . /tmp/get_app_version.sh && \
    export VERSION="$VERSION" APP_VERSION="$VERSION" PKG_ARCH="arm64" BUILD_ARCH="arm64" && \
    echo "deb" > build/linux/arm64/release/bundle/data/package_format.txt && \
    cd .. && nfpm pkg --config nfpm.yaml --packager deb --target sitemarker/build/linux/arm64/release

# Package as rpm
RUN . /tmp/get_app_version.sh && \
    export VERSION="$VERSION" APP_VERSION="$VERSION" PKG_ARCH="arm64" BUILD_ARCH="arm64" && \
    echo "rpm" > build/linux/arm64/release/bundle/data/package_format.txt && \
    cd .. && nfpm pkg --config nfpm.yaml --packager rpm --target sitemarker/build/linux/arm64/release

# AppImage (aarch64)
RUN wget -q -O /tmp/appimagetool "https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-aarch64.AppImage" && \
    chmod +x /tmp/appimagetool

RUN --mount=type=secret,id=gpg_private_key,uid=1000 \
    --mount=type=secret,id=gpg_passphrase,uid=1000 \
    gpg --batch --import /run/secrets/gpg_private_key && \
    . /tmp/get_app_version.sh && \
    mkdir -p AppDir/usr/bin && \
    cp -r build/linux/arm64/release/bundle/* AppDir/usr/bin/ && \
    cp ../packaging/linux/flatpak/flatpak/io.github.aerocyber.sitemarker.desktop AppDir/sitemarker.desktop && \
    cp ../packaging/windows/sitemarker-1024x1024.png AppDir/sitemarker.png && \
    ln -s usr/bin/sitemarker AppDir/AppRun && \
    echo "appimage" > AppDir/usr/bin/data/package_format.txt && \
    ARCH=aarch64 APPIMAGE_EXTRACT_AND_RUN=1 /tmp/appimagetool \
      -u "gh-releases-zsync|aerocyber|sitemarker|latest|sitemarker-*-arm64.AppImage.zsync" \
      AppDir sitemarker-${VERSION}-arm64.AppImage && \
    gpg --batch --pinentry-mode=loopback --passphrase-file /run/secrets/gpg_passphrase \
      --yes --detach-sign --armor --local-user "$GPG_KEY_ID" sitemarker-${VERSION}-arm64.AppImage

FROM scratch AS export
COPY --from=package /app/sitemarker/sitemarker-*.tar.xz /linux-arm64/
COPY --from=package /app/sitemarker/build/linux/arm64/release/*.deb /linux-arm64/
COPY --from=package /app/sitemarker/build/linux/arm64/release/*.rpm /linux-arm64/
COPY --from=package /app/sitemarker/*.AppImage /linux-arm64/
COPY --from=package /app/sitemarker/*.AppImage.asc /linux-arm64/
COPY --from=package /app/sitemarker/*.AppImage.zsync /linux-arm64/