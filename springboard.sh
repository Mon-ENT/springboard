#!/bin/sh
clean() {
  echo "Cette commande va supprimer tous les conteneurs et les données associées."
  printf "Souhaitez-vous continuer ? (o/N) "
  read -r answer
  [ "$answer" = "o" ] || [ "$answer" = "O" ] || return

  docker compose down -v --remove-orphans
  echo "La suppression a bien été effectuée."
}

init() {
  if ! command -v yq >/dev/null 2>&1; then
    echo "yq n'est pas installé. Merci de l'installer avant de continuer."
    exit 1
  fi

  echo "Si vous souhaitez changer la version des modules, vous pouvez le faire dans le fichier 'conf/modules.yml' avant de continuer."
  echo "Le script continuera automatiquement après 3 secondes..."
  sleep 3

  cp docker-compose.base.yml docker-compose.yml
  cp conf/entcore.base.json conf/entcore.json

  #DOCKER_SWARM=$(docker info --format '{{.Swarm.LocalNodeState}}' 2>/dev/null)
  DOCKER_SWARM="active" # only for developement purposes. please do not push this in putain de production.
  if [ "$DOCKER_SWARM" = "active" ]; then
    initSwarm
  fi

  yq '... comments="" | with_entries(select(.value != "" and .value != null))' conf/modules.yml | while IFS=": " read -r module version; do
    yq -i '
      .services["vertx-'"$module"'"].image = "ghcr.io/mon-ent/'"$module"':'"$version"'" |
      .services["vertx-'"$module"'"].volumes += [
        "./conf/entcore.json:/opt/conf/entcore.json:ro",
        "./conf/zookeeper.json:/srv/springboard/conf/zookeeper.json:ro"
      ]
    ' docker-compose.yml

    [ "$DOCKER_SWARM" = "active" ] && yq -i '.services["'"$module"'"].deploy.mode = "global"' docker-compose.yml

    yq -i '.services += [load("conf/modules/'"$module"'.json")]' conf/entcore.json
  done

  printf "Quel est le domaine principal utilisé pour accéder à votre ENT (ex : portail.mon-ent.fr) ? "
  read -r host

  sed -i "s/{{ host }}/$host/g" conf/entcore.json
  echo "Si ce n'est pas déjà fait, lancez l'ENT à l'aide de la commande './springboard.sh run'."
  echo "Aucun proxy inverse n'est à configurer !"
  echo "Connectez-vous simplement à votre ENT via l'adresse suivante : https://$host/auth/login."
}

