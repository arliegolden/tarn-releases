#!/bin/sh
# Starts a Tarn server on this machine with Docker, or updates the one that is here:
#
#   curl -fsSL https://raw.githubusercontent.com/arliegolden/tarn-releases/main/server.sh | sh
#
# To give it an address without being asked, end that line with: | sh -s chat.example.com
# Everything goes in ~/tarn-server, or the folder in TARN_DIR. An update keeps messages, files and settings.
set -eu

say() { printf '%s\n' "$*"; }
stop() { printf '\n%s\n' "$*" >&2; exit 1; }
secret() { od -An -N32 -tx1 /dev/urandom | tr -d ' \n'; }
sha() { if command -v sha256sum >/dev/null; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d ' ' -f 1; }

setting() { sed -n "s/^$1=//p" .env | tail -n 1; }

settings() { # writes .env the first time
  address=$1
  if [ -z "$address" ] && [ -t 1 ] && (: < /dev/tty) 2>/dev/null; then
    say "What address will people use for your server, such as chat.example.com?"
    printf 'Leave it empty to try Tarn on this computer only: '
    read -r address < /dev/tty || address=
  fi
  address=${address#http://}; address=${address#https://}; address=${address%/}
  case $address in
    '') ;;
    *[!A-Za-z0-9.-]* | .* | -* | *.) stop "\"$address\" is not an address Tarn can use. Give a name such as chat.example.com, or a public IP address." ;;
    *.*) ;;
    *) stop "\"$address\" is not an address Tarn can use. Give a name such as chat.example.com, or a public IP address." ;;
  esac
  umask 077
  {
    say "# Settings of your Tarn server. After a change, run in this folder: docker compose up -d"
    if [ -n "$address" ]; then
      say "TARND_DOMAIN=$address"
      say "TARND_PORT=443"
      say "TARND_SFU_SECRET=$(secret)"
      if [ "$(uname -s)" = Linux ]; then
        say "TARND_TURN=turn:$address:3478,turn:$address:3478?transport=tcp"
        say "TARND_TURN_SECRET=$(secret)"
        say "COMPOSE_PROFILES=calls,screens"
      else
        say "COMPOSE_PROFILES=screens"
      fi
    fi
  } > .env.new
  mv .env.new .env
}

main() {
  from=${TARN_FROM:-https://github.com/arliegolden/tarn-releases/releases/latest/download}
  command -v docker >/dev/null || stop "Tarn needs Docker. Install it from https://docs.docker.com/get-docker/ and run this again."
  docker compose version >/dev/null 2>&1 || stop "Tarn needs Docker Compose, which comes with newer versions of Docker: https://docs.docker.com/compose/install/"
  docker info >/dev/null 2>&1 || stop "Docker is not running, or this account may not use it. Start Docker, or end the line with \"| sudo sh\" in place of \"| sh\"."
  case $(docker version --format '{{.Server.Arch}}') in
    amd64) arch=amd64 ;;
    arm64) arch=arm64 ;;
    *) stop "There is no Tarn server for this kind of processor." ;;
  esac

  # The same server, also when another account started it.
  here=$(docker ps -a --filter label=com.docker.compose.project=tarn-server --format '{{.Label "com.docker.compose.project.working_dir"}}' | head -n 1)
  dir=${TARN_DIR:-${here:-$HOME/tarn-server}}
  mkdir -p "$dir"; cd "$dir"
  file=Tarn-server-$arch.tar.gz
  temp=$(mktemp -d ./.download.XXXXXX); trap 'rm -rf "${temp:?}"' EXIT; trap 'exit 1' INT TERM

  curl -fsSL "$from/$file.sha256" -o "$temp/sum" || stop "Could not find a release of the Tarn server. Are you online? The releases are at https://github.com/arliegolden/tarn-releases/releases"
  want=$(cut -d ' ' -f 1 "$temp/sum")
  if [ "$(cat .installed 2>/dev/null)" = "$want" ]; then
    say "This is already the newest version."
  else
    say "Downloading the newest Tarn server..."
    curl -fL --progress-bar "$from/$file" -o "$temp/$file" || stop "The download failed. Run this again to retry."
    [ "$(sha "$temp/$file")" = "$want" ] || stop "The download is damaged. Run this again to retry."
    tar -xzf "$temp/$file" -C "$temp"
    if [ -f compose.yaml ] && [ -n "$(docker compose ps -q --status running postgres 2>/dev/null)" ]; then
      say "Saving a copy of the database first, in $dir/before-update.dump"
      (umask 077; docker compose exec -T postgres pg_dump -U tarn -Fc tarn > "$temp/dump" < /dev/null) || stop "Could not copy the database, so nothing was changed."
      mv "$temp/dump" before-update.dump
    fi
    docker load -q -i "$temp/images.tar" >/dev/null
    mv "$temp/compose.yaml" compose.yaml
  fi
  if [ ! -f .env ]; then settings "${1:-}"
  elif [ -n "${1:-}" ]; then say "This server already has settings. To change its address, edit $dir/.env"
  fi

  # Behind a router, or at some providers, the public address is not one of this machine's own. The relay has to know it.
  address=$(setting TARND_DOMAIN)
  if [ -n "$(setting TARND_TURN)" ] && [ -z "$(setting TARND_TURN_ADDRESS)" ]; then
    public=$(getent ahostsv4 "$address" 2>/dev/null | awk 'NR == 1 { print $1 }') || public=
    if [ -n "$public" ] && ! hostname -I 2>/dev/null | tr ' ' '\n' | grep -qxF "$public"; then printf '\nTARND_TURN_ADDRESS=%s\n' "$public" >> .env; fi
  fi

  say "Starting..."
  # Always this name, whatever the folder is called, unless .env says otherwise.
  grep -q '^COMPOSE_PROJECT_NAME=' .env || printf '\nCOMPOSE_PROJECT_NAME=tarn-server\n' >> .env
  # Only the server itself has to be ready: the hub for screens starts once the address leads somewhere.
  { docker compose up -d < /dev/null && docker compose up -d --wait --wait-timeout 180 tarnd < /dev/null; } || {
    docker compose logs --tail 20 tarnd >&2 || true
    stop "Tarn did not start. The reason should be in the lines above. Your settings are in $dir/.env"
  }
  [ -z "${want:-}" ] || say "$want" > .installed

  port=$(setting TARND_PORT); port=${port##*:}
  say ""
  if [ -n "$address" ]; then say "Tarn is running at https://$address"; else say "Tarn is running at http://localhost:${port:-8080}"; fi
  code=$(docker compose logs --no-log-prefix tarnd 2>&1 < /dev/null | awk '/has no owner yet/ { near = 1; next } near && NF { print $1; near = 0 }' | tail -n 1)
  if [ -n "$code" ]; then say ""; say "In the Tarn app, join that address with this code to become its owner, if nobody has yet:"; say ""; say "    $code"; fi
  if [ -n "$address" ]; then
    say ""
    say "The address has to lead to this machine, with these ports open:"
    say "    443 TCP, 3490 UDP, 3478 TCP and UDP, 49160 to 49959 UDP"
    say "The first is for chat. The others are for screens and calls."
    if command -v getent >/dev/null && ! getent ahosts "$address" >/dev/null; then
      say "It does not lead anywhere yet. Once it does, run the same line again."
    fi
  fi
  say ""
  say "Its settings are in $dir/.env"
  say "To update it, run the same line again."
}

# All of it is read before any of it runs, so that half a download does nothing.
main "$@"
