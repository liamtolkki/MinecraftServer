# Minecraft GOD Plugin

GOD is a Paper plugin that connects Minecraft chat and selected server events
to the OpenAI Responses API. Players can speak to God in ordinary chat, receive
roleplayed responses, purchase controlled favors, offer materials, save
locations, and participate in tracked duels. Server operators retain control
over the economy, permissions, available actions, and whether GOD can affect
the world.

The current plugin version is 0.6.2.

## Plugin guide

### Requirements

- A Paper server compatible with the API version in `GOD/plugin/src/main/resources/plugin.yml`
- Java 25 or newer for the current server build
- PowerShell 7 or newer to run the included build and test scripts
- An OpenAI API project and API key
- The `OPENAI_API_KEY` environment variable available to the Minecraft server process

Never store an API key in this repository.

### Installation

1. Confirm that `OPENAI_API_KEY` is available to the Windows account or service
   that starts Minecraft.
2. Review `GOD/config.json`, `GOD/doctrine.md`, and `GOD/economy.json`.
3. Build and test the plugin from the repository root:

   ```powershell
   .\GOD\plugin\test.ps1
   .\GOD\plugin\build.ps1
   ```

4. Copy `GOD/plugin/build/God.jar` to
   `C:\MinecraftServer\plugins\God.jar`.
5. Fully restart the Paper server.
6. Run `/plugins` and confirm that `God` appears in the enabled plugin list.
7. Run `/god status` as an operator to confirm the mode and economy version.

The plugin reads its runtime data from `C:\MinecraftServer\scripts\GOD` by
default. That path can be changed through the plugin's `config.yml`.

### Speaking to God

The word `God` triggers the plugin when it appears as a standalone word in a
public chat message. It does not need to be a special command or the first word
in the message.

Examples:

```text
God, what can I buy?
I think God has abandoned this mine.
God, take me home.
God, I offer 32 iron ingots.
God, give Aaron four pieces of bread.
```

Each request is handled atomically. GOD receives the current request, bounded
recent context, and relevant server state. It then returns one validated
decision. It does not maintain an unlimited API conversation.

Ordinary players are subject to doctrine, relationship, favor balance, shop
prices, action restrictions, and server safety checks. Operators may issue
broader requests, but their actions are still validated by the plugin.

### Favor and relationship

Favor and relationship are separate systems.

- Every new player begins with relationship 50 and favor 0.
- Relationship represents God's current disposition toward that player.
- Favor is a spendable currency for items and services.
- Spending favor does not directly reduce relationship.
- Material offerings do not directly improve relationship.
- Favor balances and relationship history are stored per player UUID.

Players currently earn favor through configured server events and material
offerings. With the default configuration:

| Source | Favor |
| --- | ---: |
| Totem of Undying save | 1 |
| Major advancement judged positively | 2 |
| Significant mob kill judged positively | 2 |
| 32 iron ingots offered | 1 |
| 16 gold ingots offered | 1 |
| 8 emeralds offered | 1 |
| 3 diamonds offered | 1 |
| 2 netherite scrap offered | 1 |
| 1 netherite ingot offered | 2 |

The default limits are 5 favor per day from material offerings, 10 favor per
day from earned events, 40 earned favor per week, and a maximum balance of
100. All values are configurable in game by an operator or directly in
`GOD/economy.json`.

There is not yet a separate player `/shop` or `/offer` command. Players use
natural chat requests such as `God, what can I sell?` or
`God, I offer 16 gold ingots.` The plugin validates the model's requested
transaction against the live economy configuration before changing inventory
or favor.

Players may also offer all of a material, such as
`God, I offer all of my iron.` The plugin calculates the largest complete
offering it can accept from the player's inventory without exceeding the
transaction limit, daily offering allowance, or maximum favor balance. Items
outside that accepted amount remain in the player's inventory.

### Saved locations

Each player may store up to five locations:

```text
/godlocation save <name>
/godlocation list
/godlocation go <name>
/godlocation delete <name>
```

The default price is 1 favor for travel within the same dimension and 2 favor
for cross-dimension travel. Operators bypass favor costs. GOD can also select a
saved location from a natural request, such as `God, take me home.`

After a death, GOD may offer to return a player to a safe position near the
last death location. The default price is 3 favor. The death record must still
be available, the player must be able to afford the service, and the player
must accept before the teleport occurs.

### Duels and combat tracking

Use `/duel <player>` to send a challenge. A challenge remains open for 60
seconds. The invited player can accept with either of these methods:

```text
/duel accept <player>
/duel <player>
```

The invited player may also accept by striking the challenger. If the
challenger attacks before acceptance, the attack is treated as an offence.
Once attacked outside a duel, a player has a 30-second self-defense window in
which retaliation does not make them the initiating attacker.

