FROM mcr.microsoft.com/devcontainers/base:ubuntu-22.04
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    ca-certificates curl unzip locales xvfb xauth \
    && locale-gen ru_RU.UTF-8 && rm -rf /var/lib/apt/lists/*
ENV LANG=ru_RU.UTF-8
