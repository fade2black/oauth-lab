# Unpinned base image

CWE-1357 (reliance on insufficiently trustworthy component) · OWASP A08:2021

**Where:** `Dockerfile`, line 10, the base image every build starts from.

**Safe version:** `FROM public.ecr.aws/docker/library/ruby:$RUBY_VERSION-slim AS base`, with `ARG RUBY_VERSION=3.4.13`, so every build uses the same reviewed image.

**Bug:** `FROM public.ecr.aws/docker/library/ruby:latest AS base`. Two builds of the same commit can get different images; a new image can bring new vulnerabilities, break the app, or be a compromised upload, and nobody reviews the change.

**How to see it by hand:** `grep -n "^FROM" Dockerfile` shows `ruby:latest` on line 10; lines 27 and 48 are `FROM base`, which reuse that stage.

**Caught by:**
- Trivy sees it: DS-0001 (MEDIUM), "Specify a tag in the 'FROM' statement" (Trivy treats `latest` like no tag), shown by `trivy config --skip-check-update Dockerfile`.
- The gate misses it: the gate fails only on HIGH and CRITICAL, so the check stays green. In production the gate would also fail on MEDIUM, or at least on DS-0001.
- `bin/ci` and betterleaks: nothing (none of them reads the base image).
