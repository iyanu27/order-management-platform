# syntax=docker/dockerfile:1

# ---- build: compile TypeScript and generate the Prisma client ----
FROM node:22-alpine AS build
WORKDIR /app
COPY package*.json ./
RUN npm ci
COPY tsconfig.json ./
COPY prisma ./prisma
RUN npx prisma generate
COPY src ./src
RUN npm run build && npm prune --omit=dev

# ---- runtime: production deps only, non-root ----
FROM node:22-alpine AS runtime
RUN apk add --no-cache openssl \
 && apk upgrade --no-cache
WORKDIR /app
ENV NODE_ENV=production \
    PORT=3000 \
    NPM_CONFIG_UPDATE_NOTIFIER=false

COPY --from=build --chown=node:node /app/node_modules ./node_modules
COPY --from=build --chown=node:node /app/dist ./dist
COPY --chown=node:node prisma ./prisma
COPY --chown=node:node package.json ./

# Remove package managers from the runtime image: the app is started with node directly,
# and the bundled npm/yarn are a common source of image CVEs.
RUN rm -rf /usr/local/lib/node_modules/npm /usr/local/lib/node_modules/corepack \
           /usr/local/bin/npm /usr/local/bin/npx /usr/local/bin/corepack \
           /opt/yarn-* /usr/local/bin/yarn /usr/local/bin/yarnpkg

USER node
EXPOSE 3000
# Migrations: node node_modules/prisma/build/index.js migrate deploy (see k8s migration job)
CMD ["node", "dist/server.js"]
