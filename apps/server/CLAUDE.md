Stickler Server (`specs/Stickler Server.md`). Run everything from this folder (apps/server).

- Node 24.7 or later and TypeScript, run straight from `src/` with Node's type stripping: there's no build step. So no syntax Node can't strip (no parameter properties, enums or namespaces); `npm run typecheck` catches it.
- `npm install`, then `npm test`: the documents → note reader against every app's documents in `../../format/fixtures/sync/`, and scripted clients against real servers on temporary data folders (`test/helpers.ts`). `npm run typecheck` too.
- Run it locally: `STICKLER_DATA=.data STICKLER_ALLOW_HTTP=true STICKLER_ADVERTISE=false PORT=8080 npm start`, then open the setup link it prints.
- The container: `docker build -t stickler-server:dev .`, then `docker run --rm -p 8080:8080 -v stickler-dev:/data -e STICKLER_ALLOW_HTTP=true stickler-server:dev`. Both architectures: `docker buildx build --platform linux/amd64,linux/arm64 .`
- Real clients: `spikes/automerge/simulate.sh` runs the container with up to five Swift and JVM clients editing one note at once (typing, formatting, offline, dropped connections, a restart, slow links) and checks every copy against the server's. Run it after changing `src/sync.ts`. It takes a few minutes.
- The protocol is in `../../format/SyncFormat.md` ("Protocol"): change it there in the same commit as the code.
- The server never writes notes. The only documents it makes are empty personal documents, written straight to storage. `automerge-repo` 2.5.6 emits no `document` event, so the server notices document changes through its storage adapter's saves (`SqliteStorage.onSave`).
