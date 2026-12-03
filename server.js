const http = require("http");
const WebSocket = require("ws");

const PORT = process.env.PORT || 9080;
let nextId = 1;

// Serveur HTTP minimal (utile pour les healthchecks d'hébergeurs comme Render/Fly)
const server = http.createServer((req, res) => {
  res.writeHead(200, { "Content-Type": "text/plain" });
  res.end("OK");
});

const wss = new WebSocket.Server({ server });
const clients = new Map(); // id -> ws

function broadcast(dataObj, excludeId = null) {
  const payload = JSON.stringify(dataObj);
  for (const [id, socket] of clients.entries()) {
    if (id !== excludeId && socket.readyState === WebSocket.OPEN) {
      socket.send(payload);
    }
  }
}

wss.on("connection", (ws) => {
  const id = nextId++;
  clients.set(id, ws);

  // Donne son ID au nouveau joueur + la liste des joueurs déjà présents
  const existingIds = Array.from(clients.keys()).filter((k) => k !== id);
  ws.send(JSON.stringify({ type: "welcome", id, peers: existingIds }));

  // Informe les autres qu'un joueur est arrivé
  broadcast({ type: "peer_joined", id }, id);

  ws.on("message", (raw) => {
    let msg;
    try {
      msg = JSON.parse(raw.toString());
    } catch {
      return;
    }

    if (msg.type === "state") {
      broadcast(
        {
          type: "state",
          id,
          x: msg.x,
          y: msg.y,
          z: msg.z,
          rot_y: msg.rot_y,
        },
        id
      );
    }
  });

  ws.on("close", () => {
    clients.delete(id);
    broadcast({ type: "peer_left", id }, id);
  });
});

server.listen(PORT, () => {
  console.log(`Relais WebSocket actif sur le port ${PORT}`);
});