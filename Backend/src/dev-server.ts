import { createServer } from "node:http";
import { handle } from "./router.js";

// Local secrets (GEMINI_API_KEY, …) live in Backend/.env.local, which git ignores.
try {
  process.loadEnvFile(".env.local");
} catch {}

const port = Number(process.env.PORT ?? 8787);

createServer(async (req, res) => {
  const chunks: Buffer[] = [];
  for await (const chunk of req) chunks.push(chunk as Buffer);
  const request = new Request(`http://localhost:${port}${req.url}`, {
    method: req.method,
    headers: req.headers as Record<string, string>,
    body: req.method === "GET" || req.method === "HEAD" ? undefined : Buffer.concat(chunks),
  });
  const response = await handle(request);
  res.writeHead(response.status, Object.fromEntries(response.headers));
  // Pass streamed lines through as they arrive.
  if (response.body) for await (const chunk of response.body) res.write(chunk);
  res.end();
}).listen(port, () => {
  console.log(`Leo backend on http://127.0.0.1:${port}/api${process.env.LEO_MOCK === "1" ? " (mock mode)" : ""}`);
});
