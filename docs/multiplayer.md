# Multiplayer plan

Like Minecraft: one official server, and a small one anyone can run themselves. Social riding, not racing: the server believes what each rider's app says.

1. **Ride together** (R52, built): riders on one server see each other in shared scenery.
2. **Host your own**: a Linux and Docker download with a server name, password, rider limit, kick and ban.
3. **Group rides**: a shared start time, and "stay together" for different fitness levels.
4. **Public server list**: servers can choose to be listed. The only central piece; joining by address works without it.

Riders' own characters (PR #15) replace the plain riders when ready.

## Decisions

- Scenery rides only for now. A course is made from one rider's workout, FTP and weight, so sharing one means sending it to everyone.
- Shared: name, character, position, speed, cadence. Never heart rate, power, weight or imported routes (a route can show where someone lives).
- No chat until there is moderation.

## Run a server

```bash
tools/server.sh scene=summer
```

Options: `scene=` (a ScenePreset id), `port=8799`, `max=50`, `bots=3` (test riders). It needs this repository and Godot until step 2.

- **Same computer:** join `localhost`.
- **Same network:** join the server computer's IP address.
- **Over the internet:** put it behind the web server that already does HTTPS, which passes WebSocket connections to port 8799; riders join the plain domain name. Without HTTPS, join `address:8799`; names and positions then travel unencrypted.
