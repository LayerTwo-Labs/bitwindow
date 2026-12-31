# BitWindow web UI

A static site that Vite builds. drivechaind serves it with `--web-dir`. The page calls two daemons with Connect:

- drivechaind, on its listen address (default `localhost:30400`). It serves the page too.
- bitwindowd, on its listen address (default `localhost:30301`). It serves Coin News and the overview data.

## Build

```sh
npm ci
npm run gen
npm run build   # writes out/
```

## Run the web UI on a server

1. Start drivechaind with the web UI and the bitwindowd address that the browser can reach:

   ```sh
   drivechaind --web-dir /path/to/out --bitwindowd-url http://localhost:30301
   ```

   The page reads this address from `/webui-config.json`. The page CSP lets the page connect to it.
2. Start bitwindowd. With no `--owner-pid`, it uses the drivechaind that runs.
3. Make the two ports reachable from your computer. Use one of these:
   - An SSH tunnel: `ssh -L 30400:localhost:30400 -L 30301:localhost:30301 server`. Open `http://localhost:30400`.
   - Tailscale serve: serve each port on its own HTTPS port, such as `tailscale serve --bg --https=443 http://localhost:30400` and `tailscale serve --bg --https=8443 http://localhost:30301`. Then start drivechaind with `--allowed-host box.tailnet.ts.net --bitwindowd-url https://box.tailnet.ts.net:8443`, and start bitwindowd with `--allowed-host box.tailnet.ts.net`.

Both daemons refuse a request with a `Host` that is not loopback or an `--allowed-host` name. bitwindowd gives CORS only to the drivechaind origin and to the `--allowed-host` names.

## Sign in

drivechaind writes a token to `.auth.cookie` in the BitWindow data directory, and prints the path when it starts. Paste the token on the sign-in page.

The page trades the token for one web session on drivechaind and one on bitwindowd. It keeps only the two session tokens, in the session storage of the tab. Sign out ends both sessions. When one daemon ends its session, the page ends the other one too.

A web session cannot read keys or spend coins without the wallet password. Set a wallet password in BitWindow first. Five wrong passwords end the session.
