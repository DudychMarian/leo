import { searchFoodsRoute } from "../../src/foods.js";
import { route } from "../../src/http.js";

// GET /api/foods/search?q=
export const GET = (request: Request) => route(() => searchFoodsRoute(request));
