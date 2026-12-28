# What CI installs, in one image. Versions match .github/workflows/ci.yml:
# change them there first, then here.
FROM mongo:8.0.34 AS mongo

# trixie, not bookworm: the mongo image's mongod needs its newer glibc.
FROM ruby:3.4.11-trixie

# SPINEL_PIN in CI
ARG SPINEL_PIN=7181da6fa955836c620761e1bfb4d15185579061

RUN apt-get update -qq \
 && apt-get install -y -qq --no-install-recommends \
      build-essential pkg-config libssl-dev libcurl4t64 ca-certificates curl \
      git gh sudo openssh-client less procps jq ripgrep \
 && rm -rf /var/lib/apt/lists/*

COPY --from=mongo /usr/bin/mongod /usr/local/bin/mongod
RUN mongod --version

# Outside the checkout: spin compiles every source file under the package
# root, Spinel's own included.
RUN git clone --quiet https://github.com/matz/spinel /tmp/spinel \
 && git -C /tmp/spinel checkout --quiet "$SPINEL_PIN" \
 && make -C /tmp/spinel deps \
 && make -C /tmp/spinel -j4 all \
 && make -C /tmp/spinel install PREFIX=/usr/local \
 && rm -rf /tmp/spinel \
 && spinel --version

RUN gem install --no-document bson -v 5.2.0 \
 && gem install --no-document mongo -v 2.26.0

RUN useradd -m -s /bin/bash -u 1000 dev \
 && echo 'dev ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/dev
USER dev
