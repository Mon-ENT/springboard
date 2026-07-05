#!/bin/sh
TEMP_DIR=$(mktemp -d)

yq '... comments="" | with_entries(select(.value != "" and .value != null))' conf/modules.yml | while IFS=": " read -r module version; do
  image_config=$(crane config "ghcr.io/mon-ent/$module:$version")
  package=$(echo "$image_config" | yq -r '.config.Env[] | select(test("^ENABLED_SERVICES=")) | split("=")[1]')
  jar_file="$TEMP_DIR/$module-$version.jar"

  curl -f -o "$jar_file" \
    "https://maven.opendigitaleducation.com/repository/public/$(echo "$package" | tr ".~" "/")/$version/$module-$version.jar" \
    || continue

  unzip -l "$jar_file" "public/*" || continue

  output_dir="/app/static/$module"
  unzip -q "$jar_file" "public/*" -d "$TEMP_DIR" || continue

  [ -d "$TEMP_DIR/public" ] || continue

  mkdir -p "$output_dir"
  mv "$TEMP_DIR/public" "$output_dir/"

  rm "$jar_file"
  rm -rf "$TEMP_DIR/public"
done

rm -rf "$TEMP_DIR"

for mapping in \
  "app-registry:appregistry" \
  "collaborative-editor:collaborativeeditor" \
  "scrap-book:scrapbook" \
  "fake-sso:sso" \
  "share-big-files:sharebigfiles" \
  "search-engine:searchengine"
do
  mv "/app/static/${mapping%%:*}" "/app/static/${mapping##*:}" || continue
done