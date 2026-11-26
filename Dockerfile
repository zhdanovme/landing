# zhdanov.me: статический лендинг-CV, отдаётся nginx.
# Копируются только файлы сайта — tests/, deploy/, .omx/ в образ не попадают.
FROM nginx:stable-alpine
COPY index.html styles.css script.js /usr/share/nginx/html/
COPY assets /usr/share/nginx/html/assets
EXPOSE 80
HEALTHCHECK --interval=10s --timeout=3s --retries=3 CMD wget -qO- http://127.0.0.1/ >/dev/null || exit 1
