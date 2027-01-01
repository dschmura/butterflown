# The media cell's image: ffmpeg and exiftool only, apart from the image cell, so an app without audio or video never
# builds it. Build from hotcell/ to share its Gemfile: docker build --pull -f hotcell/media/Dockerfile hotcell
ARG RUBY_VERSION=4.0.10
FROM ruby:${RUBY_VERSION}-slim

# Debian's pending security patches, as hotcell/Dockerfile applies them.
RUN apt-get update && apt-get upgrade -y --no-install-recommends && rm -rf /var/lib/apt/lists/*

# ffmpeg to probe and clean a recording, exiftool to read what cleaning left; no libvips, qpdf or librsvg here.
RUN apt-get update && \
    apt-get install -y --no-install-recommends ffmpeg libimage-exiftool-perl && \
    rm -rf /var/lib/apt/lists/*

# Nothing here loads Ruby's own copy of the debug gem, and it had critical advisories (CVE-2026-162279, CVE-2026-162280).
RUN gem uninstall debug --install-dir "$(ruby -e 'print Gem.default_dir')" --all --executables --force

# The same user as the image cell's, so the app's group-add admits it to both cells' sockets.
RUN groupadd --gid 10001 hotcell && \
    useradd --uid 10001 --gid 10001 --no-create-home --shell /usr/sbin/nologin hotcell

RUN mkdir -p /run/hotcell/cell /hotcell/operations && chown -R hotcell:hotcell /run/hotcell /hotcell

ENV HOME=/tmp \
    BUNDLE_PATH=/hotcell/bundle \
    BUNDLE_WITHOUT=development \
    BUNDLE_FROZEN=true \
    HOTCELL_OPERATIONS=/hotcell/operations \
    HOTCELL_DIR=/run/hotcell/cell

WORKDIR /hotcell

COPY --chown=hotcell:hotcell Gemfile* ./
USER hotcell
RUN bundle install

# The build fails unless both tools run and ffmpeg carries the encoders cleaning writes and the zscale HDR needs.
RUN ffmpeg -version && exiftool -ver && \
    ffmpeg -hide_banner -h encoder=libx264 | grep -q '^Encoder libx264 ' && \
    ffmpeg -hide_banner -h encoder=aac | grep -q '^Encoder aac ' && \
    ffmpeg -hide_banner -h filter=zscale | grep -q '^Filter zscale'

COPY media/config.rb /hotcell/config.rb
COPY media/operations/ /hotcell/operations/

# A read-only tree owned by root, and no setuid or setgid bits, for the reasons hotcell/Dockerfile gives.
USER root
RUN chown -R root:root /hotcell && chmod -R go-w /hotcell
RUN find / -xdev -type f -perm /06000 -exec chmod a-s {} +
USER hotcell

HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
  CMD ["bundle", "exec", "hotcell-health"]

CMD ["bundle", "exec", "hotcell"]