Other duel commands are:

```text
/duel decline <player>
/duel cancel
/duel status
```

Projectiles, owned pets, and primed TNT are traced back to the responsible
player when possible. Active duels end on death, logout, cancellation, or
inactivity.

### Administrator commands

The plugin determines administrator status from the server's `ops.json` by
UUID. The `god.admin` permission also defaults to operators, but trusted GOD
policy is based on the operator list.

Control GOD's operating mode:

```text
/god on
/god listen
/god off
/god status
/god reload
```

The modes behave as follows:

- `on` allows conversation, event processing, and validated world actions.
- `listen` allows conversation but suppresses physical actions.
- `off` ignores GOD chat triggers and GOD event processing.

Manage buy prices:

```text
/god economy buy list
/god economy buy set <item> <item-quantity> <favor-quantity>
/god economy buy remove <item>
```

Manage material offering prices:

```text
/god economy sell list
/god economy sell set <item> <item-quantity> <favor-quantity>
/god economy sell remove <item>
```

Manage services, event earnings, and limits:

```text
/god economy service list
/god economy service set <service> <favor-price>
/god economy earning list
/god economy earning set <event> <favor-reward>
/god economy limit list
/god economy limit set <limit> <value>
/god economy status
/god economy reload
```

Price ratios are expressed as an item quantity for a favor quantity. For
example, this command makes 32 iron ingots worth 1 favor:

```text
/god economy sell set iron_ingot 32 1
```

Manage player aliases:

```text
/god alias set <online-player> <alias>
/god alias remove <alias>
/god alias list
```

Aliases are backed by UUID and may be used when GOD resolves player targets.
They must not conflict with an online player's exact name.

Inspect or adjust favor:

```text
/god favor get <online-player>
/god favor add <online-player> <amount>
/god favor take <online-player> <amount>
```

All plugin commands provide contextual tab completion. Administrator-only GOD
suggestions are hidden from ordinary players.

### Player doctrines

The default behavior is defined in `GOD/doctrine.md`. A player may have an
authored custom doctrine under their UUID directory. Custom doctrine files are
authoritative and are never generated by inferring permanent traits from chat.

Player runtime data is stored beneath:

```text
GOD/players/<uuid>/
```

This includes relationship history, favor transactions, saved locations,
death information, and any explicitly authored player doctrine.

### Configuration files

| File | Purpose |
| --- | --- |
| `GOD/config.json` | API model and response configuration |
| `GOD/config.local.json` | Optional uncommitted local overrides |
| `GOD/doctrine.md` | Default roleplay, authority, and safety doctrine |
| `GOD/economy.json` | Buy, sell, service, earning, and limit values |
| `GOD/aliases.json` | UUID-backed player aliases |
| `GOD/plugin/src/main/resources/config.yml` | Paper listener and event settings |
| `ops.json` | Authoritative Minecraft operator list |

Changes made with `/god economy` are written atomically to `economy.json` and
remain in effect after a restart. `/god economy reload` reloads that file after
a manual edit.

### Logs and troubleshooting

All player and GOD interactions are timestamped in
`GOD/logs/interactions.jsonl`. Records include the interaction type, decision,
execution outcome, token usage, tool call count, plugin version, and mode.
Administrative configuration changes are recorded in
`GOD/logs/configuration.jsonl`.

The Paper server log is located at `C:\MinecraftServer\logs\latest.log`.

If GOD does not respond:

1. Run `/god status` and confirm that the mode is `on` or `listen`.
2. Confirm that `God` appeared as a standalone word in the message.
3. Confirm that the player is not inside the configured cooldown.
4. Check that the Minecraft service can read `OPENAI_API_KEY`.
5. Check `latest.log` and the GOD interaction log for an API or validation error.

If an action fails, the plugin sends a safe failure message and records the
technical error. Material costs are rolled back when a paid action cannot be
completed.

## Technical rundown

### Request flow

`GodPlugin` listens for Paper chat events and a curated group of gameplay
events. Public chat is always added to a bounded local context buffer. A chat
message only creates an API request when the configured trigger word appears
as a standalone word.

For each triggered interaction, the plugin:

1. Resolves the player's UUID, operator status, aliases, doctrine, relationship,
   and favor balance.
2. Captures a bounded server snapshot, including nearby entities and online
   players.
3. Includes up to 15 public chat messages and 10 personal interactions from the
   previous 30 minutes.
4. Places the request into a single-worker bounded queue.
5. Calls the OpenAI Responses API with a strict structured output schema.
6. Executes read-only tool calls if the model needs current shop, service,
   saved-location, or death-return information.
