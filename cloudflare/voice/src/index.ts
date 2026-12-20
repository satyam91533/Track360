import { DurableObject } from "cloudflare:workers";

export interface Env {
  CALL_ROOMS: DurableObjectNamespace<CallRoom>;
  TRACK360_API_ORIGIN: string;
}

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    const url = new URL(request.url);
    if (url.pathname === "/health") {
      return Response.json({ ok: true, service: "Track360 voice signaling" });
    }
    if (!url.pathname.startsWith("/ws/")) {
      return new Response("Not found", { status: 404 });
    }
    if (request.headers.get("Upgrade")?.toLowerCase() !== "websocket") {
      return new Response("WebSocket upgrade required", { status: 426 });
    }

    const token = request.headers.get("Authorization")?.replace(/^Bearer\s+/i, "");
    if (!token) return Response.json({ detail: "Authentication required." }, { status: 401 });

    const parts = url.pathname.split("/").filter(Boolean);
    const peerId = Number(parts[1]);
    const roomId = parts[2] ?? "";
    if (!Number.isSafeInteger(peerId) || peerId <= 0 || !/^[a-f0-9-]{16,64}$/i.test(roomId)) {
      return Response.json({ detail: "Invalid peer or call room." }, { status: 400 });
    }

    // The Django API validates the JWT and checks that both accounts have an
    // accepted, active Track360 friendship/sharing relationship.
    const auth = await fetch(new URL("/api/calls/authorize/?peer_id=" + peerId + "&room_id=" + encodeURIComponent(roomId), env.TRACK360_API_ORIGIN), {
      headers: { Authorization: "Bearer " + token, Accept: "application/json" },
    });
    if (!auth.ok) return new Response(await auth.text(), { status: auth.status });
    const identity = await auth.json() as { caller_id: number; peer_id: number; allowed: boolean };
    if (!identity.allowed || !identity.caller_id) {
      return Response.json({ detail: "Call is not authorized." }, { status: 403 });
    }

    const id = env.CALL_ROOMS.idFromName(roomId);
    const stub = env.CALL_ROOMS.get(id);
    const forwarded = new Request(request);
    forwarded.headers.set("X-Track360-User", String(identity.caller_id));
    forwarded.headers.set("X-Track360-Peer", String(identity.peer_id));
    return stub.fetch(forwarded);
  },
};

export class CallRoom extends DurableObject<Env> {
  async fetch(request: Request): Promise<Response> {
    if (request.headers.get("Upgrade")?.toLowerCase() !== "websocket") {
      return new Response("WebSocket upgrade required", { status: 426 });
    }
    const userId = request.headers.get("X-Track360-User");
    const peerId = request.headers.get("X-Track360-Peer");
    if (!userId || !peerId || userId === peerId) {
      return new Response("Invalid call participants", { status: 403 });
    }
    const pair = new WebSocketPair();
    const client = pair[0];
    const server = pair[1];
    this.ctx.acceptWebSocket(server);
    server.serializeAttachment({ userId, peerId });
    server.send(JSON.stringify({ type: "connected", userId }));
    for (const socket of this.ctx.getWebSockets()) {
      if (socket !== server) {
        const attachment = socket.deserializeAttachment() as { userId?: string } | null;
        if (attachment?.userId !== userId) {
          socket.send(JSON.stringify({ type: "peer_joined", userId }));
          server.send(JSON.stringify({ type: "peer_joined", userId: attachment?.userId }));
        }
      }
    }
    return new Response(null, { status: 101, webSocket: client });
  }

  async webSocketMessage(socket: WebSocket, message: string | ArrayBuffer): Promise<void> {
    const raw = typeof message === "string" ? message : new TextDecoder().decode(message);
    if (raw.length > 64_000) {
      socket.close(1009, "Message too large");
      return;
    }
    let data: Record<string, unknown>;
    try {
      data = JSON.parse(raw);
    } catch {
      socket.send(JSON.stringify({ type: "error", detail: "Invalid JSON message." }));
      return;
    }
    const allowed = new Set(["offer", "answer", "ice_candidate", "hangup", "ringing", "accept", "reject"]);
    if (typeof data.type !== "string" || !allowed.has(data.type)) {
      socket.send(JSON.stringify({ type: "error", detail: "Unsupported signaling message." }));
      return;
    }
    const sender = socket.deserializeAttachment() as { userId: string; peerId: string };
    const payload = JSON.stringify({ ...data, fromUserId: sender.userId });
    for (const other of this.ctx.getWebSockets()) {
      if (other === socket) continue;
      const attachment = other.deserializeAttachment() as { userId?: string } | null;
      if (attachment?.userId === sender.peerId) other.send(payload);
    }
  }

  async webSocketClose(socket: WebSocket, code: number, reason: string): Promise<void> {
    for (const other of this.ctx.getWebSockets()) {
      if (other !== socket) other.send(JSON.stringify({ type: "peer_disconnected" }));
    }
    try { socket.close(code, reason); } catch { /* already closed */ }
  }
}
