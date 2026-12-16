# Radio relay

Hosts and listeners both connect *out* to the relay, so nobody who broadcasts
or listens ever forwards a port. Only this server has to be reachable.

```
Radio Host ──upload──►  relay (ssh.tytydraco.xyz:8080)  ◄──listen── phones, browsers, VLC
          outgoing                                  outgoing
```

- One broadcast at a time. The host publishes with `POST /publish/opus` and
  `/publish/mp3`, and keeps the relay until they stop; any other host is
  refused meanwhile.
- The host sends the song it's playing with `POST /publish/song`
  (`{"title": ..., "artist": ...}`); it's part of `/status`.
- Listeners type `ssh.tytydraco.xyz:8080` into Radio Client, or open
  `http://ssh.tytydraco.xyz:8080/` in a browser. The page stays up between
  broadcasts and starts playing when a host goes live.
- Bandwidth: each listener uses about 86 MB per hour (Opus 192 kbps); browser
  listeners that fall back to MP3 about 144 MB per hour. The host uploads about 230 MB per hour.

## Setup on a Linux server

1. On your router, forward TCP port 8080 to the server, and point a DNS
   record at your public IP (a `CNAME` to an existing name for the server
   works). If your home IP changes, use dynamic DNS.
2. Build the relay and run it at boot with systemd:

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

   Or with Docker: `docker compose up -d` in this folder.

3. Check it: `curl http://ssh.tytydraco.xyz:8080/status` answers
   `{"count":0,"listeners":[]}`.

The relay listens on port 8080; change `PORT` in the unit file (or the
`ports` line in `compose.yaml`) to use another. To update, pull, rebuild,
reinstall the binary and run `sudo systemctl restart audio-share-relay`.

## Tests

```sh
dart test   # needs ffmpeg on PATH
```
