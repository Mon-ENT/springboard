#!/bin/sh
TEMP_DIR=$(mktemp -d)

yq '... comments="" | with_entries(select(.value == "" and .value != null))' conf/modules.yml | while IFS=": " read -r module version; do
  image_config=$(crane config "ghcr.io/mon-ent/$module:latest")
  package=$(echo "$image_config" | yq -r '.config.Env[] | select(test("^ENABLED_SERVICES=")) | split("=")[1]')
  version=$(echo "$image_config" | yq -r '.config.Env[] | select(test("^MODULE_VERSION=")) | split("=")[1]')
  jar_file="$TEMP_DIR/$module-$version.jar"

  curl -f -o "$jar_file" \
    "https://maven.opendigitaleducation.com/repository/public/$(echo "$package" | tr ".~" "/")/$version/$module-$version.jar" \
    || continue

  unzip -q "$jar_file" "template.j2" -d "./conf/modules/" || continue
  mv "./conf/modules/template.j2" "./conf/modules/DISABLED/TODO/$module.json"
  rm "$jar_file"
done

rm -rf "$TEMP_DIR"