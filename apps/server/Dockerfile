# Stickler Server: one container, one volume (/data), one port (8080). See README.md.
FROM node:24-alpine
WORKDIR /app
ENV NODE_ENV=production STICKLER_DATA=/data PORT=8080
COPY package.json package-lock.json ./
RUN npm ci --omit=dev --ignore-scripts && npm cache clean --force
COPY src ./src
RUN printf '#!/bin/sh\nexec node /app/src/main.ts "$@"\n' > /usr/local/bin/stickler-server \
 && chmod +x /usr/local/bin/stickler-server \
 && mkdir -p /data && chown node:node /data
USER node
VOLUME /data
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=5s CMD wget -qO /dev/null http://127.0.0.1:8080/api/info || exit 1
ENTRYPOINT ["stickler-server"]
CMD ["serve"]
