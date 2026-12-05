#!/bin/sh
# arg 1 = dir
# arg 2 = car executable
# arg 3 = car repo url prefix

for f in "$1"/*.tar.zst; do
  [ -e "$f" ] || continue
  case "$f" in *.car.tar.zst) continue ;; esac
  name=${f%.tar.zst}

  rdmd convert.d "$f" "$name.car.tar.zst"
done

"$2" repo generate "$1" "$1"/all.json "$3"
