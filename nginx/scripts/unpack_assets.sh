#!/bin/sh
find -L ./assets/js/node_modules/ -mindepth 1 -maxdepth 2 -type d -name "dist" | \
  sed -e "s|assets/js/node_modules/||" | sed -e "s|dist||" | \
  xargs -I{} mv ./assets/js/node_modules/{}dist/ ./assets/js/{}

find -L ./assets/themes/node_modules/ -mindepth 1 -maxdepth 2 -type d -name "dist" | \
  sed -e "s|assets/themes/node_modules/||" | sed -e "s|dist||" | \
  xargs -I{} mv ./assets/themes/node_modules/{}dist/ ./assets/themes/{}