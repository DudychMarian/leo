import { deleteAccount, getAccount, signInForDevelopment, signInWithApple, signInWithInvite } from "./auth.js";
import { handleAdjust, handleAnalyze, handleEstimate, handleGroupFoods, handleTidy } from "./handler.js";
import { HttpError, route } from "./http.js";
import { getPhoto, putPhoto, sync } from "./sync.js";
import { barcodeRoute, searchFoodsRoute } from "./foods.js";
import { health } from "./health.js";

/** Every API route, for the local dev server. On Vercel each file in api/ calls these directly. */
export async function handle(request: Request): Promise<Response> {
  const path = new URL(request.url).pathname.replace(/\/+$/, "");
  const method = request.method;

  if (path === "/api/estimate") return handleEstimate(request);
  if (path === "/api/tidy") return handleTidy(request);
  if (path === "/api/adjust") return handleAdjust(request);
  if (path === "/api/analyze") return handleAnalyze(request);
  if (path === "/api/group-foods") return handleGroupFoods(request);
  return route(async () => {
    if (path === "/api/health" && method === "GET") return health(request);
    if (path === "/api/auth/apple" && method === "POST") return signInWithApple(request);
    if (path === "/api/auth/invite" && method === "POST") return signInWithInvite(request);
    if (path === "/api/auth/dev" && method === "POST") return signInForDevelopment();
    if (path === "/api/account" && method === "GET") return getAccount(request);
    if (path === "/api/account" && method === "DELETE") return deleteAccount(request);
    if (path === "/api/sync" && method === "POST") return sync(request);
    if (path === "/api/foods/search" && method === "GET") return searchFoodsRoute(request);
    const barcode = path.match(/^\/api\/foods\/barcode\/([^/]+)$/);
    if (barcode && method === "GET") return barcodeRoute(request, barcode[1]!);
    const photo = path.match(/^\/api\/photos\/([^/]+)$/);
    if (photo && method === "PUT") return putPhoto(request, photo[1]!);
    if (photo && method === "GET") return getPhoto(request, photo[1]!);
    throw new HttpError(404, "Not found.");
  });
}
