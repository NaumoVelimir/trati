#!/bin/bash
# Выкладка приложения на сайт.
#   ./deploy.sh "Что изменилось"   поднять версию, закоммитить, отправить, дождаться обновления сайта
#   ./deploy.sh --check            только сравнить сайт с локальными файлами
set -euo pipefail
cd "$(dirname "$0")"

SITE="${SITE:-https://naumovelimir.github.io/trati}"
WAIT="${WAIT:-60}"   # сколько секунд ждать сайт
APP="index.html styles.css app.js sw.js manifest.webmanifest icons"

stop() { echo "Стоп: $1" >&2; exit 1; }
version() { sed -n "s/^const VERSION = 'v\([0-9]*\)';.*/\1/p"; }

# Сравнивает с сайтом каждый файл приложения; печатает те, что отличаются
stale() {
  local f
  for f in $(git ls-files $APP); do
    curl -sf -m 10 "$SITE/$f?x=$RANDOM$RANDOM" 2>/dev/null | cmp -s - "$f" || echo "$f"
  done
}
check() {
  local end=$((SECONDS + $1)) left
  while :; do
    left=$(stale)
    [ -z "$left" ] && { echo "Готово: на сайте v$(version < sw.js)."; return 0; }
    [ $SECONDS -ge $end ] && break
    sleep 4
  done
  echo "Сайт отличается от локальных файлов: $(echo $left)" >&2
  echo "GitHub может обновлять сайт пару минут. Проверить ещё раз: ./deploy.sh --check" >&2
  return 1
}

[ "${1:-}" = "--check" ] && { check 0; exit; }
MSG="${1:-}"
[ -n "$MSG" ] || stop 'нужно описание: ./deploy.sh "Что изменилось"'
[ "$(git branch --show-current)" = main ] || stop "ветка не main"

# Репозиторий публичный: новые файлы сами не добавляются, чтобы не утекло личное
NEW=$(git ls-files --others --exclude-standard)
[ -z "$NEW" ] || stop "есть новые файлы, добавь нужные через git add, лишние убери: $(echo $NEW)"

git fetch -q origin main
[ "$(git rev-list --count HEAD..origin/main)" = 0 ] || stop "на GitHub есть коммиты, которых нет здесь: сначала git pull --ff-only"

if ! git diff --quiet HEAD; then
  if command -v node >/dev/null; then
    for f in app.js sw.js; do node --check "$f" || stop "ошибка в $f"; done
  fi
  # Версию поднимаем, если менялось само приложение и её ещё не подняли руками
  if ! git diff --quiet HEAD -- $APP; then
    OLD=$(git show HEAD:sw.js | version); NOW=$(version < sw.js)
    [ -n "$OLD" ] && [ -n "$NOW" ] || stop "не нашёл VERSION в sw.js"
    if [ "$NOW" -le "$OLD" ]; then
      sed -i '' "s/^const VERSION = 'v[0-9]*';/const VERSION = 'v$((OLD + 1))';/" sw.js
    fi
  fi
  git add -u
  git commit -q -m "$MSG"
elif [ "$(git rev-list --count origin/main..HEAD)" = 0 ]; then
  stop "выкладывать нечего, изменений нет"
fi
git push -q origin main
echo "Отправлено: $(git log --oneline -1)"
check "$WAIT"
