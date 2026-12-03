#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"

export PORT="${PORT:-9080}"

if ! command -v node >/dev/null 2>&1; then
	echo "Erreur : Node.js n'est pas installé."
	exit 1
fi

if [ ! -f "package.json" ]; then
	npm init -y >/dev/null
fi

if [ ! -d "node_modules/ws" ]; then
	echo "Installation de ws..."
	npm install ws
fi

cleanup() {
	echo ""
	echo "Arrêt du serveur..."
	exit 0
}
trap cleanup INT TERM

echo "Démarrage du relais WebSocket sur le port $PORT..."
exec node server.js
