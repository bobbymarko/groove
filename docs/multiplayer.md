# Multiplayer plan

Like Minecraft: one official server, and a small one anyone can run themselves. Social riding, not racing: the server believes what each rider's app says.

1. **Ride together** (R52, built): riders on one server see each other in shared scenery. Home's Together tab (R53) keeps the servers and shows who is on them.
2. **Host your own** (built): a small Linux download, with or without Docker, with a server name, password, rider limit, kick and ban.
3. **Group rides**: a shared start time, and "stay together" for different fitness levels.
4. **Public server list**: servers can choose to be listed. The only central piece; joining by address works without it.

Riders' own characters (PR #15) replace the plain riders when ready.

## Decisions

- Scenery rides only for now. A course is made from one rider's workout, FTP and weight, so sharing one means sending it to everyone.
- Shared: name, character, position, speed, cadence. Never heart rate, power, weight or imported routes (a route can show where someone lives).
- No chat until there is moderation.

## Run a server

To host one, use the download: `tools/build-server.sh` makes `build/groove-server-<version>-linux-<arch>.tar.gz`, and [server/README.md](../server/README.md) inside it explains setup. To test from the repository, with riders to follow:

```bash
tools/server.sh bots=3 pace=3
```
