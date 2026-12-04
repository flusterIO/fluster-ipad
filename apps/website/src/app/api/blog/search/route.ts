import { createSearchRoute } from "@conundrum/ts/server";
import { CDRM_DATABASE } from "#/features/cdrm/cdrm_data";

// `node:sqlite` needs the Node.js runtime.
export const runtime = "nodejs";

/** `GET /api/blog/search?q=…&subject=…&topic=…&tag=…&limit=…&offset=…` */
export const { GET } = createSearchRoute({ database: CDRM_DATABASE });
