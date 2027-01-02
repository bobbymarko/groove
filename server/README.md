# Groove server

Lets riders see each other in Groove. It only passes along names, what riders look like, positions, speed and cadence, so a small server is plenty.

## With Docker

Edit the settings in `compose.yaml`, then:

```bash
docker compose up -d --build
```

## Without Docker

Edit `server.cfg`, then try it:

```bash
./groove-server
```

To keep it running (systemd), from this folder:

```bash
sudo useradd --system groove
sudo cp -r . /opt/groove-server
sudo chown -R groove /opt/groove-server
sudo cp groove-server.service /etc/systemd/system/
sudo systemctl enable --now groove-server
```

## Let riders in

**On your own network:** riders enter this computer's IP address. With Docker, change the port line to `"8799:8799"` first.

**Over the internet, with a domain (best):** let the web server you already have handle HTTPS. Set `address="127.0.0.1"` in `server.cfg` (Docker already does this). Riders enter just the domain, such as `ride.example.com`.

Caddy:

```
ride.example.com {
	reverse_proxy 127.0.0.1:8799
}
```

nginx, inside a `server` block that already has a certificate:

```
location / {
	proxy_pass http://127.0.0.1:8799;
	proxy_http_version 1.1;
	proxy_set_header Upgrade $http_upgrade;
	proxy_set_header Connection "upgrade";
	proxy_read_timeout 120s;
}
```

If the domain has an IPv6 (AAAA) record, the web server must listen on IPv6 too (nginx: `listen [::]:443 ssl;`), or some riders can't connect.

**Over the internet, without a domain:** open port 8799 and riders enter `your-address:8799`. Names, positions and the password then travel unencrypted.

## Look after it

```bash
./groove-server list
./groove-server kick Sam
./groove-server ban Sam
./groove-server unban Sam
```

`list` shows each rider as `Sam #7`. When two riders share a name, kick or ban by the number: `./groove-server kick 7` (or `kick id 7`). Written as `#7` it needs quotes, `kick "#7"`, because the shell takes an unquoted `#` as the start of a comment. `unban` goes by name. If two banned riders share a name, `list` shows each with a few letters after it, `Sam (3fa9c1)`, and `unban 3fa9c1` lets only that one back in.

With Docker, put `docker exec groove-server` in front and leave out the `./`. With systemd, put `sudo -u groove /opt/groove-server/` in front.

You can only ban someone who is riding. A ban follows their copy of Groove, not their name, but a determined person can get round it. To be sure who gets in, set a password.

Settings can also come from the environment (`GROOVE_NAME`, `GROOVE_SCENE`, `GROOVE_TIME`, `GROOVE_PASSWORD`, `GROOVE_MAX`, `GROOVE_PORT`, `GROOVE_ADDRESS`) or the command line (`./groove-server scene=autumn`). Restart after a change.
