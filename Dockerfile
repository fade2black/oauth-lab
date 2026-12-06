# syntax=docker/dockerfile:1
# check=error=true

# Production image for Litepress. CodeBuild builds it and pushes it to ECR;
# ECS runs it. RAILS_MASTER_KEY comes from Secrets Manager at start-up.

# Must match .ruby-version. The image is the official Docker Hub Ruby image,
# pulled from Amazon's mirror, which has no rate limit for CodeBuild. The
# digest fixes the exact image, so a moved tag cannot change our build.
# Dependabot proposes a new tag and digest when the image is rebuilt.
ARG RUBY_VERSION=3.4.13
FROM public.ecr.aws/docker/library/ruby:$RUBY_VERSION-slim@sha256:d1495ff8630c2f86d61f9bda1b8951851f90274aa840c7e62e97876f7c4b3130 AS base

WORKDIR /rails

# Runtime packages: Debian security updates first, 
# jemalloc (a faster memory allocator) and the PostgreSQL client.
RUN apt-get update -qq && \
    apt-get upgrade -y && \
    apt-get install --no-install-recommends -y curl libjemalloc2 postgresql-client && \
    ln -s /usr/lib/$(uname -m)-linux-gnu/libjemalloc.so.2 /usr/local/lib/libjemalloc.so && \
    rm -rf /var/lib/apt/lists /var/cache/apt/archives

ENV RAILS_ENV="production" \
    BUNDLE_DEPLOYMENT="1" \
    BUNDLE_PATH="/usr/local/bundle" \
    BUNDLE_WITHOUT="development:test" \
    LD_PRELOAD="/usr/local/lib/libjemalloc.so"

# Build stage: compilers and headers live only here, not in the final image.
FROM base AS build

RUN apt-get update -qq && \
    apt-get install --no-install-recommends -y build-essential git libpq-dev libyaml-dev pkg-config && \
    rm -rf /var/lib/apt/lists /var/cache/apt/archives

COPY vendor/* ./vendor/
COPY Gemfile Gemfile.lock ./

RUN bundle install && \
    rm -rf ~/.bundle/ "${BUNDLE_PATH}"/ruby/*/cache "${BUNDLE_PATH}"/ruby/*/bundler/gems/*/.git && \
    bundle exec bootsnap precompile -j 1 --gemfile

COPY . .

RUN bundle exec bootsnap precompile -j 1 app/ lib/

# Assets are compiled with a dummy secret, so the build never sees the master key.
RUN SECRET_KEY_BASE_DUMMY=1 ./bin/rails assets:precompile

# Final stage: runs as the unprivileged user "rails" (uid 1000), never root.
FROM base

RUN groupadd --system --gid 1000 rails && \
    useradd rails --uid 1000 --gid 1000 --create-home --shell /bin/bash
USER 1000:1000

COPY --chown=rails:rails --from=build "${BUNDLE_PATH}" "${BUNDLE_PATH}"
COPY --chown=rails:rails --from=build /rails /rails

# The entry point creates or migrates the database before the server starts.
ENTRYPOINT ["/rails/bin/docker-entrypoint"]

EXPOSE 3000
CMD ["./bin/rails", "server"]
