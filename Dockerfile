FROM node:22-alpine
# Pin this base image by digest (node:22-alpine@sha256:...) before production use.
# Dependabot watches this file and opens digest bumps.

WORKDIR /app
ENV NODE_ENV=production
ENV PORT=8080
ARG SERVICE_NAME=sample-service
ENV SERVICE_NAME=${SERVICE_NAME}

COPY package.json ./
COPY src ./src

USER node
EXPOSE 8080
CMD ["node", "src/server.js"]
