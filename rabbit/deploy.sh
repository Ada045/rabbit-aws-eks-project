#!/usr/bin/env bash
# Runs on the server, next to docker-compose.yml. Usage: deploy.sh IMAGE_TAG
set -euo pipefail

ECR=926337676555.dkr.ecr.eu-west-2.amazonaws.com
export IMAGE_TAG=$1

cd /home/ubuntu/rabbit-lms
[ -f rabbit/.env ] || { echo "No rabbit/.env file in $PWD"; exit 1; }

start() {
  docker compose up -d --force-recreate backend frontend
}

healthy() {
  for _ in {1..18}; do
    sleep 5
    if curl -fs -o /dev/null http://127.0.0.1:3000/health &&
       curl -fs -o /dev/null http://127.0.0.1:8080/ &&
       [[ "$(docker logs rabbit-backend 2>&1)" == *"MongoDB Connected Successfully"* ]]; then
      return 0
    fi
  done
  return 1
}

aws ecr get-login-password --region eu-west-2 | docker login --username AWS --password-stdin "$ECR"
docker compose pull -q

OLD=$(docker ps --filter "name=^rabbit-backend$" --format '{{.Image}}')

if start && healthy; then
  echo "Deployed $IMAGE_TAG"
  cp docker-compose.yml docker-compose.good.yml
  for REPO in rabbit-backend rabbit-frontend; do
    docker images "$ECR/$REPO" --format '{{.Repository}}:{{.Tag}}' | grep -vxF "$ECR/$REPO:$IMAGE_TAG" | xargs -r docker rmi || true
  done
  exit 0
fi

echo "Deploy failed. Last logs:"
docker logs --tail 30 rabbit-backend || true
docker logs --tail 10 rabbit-frontend || true

if [ -n "$OLD" ]; then
  echo "Going back to $OLD"
  cp docker-compose.good.yml docker-compose.yml || true
  export IMAGE_TAG=${OLD##*:}
  start
else
  docker compose stop backend frontend || true
fi
exit 1
