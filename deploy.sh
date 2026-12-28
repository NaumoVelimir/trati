#!/bin/bash
# Выкладка приложения на сайт.
#   ./deploy.sh "Что изменилось" app.js styles.css   поднять версию, закоммитить названные файлы,
#                                                    отправить, дождаться обновления сайта
#   ./deploy.sh --check                              только сравнить сайт с локальными файлами
# В папке могут одновременно работать несколько сессий. Поэтому файлы называются явно, а если изменено
# что-то ещё, скрипт останавливается: иначе на сайт уходят чужие незаконченные правки.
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
[ -n "$MSG" ] || stop 'нужно описание и файлы: ./deploy.sh "Что изменилось" app.js styles.css'
shift
[ "$(git branch --show-current)" = main ] || stop "ветка не main"

# Всё изменённое и новое должно быть названо; sw.js скрипт меняет сам, но чужую правку в нём тоже покажет
EXTRA=""
while IFS= read -r f; do
  [ -n "$f" ] || continue
  for a in "$@"; do [ "$a" = "$f" ] && continue 2; done
  EXTRA="$EXTRA $f"
done <<< "$(git diff --name-only HEAD; git ls-files --others --exclude-standard)"
[ -z "$EXTRA" ] || stop "изменены файлы, которых нет в команде:$EXTRA. Посмотри git diff: твои назови в команде, чужие не трогай"
for a in "$@"; do [ -f "$a" ] || stop "нет файла $a"; done

git fetch -q origin main
[ "$(git rev-list --count HEAD..origin/main)" = 0 ] || stop "на GitHub есть коммиты, которых нет здесь: сначала git pull --ff-only"

if [ $# -gt 0 ]; then
  git add -- "$@"
  git diff --cached --quiet && stop "в названных файлах нет изменений"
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
  git add -- sw.js
  git commit -q -m "$MSG"
elif [ "$(git rev-list --count origin/main..HEAD)" = 0 ]; then
  stop "выкладывать нечего, изменений нет"
fi
git push -q origin main
echo "Отправлено: $(git log --oneline -1)"
check "$WAIT"
