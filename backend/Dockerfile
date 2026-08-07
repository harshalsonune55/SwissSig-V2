# syntax=docker/dockerfile:1

FROM node:22-slim AS build
WORKDIR /app
# `npm ci` installs exactly what package-lock.json pins, so a rebuild months from now
# produces the same tree. `npm install` would silently pick up newer minor versions.
COPY package.json package-lock.json ./
RUN npm ci
COPY . .
RUN npx prisma generate && npm run build

FROM node:22-slim AS runtime
# Prisma's query engine links against OpenSSL, which the slim image omits.
RUN apt-get update \
    && apt-get install -y --no-install-recommends openssl ca-certificates \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /app
ENV NODE_ENV=production

# node_modules is copied whole rather than reinstalled with --omit=dev because the
# container applies migrations at start-up and the Prisma CLI is a devDependency.
#
# --chown is not cosmetic: the build stage runs as root, and without it the Prisma CLI
# cannot write to @prisma/engines when the container drops to `node` below, so
# `migrate deploy` fails on every start.
COPY --from=build --chown=node:node /app/node_modules ./node_modules
COPY --from=build --chown=node:node /app/dist ./dist
COPY --from=build --chown=node:node /app/prisma ./prisma
COPY --from=build --chown=node:node /app/package.json ./

# The base image ships an unprivileged `node` user. Running as root would mean a flaw in
# the app is a flaw in the container's root account.
USER node

EXPOSE 4000

# A container start is also a deploy, so pending migrations are applied first.
# `migrate deploy` only applies committed migrations — it never generates or resets one.
CMD ["sh", "-c", "npx prisma migrate deploy && node dist/server.js"]
