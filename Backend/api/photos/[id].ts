import { route } from "../../src/http.js";
import { getPhoto, putPhoto } from "../../src/sync.js";

const entryID = (request: Request) => new URL(request.url).pathname.split("/").pop() ?? "";

// GET and PUT /api/photos/:entryId
export const GET = (request: Request) => route(() => getPhoto(request, entryID(request)));
export const PUT = (request: Request) => route(() => putPhoto(request, entryID(request)));
