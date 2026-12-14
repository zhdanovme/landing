# zhdanov.me: статический лендинг-CV, отдаётся nginx.
# Копируются только файлы сайта — tests/, deploy/, .omx/ в образ не попадают.
FROM nginx:stable-alpine
COPY index.html styles.css script.js /usr/share/nginx/html/
COPY assets /usr/share/nginx/html/assets
# Без Cache-Control браузер сам решает, сколько держать файл, и смешивает новый HTML со старым CSS.
# no-cache: кеш разрешён, но каждый раз сверяется по ETag (304, если файл не менялся).
RUN echo 'add_header Cache-Control "no-cache";' > /etc/nginx/conf.d/cache.conf
EXPOSE 80
HEALTHCHECK --interval=10s --timeout=3s --retries=3 CMD wget -qO- http://127.0.0.1/ >/dev/null || exit 1