initSwarm() {
  #NODES=$(docker node ls --format '{{.ID}}' | wc -l)
  NODES=2

  if [ $NODES -lt 3 ]; then
    echo "Le nombre de nœuds est inférieur à 3. En dessous de ce nombre, la haute disponibilité ne peut pas être garantie."
    printf "Souhaitez-vous continuer ? (o/N) "
    read -r answer
    [ "$answer" = "o" ] || [ "$answer" = "O" ] || return
  fi

  if [ $((NODES % 2)) -eq 0 ]; then
    echo "Afin de stabiliser le quorum, le nombre de répliques est fixé à $((NODES - 1)) au lieu de $NODES."
    NODES=$((NODES - 1))
  fi

  # Elasticsearch
  ELASTICSEARCH_NODES=$(seq 1 $NODES | xargs -I{} echo "elasticsearch-{}" | paste -sd,)
  yq -i '
    .services.elasticsearch.deploy.replicas = '$NODES' |
    .services.elasticsearch.deploy.placement.preferences.spread = "node.id" |
    del(.services.elasticsearch.environment."discovery.type") |
    .services.elasticsearch.environment."cluster.name" = "entcore" |
    .services.elasticsearch.environment."cluster.initial_master_nodes" = "'"$ELASTICSEARCH_NODES"'" |
    .services.elasticsearch.environment."discovery.seed_hosts" = "'"$ELASTICSEARCH_NODES"'" |
    .services.elasticsearch.environment."node.name" = "elasticsearch-{{.Task.Slot}}" |
    .services.elasticsearch.volumes[0] = "elasticsearch-{{.Task.Slot}}:/usr/share/elasticsearch/data"
  ' docker-compose.yml

  # MongoDB
  MONGO_MEMBERS=$(seq 1 $NODES | xargs -I{} echo '{ _id: {}, host: \"mongo-{}:27017\" }' | paste -sd,)
  yq -i '
    .services.mongo.command = "mongosh --eval '\''rs.initiate({ _id: \"rs0\", members: ['"$MONGO_MEMBERS"'] })'\''" |
    .services.mongo.deploy.replicas = '$NODES' |
    .services.mongo.deploy.placement.preferences.spread = "node.id" |
    .services.mongo.volumes[0] = "mongo-{{.Task.Slot}}:/data/db"
  ' docker-compose.yml

  # TODO: NATS
  yq -i '.services.nats.deploy.mode = "global"' docker-compose.yml

  # Neo4J
  NEO4J_HOSTS=$(seq 1 $NODES | xargs -I{} echo "neo4j-{}:5001" | paste -sd,)
  yq -i '
    .services.neo4j.deploy.replicas = '$NODES' |
    .services.neo4j.deploy.placement.preferences.spread = "node.id" |
    .services.neo4j.environment.NEO4J_dbms_mode = "HA" |
    .services.neo4j.environment.NEO4J_ha_initial__hosts = "'"$NEO4J_HOSTS"'" |
    .services.neo4j.environment.NEO4J_ha_server__id = "{{.Task.Slot}}" |
    .services.neo4j.volumes[0] = "neo4j-{{.Task.Slot}}:/data"
  ' docker-compose.yml

  NEO4J_URIS=$(seq 1 $NODES | xargs -I{} echo '"http://neo4j-{}:7474/db/data"' | paste -sd,)
  yq -i ".sharedConf.neo4jConfig.server-uris = [$NEO4J_URIS]" conf/entcore.json

  # PDF
  yq -i '.services.pdf.deploy.mode = "global"' docker-compose.yml

  # TODO: Postgres
  # TODO: ghcr.io/mon-ent/patroni
  #yq -i '
  #  .services.postgres.image = "ghcr.io/mon-ent/postgres:" + (.services.postgres.image | split(":")[1]) |
  #  .services.postgres.deploy.replicas = '$NODES' |

  #  del(.services.postgres.environment.POSTGRES_PASSWORD) |
  #  del(.services.postgres.environment.POSTGRES_USER) |
  #  .services.postgres.environment.PATRONI_SUPERUSER_PASSWORD = "${POSTGRES_PASSWORD}" |
  #  .services.postgres.environment.PATRONI_SUPERUSER_USERNAME = "${POSTGRES_USERNAME}" |
  #' docker-compose.yml

  # TODO: Redis

  # Traefik
  TRAEFIK_ZOOKEEPER_ENDPOINTS=$(seq 1 $NODES | xargs -I{} echo "zookeeper-{}:2181" | paste -sd,)
  yq -i '
    .services.traefik.deploy.mode = "global" |
    (.services.traefik.command[] | select(test("--providers.zookeeper.endpoints"))) = "--providers.zookeeper.endpoints='"$TRAEFIK_ZOOKEEPER_ENDPOINTS"'" |
    del(.services.traefik.ports) |
    with(.services.traefik.ports[0]; .target = 80 | .published = 80 | .protocol = "tcp" | .mode = "host") |
    with(.services.traefik.ports[1]; .target = 443 | .published = 443 | .protocol = "tcp" | .mode = "host") |
    with(.services.traefik.ports[2]; .target = 443 | .published = 443 | .protocol = "udp" | .mode = "host")
  ' docker-compose.yml

  # Zookeeper
  ZOOKEEPER_SERVERS=$(seq 1 $NODES | xargs -I{} echo "server.{}=zookeeper-{}:2888:3888;2181" | paste -sd" ")
  yq -i '
    .services.zookeeper.deploy.replicas = '$NODES' |
    .services.zookeeper.deploy.placement.preferences.spread = "node.id" |
    .services.zookeeper.hostname += "-{{.Task.Slot}}" |
    .services.zookeeper.environment.ZOO_SERVERS = "'"$ZOOKEEPER_SERVERS"'" |
    .services.zookeeper.environment.ZOO_MY_ID = "{{.Task.Slot}}"
  ' docker-compose.yml

  # Volumes
  for i in $(seq 1 $NODES); do
    yq -i '
      .volumes["elasticsearch-'"$i"'"] = {} |
      .volumes["mongo-'"$i"'"] = {} |
      .volumes["neo4j-'"$i"'"] = {}
    ' docker-compose.yml
  done

  yq -i "del(.volumes.elasticsearch) | del(.volumes.mongo) | del(.volumes.neo4j)" docker-compose.yml
}

for param in "$@"; do
  case $param in
    clean)
      clean
      ;;
    init)
      init
      ;;
    run)
      docker compose up -d
      ;;
    stop)
      docker compose down
      ;;
    help)
      echo "Usage : $0 [ clean | init | run | stop | help ]"
      echo "  clean : Supprime tous les conteneurs et les données associées."
      echo "  init  : Initialise le fichier docker-compose.yml à partir de docker-compose.base.yml et des versions des modules dans conf/services.yml."
      echo "  run   : Démarre les conteneurs en arrière-plan."
      echo "  stop  : Arrête les conteneurs et supprime les réseaux créés."
      echo "  help  : Affiche ce message d'aide."
      ;;
    *)
      echo "Paramètre inconnu : $param"
      echo "La liste des paramètres valides est : [ clean | init | run | stop | help ]"
      exit 1
      ;;
  esac
done