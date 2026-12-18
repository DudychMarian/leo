import { barcodeRoute } from "../../../src/foods.js";
import { route } from "../../../src/http.js";

// GET /api/foods/barcode/:code
export const GET = (request: Request) =>
  route(() => barcodeRoute(request, new URL(request.url).pathname.split("/").pop() ?? ""));
