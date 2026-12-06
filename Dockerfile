# Repository-root copy of ui/consumer/Dockerfile for builders that take the
# repository root as the build context. Keep the two in step.
# Builds the interconnect portal plugin (Vite + Module Federation) and serves
# the built output as static files via Node's own https server (serve.ts) — no
# nginx. The portal's asset proxy fetches plugin-manifest.json,
# remoteEntry.js, and page chunks directly from here.
#
# Internal-only: no Gateway/HTTPRoute fronts this service. cloud-portal's
# server is the only caller, over the in-cluster Service DNS name.

FROM node:26.14.0-alpine3.24@sha256:0b8e30cad39525bc7475b098af04fae90f37a981945a51bc129288087ec9129f AS build
WORKDIR /app
COPY ui/consumer/package.json ui/consumer/package-lock.json ./
RUN npm ci --ignore-scripts --no-audit --no-fund
COPY ui/consumer/ ./
RUN npm run build

FROM node:26.14.0-alpine3.24@sha256:0b8e30cad39525bc7475b098af04fae90f37a981945a51bc129288087ec9129f
# Node keeps its own copy of the CA roots apart from Alpine's bundle. Fail the
# build if either still trusts the compromised eMudhra root (emSign ECC Root
# CA - G3), which Bun's built-in roots kept until 1.4.4 with no way to drop it.
RUN apk add --no-cache --upgrade 'ca-certificates>=20261020-r0'
RUN ! grep -q MIICTjCCAdOgAwIBAgIKPPYHqWhwDtqLhDAKBggqhkjOPQQDAzBrMQswCQYDVQQG /etc/ssl/certs/ca-certificates.crt
RUN node -e 'const { rootCertificates } = require("node:tls"); const { X509Certificate } = require("node:crypto"); const compromised = rootCertificates.some((pem) => new X509Certificate(pem).subject.split("\n").includes("CN=emSign ECC Root CA - G3")); if (compromised) { console.error("refusing to build: Node trusts emSign ECC Root CA - G3"); process.exit(1); }'
WORKDIR /app
COPY --from=build /app/dist ./dist
COPY ui/consumer/serve.ts ./
# uid/gid 1000, as the Bun image's bun user was and the Deployment's
# securityContext expects.
USER 1000:1000
EXPOSE 8443
CMD ["node", "serve.ts"]
