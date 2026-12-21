# TheLifers Pack

**Free, open-source resources for SixM servers**, made for the *TheLifers Romania RP* server and
released for everyone. Every resource is plug-and-play: copy the folder, add the grants, restart.
Positions, colours and prices are set in each resource's `config.toml`, no code needed.

> ## 💼 Need something built for your server?
> **I offer SixM development services**: custom resources, UI design, jobs, housing, garages, economy
> and full server setups.
> **Contact me on Discord: `sergiu7.7`** (add me as a friend and send a message).

---

## Resources

| Resource | What it does | Docs |
| --- | --- | --- |
| [`thelifers.hud.free`](./thelifers.hud.free) | Ring-gauge HUD: health, armour, food, water, stamina, breath, arc speedometer and cash / bank wallet | [README](./thelifers.hud.free/README.md) |
| *more coming* | New resources are added regularly | |

⭐ Star or watch the repository to follow new releases.

## Quick install (any resource)

1. Download the repository (green **Code** button → **Download ZIP**) or clone it.
2. Copy the resource folder you want (for example `thelifers.hud.free`) into your server's
   `resources/` folder.
3. In `gameplay.toml`, add it to the start list and copy the grants from the resource's README:

```toml
[resources]
"start+" = ["thelifers.hud.free"]

[grants]
"thelifers.hud.free" = ["sessions.read", "vitals.read", "world.read", "vehicles.read", "characters.data",
                        "inventory.manage", "ui.methods", "ui.events", "commands.register", "timers", "economy.read"]
```

4. **Fully restart the server** and reconnect. New UI pages reach players only after a restart.
5. Tune `config.toml` inside the resource, then `resource restart <resource-id>`.

## Requirements

- A SixM server (developed and tested on 0.2.x).
- Some resources use `roleplay.core` (economy, items) and say so in their own README.

## Repository layout

```
thelifers-pack/
├── README.md
├── LICENSE
└── thelifers.hud.free/        one folder per resource
    ├── resource.toml          id, permissions, UI pages
    ├── config.toml            everything you can change
    ├── main.lua               server logic
    ├── test.lua               offline tests
    ├── ui/                    HTML / CSS / JS pages
    └── README.md              full documentation
```

Run a resource's tests with:

```
sixm-server --test-resource resources/<resource-id>
```

## Support and bugs

- Found a bug or want a feature? [Open an issue](../../issues).
- Quick questions or custom work: Discord **`sergiu7.7`**.
- When reporting, include your SixM server version, the resource id and the relevant lines from the
  server log.

## Contributing

Pull requests are welcome: keep each resource self-contained in its own folder, with a `config.toml`
for everything configurable, offline tests in `test.lua` and a README with the grants it needs.

## License

MIT, free to use, change and redistribute, also commercially. Please keep the credit.
Made by **sergiu7.7**.
