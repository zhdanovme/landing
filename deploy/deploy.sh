#!/usr/bin/env bash
# Деплой zhdanov.me (сервер void0org, Coolify: проект zhdanov.me,
# приложение zhdanov-landing, тип dockerimage, nginx со статикой).
#
#   deploy/deploy.sh                собрать образ из HEAD и выкатить
#   deploy/deploy.sh --switch SHA   переключить на собранный образ (откат)
#
# Образ собирается на сервере из `git archive HEAD` (незакоммиченное не
# попадает), пушится в локальный registry localhost:5000, Coolify получает
# новый тег. Все ssh-вызовы идут через одно мультиплексированное соединение.
set -euo pipefail

HOST=void0org
REMOTE_DIR=/root/zhdanov-landing
IMAGE=localhost:5000/zhdanov-landing
# sslip-адрес всегда указывает на void0org — по нему проверяется сам деплой;
# публичный домен проверяется информативно (зависит от DNS).
CHECK_URL=https://zhdanov.147-93-157-207.sslip.io
PUBLIC_URL=https://zhdanov.me
ROLLOUT_TIMEOUT_S=300

die() {
  echo "[deploy] ОШИБКА: $*" >&2
  exit 1
}
log() { echo "[deploy] $*"; }

# /tmp + %C (хэш): путь unix-сокета обязан быть короче 104 байт.
SSH_OPTS=(-o BatchMode=yes -o ConnectTimeout=20 -o ControlMaster=auto -o "ControlPath=/tmp/zhdanov-deploy-%C" -o ControlPersist=120)
trap 'ssh "${SSH_OPTS[@]}" -O exit "$HOST" 2>/dev/null || true' EXIT
remote() { ssh "${SSH_OPTS[@]}" "$HOST" "$@" </dev/null; }

cd "$(git rev-parse --show-toplevel)"
APP_UUID=$(sed -n 's/^APP_UUID=//p' deploy/app.coolify)
[[ -n $APP_UUID ]] || die "нет uuid приложения (deploy/app.coolify)"

coolify_switch() {
  local php="\$a = App\\Models\\Application::where('uuid', '$APP_UUID')->firstOrFail(); echo \$a->docker_registry_image_tag . ' -> '; \$a->docker_registry_image_tag = '$1'; \$a->save(); \$d = (string) new Visus\\Cuid2\\Cuid2(); queue_application_deployment(application: \$a, deployment_uuid: \$d, force_rebuild: false); echo \$a->docker_registry_image_tag . ' deployment=' . \$d;"
  printf '%s' "$php" |
    ssh "${SSH_OPTS[@]}" "$HOST" 'docker exec -i coolify php artisan tinker --execute="$(cat)"'
  echo
}

wait_rollout() {
  local deadline=$((SECONDS + ROLLOUT_TIMEOUT_S)) state=
  while ((SECONDS < deadline)); do
    state=$(remote "docker ps --filter name=$APP_UUID --format '{{.Image}} {{.Status}}'" | head -1)
    if [[ $state == "$IMAGE:$1 "* && $state == *"(healthy)"* ]]; then
      log "контейнер: $state"
      return 0
    fi
    sleep 5
  done
  die "за ${ROLLOUT_TIMEOUT_S}s не перешли на $1 (сейчас: ${state:-нет контейнера})"
}

# <title> берётся из выкатываемого коммита: он меняется вместе с контентом,
# а при откате должен совпасть со старым.
load_expected_title() {
  EXPECT=$(git show "$1:index.html" 2>/dev/null | grep -o '<title>.*</title>') ||
    die "не найден <title> в index.html коммита $1"
}

fetch_ok() { curl -fsS -m 20 "$1/" 2>/dev/null | grep -qF "$EXPECT"; }

verify_site() {
  local i
  for i in 1 2 3 4 5 6; do
    fetch_ok "$CHECK_URL" && break
    ((i < 6)) || die "$CHECK_URL/ не отдаёт страницу"
    sleep 5
  done
  log "$CHECK_URL/ → ok"
  if fetch_ok "$PUBLIC_URL"; then
    log "$PUBLIC_URL/ → ok"
  else
    log "! $PUBLIC_URL/ не отдаёт страницу (DNS ещё не на void0org или нет сертификата)"
  fi
}

if [[ ${1:-} == --switch ]]; then
  SHA=${2:-}
  [[ $SHA =~ ^[0-9a-f]{7,40}$ ]] || die "--switch требует sha образа"
  load_expected_title "$SHA"
  coolify_switch "$SHA"
  wait_rollout "$SHA"
  verify_site
  exit 0
fi

git diff --quiet HEAD || log "! есть незакоммиченные правки — в образ попадёт только HEAD"
git cat-file -e HEAD:Dockerfile 2>/dev/null || die "Dockerfile не закоммичен"
SHA=$(git rev-parse --short HEAD)
load_expected_title "$SHA"
log "исходники HEAD ($SHA) → $HOST:$REMOTE_DIR/src"
remote "rm -rf $REMOTE_DIR/src && mkdir -p $REMOTE_DIR/src"
git archive HEAD | ssh "${SSH_OPTS[@]}" "$HOST" "tar -x -C $REMOTE_DIR/src"

log "docker build $IMAGE:$SHA (лог: $REMOTE_DIR/build-$SHA.log)"
remote "cd $REMOTE_DIR/src && { docker build -t $IMAGE:$SHA . >$REMOTE_DIR/build-$SHA.log 2>&1 || { tail -40 $REMOTE_DIR/build-$SHA.log; exit 1; }; } && docker push -q $IMAGE:$SHA" ||
  die "сборка или push образа не прошли"

coolify_switch "$SHA"
wait_rollout "$SHA"
verify_site
log "готово: $SHA"
