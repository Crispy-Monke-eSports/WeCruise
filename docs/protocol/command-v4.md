# WeCruise command protocol v4

Domination has one Core and equivalent Bridge clients in the trusted Minecraft network. Core alone authorizes changes, serializes requests, and controls hardware. Passenger and Audio only listen.

## Discovery and transport

All traffic uses CC:Tweaked Rednet. Core broadcasts status and presence; a Bridge sends an addressed request, and Core sends addressed receipts and acknowledgments to the sender. The Rednet topic and envelope stay `wecruise.lz01.fcs.2` and version 2 for discovery during update. The current body protocol is `commandVersion=4`; incompatible status cannot enable commands and incompatible commands cannot change flight state.

Clients discover a Core from its status with matching Rednet sender ID. The last known Core is only a hint, not proof of a link. Status carries `coreSession`, `sessionStartedUtc`, `statusUtc`, `statusSequence` and `orderRevision`. Clients reject old sessions, duplicate sequences and expired status and can reconnect to a replacement Core after the active link goes stale. Two live Core IDs indicate a configuration fault, not authority to choose between them.

Directly attached wireless and wired modems use the same Rednet code, including Pocket's back modem and Ender Modems. No raw channel or addressed broadcast copy remains: the repository history does not document a reproducible failure requiring either. Real mixed-modem and chunk-range behavior still needs a Minecraft check.

## Orders and outcomes

A request includes the Core session, client start UTC and increasing sequence, request ID, issued UTC, command, optional command data, and the order revision from observed status. Core fences each sender independently, including older requests after a Bridge restart. Requests not already admitted expire after 30 seconds; ordinary requests can expire while waiting. The replay window and response cache are bounded. The Bridge retries the same request every two seconds for at most 20 seconds. A missing terminal reply produces an unknown outcome, not a new order.

The 16 ordinary queue slots are shared. HÅLL has priority and does not require the observed order revision: Core immediately revokes the movement generation, rejects queued motion requests from all bridges, and persists the resulting hold state. Old order revisions become stale once handling completes. Core will not claim an interrupted flight approval as durable; the existing checkpoint transaction marker makes an interruption fail closed. Receipt means queued; only the terminal ACK identifies acceptance or rejection. ACK never means physical completion. A failed durable HOLD is reported as RAM-only; automatic recovery must not reuse stale authority.

- `plan`: creates a pending route without movement permission.
- `depart`: accepts the matching pending plan ID and revision. Any Bridge may send it.
- `plan_and_depart`: stages and durably approves one route without a predeparture wait or call. The same hardware and motion safety gates apply.
- `manual_override` with `data.direction` equal to `forward`, `reverse` or `off`: pauses navigation without revoking the approved route, requests full longitudinal thrust independently of horizontal radar limits, and on `off` revalidates the same mission from the current pose. Only Core accepts it with current session/revision and healthy pose/hardware; the mode is volatile, and HOLD, a fault, sensor recovery or restart terminates it. Status advertises `manualOverrideAvailable` and `manualOverride` (`forward` or `reverse`, absent when inactive). The ordinary hardware and altitude guards remain active. Link loss alone does not clear the mode.
- `hold`: revokes the current route and any place-search authority while retaining safe stabilization.
- `arrival.change_height` and `arrival.authorize_search`: require the current plan ID, plan revision and arrival decision ID. An accepted search may complete arrival within the existing limits without another confirmation.
- `test_flight`, `set_announcements` and `ping`: use the same Core request/reply path.

Core revalidates already approved flights automatically after restart. A pending or revoked plan cannot gain authority by restarting. There is no external resume command.

## One status payload

Bridge, Passenger and Audio consume the same status. Passenger reads the relevant canonical fields without changing the existing visual layout. Audio keys are an ordered list of occurrences for one flight; each occurrence is identified by its flight ID and index. The mute/restart state carries the last skipped index. Recorder streams and checkpoint persistence are independent of this broadcast.

Passenger may also play announcements, and multiple Audio computers can consume the same canonical status independently. Each playback client deduplicates occurrences locally and applies the same mute, cancellation and silent-recovery state. No additional network message or flight authority is introduced. Audio assets remain local; exact audio sample synchronization between computers is not guaranteed.

### Scheduled audio extension

Optional `announcementSchedule` is a sparse table indexed by ledger ordinal, with `name`, absolute `startUtc` and `endUtc` (milliseconds), and optional `music`/`voice` asset descriptors (`bytes`, Adler-32 `checksum`). Core schedules each occurrence once, at least 2 s ahead, with non-overlapping slots and a 500 ms guard; mute/recovery invalidates pending slots without replay. A missing schedule field indicates legacy immediate playback; an absent ordinal in a present schedule means no playback. Clients skip stale/late entries and mismatched manifest assets; the bundled metadata describes the five standard announcements and background music without including audio assets. An optional local manifest overrides those descriptors; unknown keys use a bounded default slot. Core never waits for a playback client.

`ack_fault` is a distinct, ordinary revision-fenced request. Core accepts it only when fresh pose and motor/burner/level-control health have recovered and the checkpoint is writable. It clears the latch to HOLD without restoring the route; HÅLL itself never acknowledges a fault, and new plans require acknowledgement first. A test flight may begin away from the fixed base; its initial leg is ordinary navigation to the test base and experiments begin only after verified arrival, under the same flight ID and authorization.
