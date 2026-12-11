FROM node:24-alpine

WORKDIR /app
ENV NODE_ENV=production

# Primero solo las dependencias, para que Docker reutilice esta capa
# mientras package.json y package-lock.json no cambien
COPY package.json package-lock.json ./
RUN npm ci --omit=dev

COPY src ./src

USER node
EXPOSE 3000

HEALTHCHECK --interval=10s --timeout=5s --retries=5 \
    CMD wget -qO- http://localhost:3000/api/health > /dev/null || exit 1

CMD ["node", "src/server.js"]