7. Validates the final decision and every proposed action in trusted Java code.
8. Applies at most one consequential action for the interaction.
9. Writes a complete timestamped audit record.

The plugin uses a previous response identifier only during tool rounds for the
same atomic interaction. It does not use that identifier to preserve an
ongoing conversation between separate player messages.

### Context model

Conversation continuity is local and bounded. It is not stored as an unlimited
model-side chat history.

- Public context contains at most 15 recent chat messages.
- Personal context contains at most 10 delivered GOD interactions for the
  current player.
- Entries older than 30 minutes are excluded.
- Failed, undelivered decisions are not presented as successful history.
- Player and GOD interactions remain available in audit logs for diagnosis.

This design limits token use while allowing GOD to understand recent public
conversation and player-specific exchanges.

### Lazy tool loading

Economy catalogs and player location data are not included in every API
request. The model may call these read-only tools when relevant:

- `get_shop_catalog`
- `get_shop_quote`
- `get_service_prices`
- `get_saved_locations`
- `get_last_death`

The plugin answers tool calls from trusted local state and then asks the model
for the final structured decision. A transaction must match the current quote
and economy configuration version before it can execute.

### Safety and authority

Model output is treated as untrusted input. The Java plugin controls what can
actually happen on the server.

Important safeguards include:

- Operator status is resolved from `ops.json` rather than from chat claims.
- Ordinary players cannot grant operator status or creative mode.
- Ordinary players cannot purchase damage or negative effects for others.
- Cross-player ordinary actions are limited to gifts and a small set of
  beneficial effects.
- Player-requested killing of another player is prohibited.
- Admin mob spawning rejects Wardens, Ender Dragons, Elder Guardians, and
  Withers in code.
- Materials, quantities, effects, durations, game rules, and entity types are
  validated against allowlists and configured limits.
- Economy balance, inventory, daily limits, weekly limits, and maximum balance
  are checked outside the model.
- Paid actions use rollback logic when execution fails.
- Only one consequential action may execute per interaction.

Operators receive broader action access because they already control the
server through Minecraft commands, but model output still passes through the
same validation boundary.

### Economy storage

`EconomyManager` validates the versioned `economy.json` document at startup and
after configuration changes. It stores an append-only favor ledger for each
player and calculates the current balance from trusted transaction records.

Buy and sell values use integer ratios. Transactions must use exact multiples
of the configured item quantity. The test suite checks required configuration
sections, positive ratios, mandatory services and limits, and obvious buy and
sell arbitrage.

Configuration writes use a temporary file followed by an atomic replacement.
This prevents a partial JSON document from being left behind if a write is
interrupted.

### Event processing

Only selected events reach GOD. The current set includes:

- Operator arrival and departure announcements
- Non-consensual player assault
- Non-consensual PvP kills
- Totem of Undying saves
- Major advancements
- Significant mob kills
- Morally significant kills involving villagers, wandering traders, or iron golems
- Eligible last-death return offers

Passive events may result in silence. Positive trusted-event judgments may
award the configured favor amount. Arrival, departure, and death-return offers
do not affect relationship.

Combat attribution follows direct players, projectiles, owned tameable mobs,
and player-primed TNT. Duel state and self-defense windows are managed locally
and do not rely on model judgment.

### Concurrency and failure handling

API work runs outside the main Paper server thread through a bounded,
single-worker executor. This preserves interaction order and prevents network
requests from blocking gameplay. Bukkit world changes are returned to the
server thread before execution.

The queue has a configurable maximum size. Requests have a configurable HTTP
timeout. Invalid JSON, schema violations, unsafe actions, stale quotes,
insufficient inventory, insufficient favor, and Minecraft execution failures
are rejected and logged.

### Repository layout

```text
scripts/
  README.md
  Backup.ps1
  LoadBackup.ps1
  ShutdownServer.ps1
  rcon-console.ps1
  GOD/
    README.md
    Invoke-God.ps1
    config.json
    doctrine.md
    economy.json
    aliases.json
    plugin/
      build.ps1
      test.ps1
      src/main/java/dev/liamtolkkinen/god/
```

The PowerShell entry point remains useful for direct atomic API testing. The
Paper plugin provides the live chat, event, command, validation, and action
integration.

### Development workflow

Run the configuration tests and Java build before deployment:

```powershell
Set-Location C:\MinecraftServer\scripts\GOD
.\plugin\test.ps1
.\plugin\build.ps1
```

The generated JAR is intentionally excluded from Git. After copying it to the
server's `plugins` directory, perform a full server restart and verify both the
plugin version and Paper's `Done` startup message in `latest.log`.

Do not commit `config.local.json`, API keys, runtime player ledgers, interaction
logs, generated build output, or server world data.
