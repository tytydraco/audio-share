# Audio Share relay

Hosts and listeners both connect *out* to the relay, so nobody who broadcasts
or listens ever forwards a port. Only this server has to be reachable.

```
host app ──upload──►  relay (live.tytydraco.xyz)  ◄──listen── phones, browsers, VLC
          outgoing                                  outgoing
```

- One broadcast at a time. The host publishes with `POST /publish/opus` and
  `/publish/mp3`, and keeps the relay until they stop; any other host is
  refused meanwhile.
- Listeners open `https://live.tytydraco.xyz/` in a browser, or type
  `live.tytydraco.xyz` into the app. The page stays up between broadcasts and
  starts playing when a host goes live.
- Bandwidth: each listener uses about 86 MB per hour (Opus 192 kbps); browser
  listeners on MP3 about 144 MB per hour. Each host uploads about 230 MB per hour.

## Setup on a Linux server (Docker)

1. Clone this repository on the server and install Docker.
2. Make the server reachable, using **one** of these:
   - **Open ports 80 and 443.** On your router, forward TCP 80 and 443 to the
     server. At your domain's DNS provider, add an `A` record for `live`
     pointing at your public IP (`curl -4 ifconfig.me`). If your home IP
     changes, use your DNS provider's dynamic DNS or a cron job to update it.
     This won't work if your ISP uses carrier-grade NAT (your router's WAN IP
     differs from `ifconfig.me`).
   - **No open ports: Cloudflare Tunnel.** Move the domain's DNS to Cloudflare
     (the GitHub Pages site keeps working), run `cloudflared tunnel` on the
     server, and route `live.tytydraco.xyz` to `http://localhost:8080`. Skip
     Caddy in that case: run only the `relay` service and publish its port
     with `ports: ["127.0.0.1:8080:8080"]`.
3. Start it:

   ```sh
   cd relay
   docker compose up -d
   ```

   Caddy fetches an HTTPS certificate for `live.tytydraco.xyz` on first start.
   Use another domain with `RELAY_DOMAIN=relay.example.com docker compose up -d`.

4. Check it: `curl https://live.tytydraco.xyz/status` answers `{"listeners":0}`.

## Without Docker

Build the relay and run it at boot with systemd:

```sh
cd relay
dart pub get
dart compile exe bin/relay.dart -o audio-share-relay
sudo install -m 755 audio-share-relay /usr/local/bin/
sudo cp systemd/audio-share-relay.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now audio-share-relay
journalctl -u audio-share-relay -f    # logs
```

It listens on port 8080; change `PORT` in the unit file to use another.
To update later, rebuild, reinstall the binary and run
`sudo systemctl restart audio-share-relay`.

Put an HTTPS reverse proxy in front of it. With Caddy (`sudo apt install caddy`),
`/etc/caddy/Caddyfile` is just:

```
live.tytydraco.xyz {
	reverse_proxy localhost:8080 {
		flush_interval -1
	}
}
```

Any other proxy works too. It must stream responses without
buffering (Caddy: `flush_interval -1`; nginx: `proxy_buffering off;` and
`proxy_request_buffering off;`).

## Tests

```sh
dart test   # needs ffmpeg on PATH
```
