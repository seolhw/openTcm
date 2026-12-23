FROM node:22-alpine
WORKDIR /srv/sync
COPY package.json package-lock.json ./
RUN npm ci --omit=dev --ignore-scripts
COPY db.mjs server.mjs queries.mjs import.mjs delete.mjs ./
ENV SYNC_HOST=0.0.0.0 SYNC_PORT=8787
EXPOSE 8787
USER node
CMD ["node","server.mjs"]
