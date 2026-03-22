# Timbre

Voice Performance Rights Registry on the Stacks blockchain. Timbre provides an on-chain system for voice actors to register their identity, manage AI voice-clone consent, license recorded performances, distribute royalties, and resolve ownership disputes — purpose-built for the synthetic media era.

---

## Table of Contents

- [Overview](#overview)
- [Features](#features)
- [Architecture](#architecture)
  - [Constants](#constants)
  - [Data Structures](#data-structures)
- [Contract Functions](#contract-functions)
  - [Admin Functions](#admin-functions)
  - [Voice Actor Profile Management](#voice-actor-profile-management)
  - [Recording Registry](#recording-registry)
  - [AI Voice Clone Consent](#ai-voice-clone-consent)
  - [Royalty Splits](#royalty-splits)
  - [Licensing and Payments](#licensing-and-payments)
  - [Dispute Resolution](#dispute-resolution)
  - [Read-Only Queries](#read-only-queries)
- [Error Reference](#error-reference)
- [Payment Flow](#payment-flow)
- [Installation](#installation)
- [Testing](#testing)
- [Deployment](#deployment)
- [Security Considerations](#security-considerations)

---

## Overview

Timbre is a Clarity smart contract deployed on the Stacks blockchain. It serves as a decentralized registry and licensing platform for voice actors and audio content owners. As AI voice synthesis becomes ubiquitous, Timbre provides the infrastructure for:

- Establishing verifiable on-chain voice identity
- Granting and revoking informed consent for AI voice cloning
- Registering recordings with provenance and ownership metadata
- Issuing and enforcing usage licenses with automatic on-chain royalty distribution
- Splitting royalties among collaborators and managers
- Filing and resolving ownership disputes through platform moderation

All royalty payments are settled in STX (micro-STX) at the time a license is issued, with no off-chain intermediary required.

---

## Features

**Voice Actor Identity**
- Register a unique voice profile with a SHA-256 canonical voice fingerprint
- Set royalty rates, consent ceilings, and public bio information
- Platform administrators can verify identity and suspend or reinstate accounts

**AI Voice Clone Consent**
- Granular, per-requester consent grants with expiry support
- Four consent tiers: none, training-only, commercial, and full
- Consent can be revoked at any time; revocation is recorded on-chain with a block timestamp
- AI-generated recordings referencing a source voice actor require active commercial-level consent on record at registration time

**Recording Registry**
- Register audio recordings with content hash, metadata URI, genre tag, and duration
- Flag recordings as AI-generated and link them to a consenting source voice actor
- Transfer recording ownership for work-for-hire and rights assignment scenarios
- Set and update floor prices per recording

**Licensing and On-Chain Royalties**
- Issue personal, commercial, exclusive, or perpetual licenses against any registered recording
- License payment is automatically split: 2.5% platform fee to treasury, royalty percentage to voice actor, remainder to recording owner
- Licenses can be made transferable or sub-licensable at issuance
- Recording owners and admins can revoke licenses; licensees can transfer transferable licenses

**Royalty Splits**
- Voice actors can designate co-recipients (managers, co-performers, agents) with per-recipient basis point shares
- Total allocated splits are tracked and cannot exceed 10,000 basis points

**Dispute Resolution**
- Any user can file a dispute against another principal, optionally referencing a specific recording or voice profile
- Platform moderators resolve disputes with an upheld or rejected decision and a resolution note

**Platform Administration**
- Contract owner can pause and unpause all write operations
- Moderators can be added and removed by the contract owner
- Platform treasury address is updatable by the contract owner

---

## Architecture

### Constants

| Constant | Value | Description |
|---|---|---|
| `PLATFORM-FEE-BPS` | `250` | Platform fee in basis points (2.5%) |
| `MAX-ROYALTY-BPS` | `9500` | Maximum royalty rate a voice actor may set (95%) |
| `BPS-DENOMINATOR` | `10000` | Denominator for all basis point calculations |
| `STATUS-ACTIVE` | `1` | Voice profile is active |
| `STATUS-SUSPENDED` | `2` | Voice profile is suspended by admin |
| `STATUS-DELETED` | `3` | Voice profile is deleted |
| `CONSENT-NONE` | `0` | No consent granted |
| `CONSENT-TRAINING-ONLY` | `1` | Consent for AI training use only |
| `CONSENT-COMMERCIAL` | `2` | Consent for commercial AI voice use |
| `CONSENT-FULL` | `3` | Full unrestricted consent |
| `LICENSE-PERSONAL` | `1` | Personal use license |
| `LICENSE-COMMERCIAL` | `2` | Commercial use license |
| `LICENSE-EXCLUSIVE` | `3` | Exclusive use license |
| `LICENSE-PERPETUAL` | `4` | Perpetual use license |
| `DISPUTE-OPEN` | `1` | Dispute is pending review |
| `DISPUTE-RESOLVED` | `2` | Dispute was upheld and resolved |
| `DISPUTE-REJECTED` | `3` | Dispute was rejected |

### Data Structures

**voice-profiles** — Keyed by `voice-id`. Stores the voice actor's owner principal, display name, bio, voice hash, royalty rate, consent level, status, registration block, cumulative earnings, and verification flag.

**recordings** — Keyed by `recording-id`. Stores title, description, content hash, metadata URI, duration, genre tag, AI-generation flag, optional source voice ID, transferability, floor price, registration block, and current owner principal.

**clone-consents** — Keyed by `(voice-id, requester)`. Stores consent level, grant block, optional expiry block, allowed uses description, and revocation status.

**licenses** — Keyed by `license-id`. Stores the linked recording and voice IDs, licensee principal, license type, grant and expiry blocks, price paid, royalty paid, usage scope, active status, and transferability flags.

**royalty-splits** — Keyed by `(voice-id, recipient)`. Stores the co-recipient's share in basis points, a label, active status, and the block it was added.

**disputes** — Keyed by `dispute-id`. Stores complainant, respondent, optional recording and voice references, reason, status, filing block, and resolution data.

**moderators** — Keyed by `moderator` principal. Stores active status and the block the moderator was added.

---

## Contract Functions

### Admin Functions

---

#### `set-paused`

```clarity
(define-public (set-paused (paused bool)))
```

**Parameters**
- `paused` — `true` to pause all write operations contract-wide; `false` to unpause.

**Purpose**
Enables the contract owner to halt all state-changing operations in an emergency. All public write functions check the paused flag and return `ERR-PAUSED` when set. Only callable by the contract owner.

---

#### `set-platform-treasury`

```clarity
(define-public (set-platform-treasury (new-treasury principal)))
```

**Parameters**
- `new-treasury` — The principal that will receive the 2.5% platform fee on all license issuances.

**Purpose**
Updates the treasury address that receives platform fees. Only callable by the contract owner.

---

#### `add-moderator`

```clarity
(define-public (add-moderator (moderator principal)))
```

**Parameters**
- `moderator` — Principal to grant moderation rights.

**Purpose**
Grants a principal the ability to verify voice actors, suspend or reinstate profiles, and resolve disputes. The contract owner cannot add themselves. Only callable by the contract owner.

---

#### `remove-moderator`

```clarity
(define-public (remove-moderator (moderator principal)))
```

**Parameters**
- `moderator` — Principal whose moderation rights should be revoked.

**Purpose**
Marks a moderator as inactive. Their past actions remain on-chain but they lose all moderation capabilities. Only callable by the contract owner.

---

#### `verify-voice-actor`

```clarity
(define-public (verify-voice-actor (voice-id uint)))
```

**Parameters**
- `voice-id` — The numeric ID of the voice profile to verify.

**Purpose**
Sets the `verified` flag on a voice profile to `true`, indicating the platform has confirmed the actor's real-world identity. Callable by the contract owner or any active moderator. The verified flag is automatically cleared when a voice actor updates their voice hash.

---

#### `suspend-voice-actor`

```clarity
(define-public (suspend-voice-actor (voice-id uint)))
```

**Parameters**
- `voice-id` — The numeric ID of the voice profile to suspend.

**Purpose**
Sets the profile status to `STATUS-SUSPENDED`. Suspended voice actors cannot update their profiles, and their recordings cannot be licensed until the account is reinstated. Callable by the contract owner or any active moderator.

---

#### `reinstate-voice-actor`

```clarity
(define-public (reinstate-voice-actor (voice-id uint)))
```

**Parameters**
- `voice-id` — The numeric ID of the suspended profile to reinstate.

**Purpose**
Restores a suspended voice profile to `STATUS-ACTIVE`. Callable by the contract owner or any active moderator.

---

### Voice Actor Profile Management

---

#### `register-voice-actor`

```clarity
(define-public (register-voice-actor
  (display-name  (string-ascii 64))
  (bio           (string-ascii 256))
  (voice-hash    (buff 32))
  (royalty-bps   uint)
  (consent-level uint)))
```

**Parameters**
- `display-name` — Public name for the voice actor. Must be at least one character.
- `bio` — Short biography or description (up to 256 ASCII characters).
- `voice-hash` — 32-byte SHA-256 fingerprint of the canonical voice sample, used as a tamper-evident identity anchor.
- `royalty-bps` — Royalty rate in basis points charged when recordings are licensed. Maximum 9,500 (95%).
- `consent-level` — The actor's ceiling consent level for AI use. Must be one of the `CONSENT-*` constants (0–3).

**Purpose**
Creates a new voice profile for the calling principal. Each principal may only hold one voice profile. The profile is assigned the next available `voice-id` and starts unverified. The contract must not be paused.

---

#### `update-voice-profile`

```clarity
(define-public (update-voice-profile
  (display-name  (string-ascii 64))
  (bio           (string-ascii 256))
  (royalty-bps   uint)
  (consent-level uint)))
```

**Parameters**
- `display-name` — Updated public display name.
- `bio` — Updated biography.
- `royalty-bps` — Updated royalty rate in basis points (max 9,500).
- `consent-level` — Updated consent ceiling (0–3).

**Purpose**
Allows a voice actor to update their profile metadata and royalty or consent settings. The caller must be the profile owner and the profile must not be suspended. The voice hash is not changed by this function.

---

#### `update-voice-hash`

```clarity
(define-public (update-voice-hash (new-hash (buff 32))))
```

**Parameters**
- `new-hash` — The new 32-byte SHA-256 fingerprint of the updated canonical voice sample.

**Purpose**
Replaces the canonical voice fingerprint on the caller's profile. Because the voice identity anchor has changed, the `verified` flag is automatically reset to `false` and re-verification by a platform administrator is required.

---

### Recording Registry

---

#### `register-recording`

```clarity
(define-public (register-recording
  (title           (string-ascii 128))
  (description     (string-ascii 512))
  (content-hash    (buff 32))
  (metadata-uri    (string-ascii 256))
  (duration-secs   uint)
  (genre-tag       (string-ascii 32))
  (is-ai-generated bool)
  (source-voice-id (optional uint))
  (is-transferable bool)
  (floor-price     uint)))
```

**Parameters**
- `title` — Recording title. Must be at least one character.
- `description` — Description of the recording (up to 512 ASCII characters).
- `content-hash` — 32-byte SHA-256 hash of the audio file for integrity verification.
- `metadata-uri` — URI pointing to off-chain metadata (IPFS, Arweave, etc.).
- `duration-secs` — Duration of the recording in seconds. Must be greater than zero.
- `genre-tag` — Genre or category tag (up to 32 ASCII characters).
- `is-ai-generated` — `true` if this recording was produced using AI voice synthesis.
- `source-voice-id` — Optional ID of the human voice actor whose voice was used as the AI source. If provided, valid commercial-level consent from that actor to the caller must exist on-chain.
- `is-transferable` — Whether recording ownership can be transferred to another principal.
- `floor-price` — Minimum license price in micro-STX. Set to `0` for free licensing.

**Purpose**
Registers a new recording under the caller's voice profile. The caller must have an active (non-suspended) voice profile. If the recording is AI-generated with a named source voice, consent is validated at registration time — the consent must exist, not be revoked, and be at least `CONSENT-COMMERCIAL` level.

---

#### `update-recording-floor-price`

```clarity
(define-public (update-recording-floor-price (recording-id uint) (new-floor uint)))
```

**Parameters**
- `recording-id` — The ID of the recording to update.
- `new-floor` — The new minimum license price in micro-STX.

**Purpose**
Allows the recording owner to adjust the floor price for future license issuances. Does not affect already-issued licenses.

---

#### `update-recording-metadata`

```clarity
(define-public (update-recording-metadata (recording-id uint) (metadata-uri (string-ascii 256))))
```

**Parameters**
- `recording-id` — The ID of the recording to update.
- `metadata-uri` — The new off-chain metadata URI.

**Purpose**
Allows the recording owner to point to updated off-chain metadata without changing the content hash or other on-chain fields.

---

#### `transfer-recording`

```clarity
(define-public (transfer-recording (recording-id uint) (new-owner principal)))
```

**Parameters**
- `recording-id` — The ID of the recording to transfer.
- `new-owner` — The principal that will become the new recording owner.

**Purpose**
Transfers recording ownership to another principal, enabling work-for-hire and rights assignment scenarios. The recording must have been registered with `is-transferable` set to `true`. The caller must be the current owner and cannot transfer to themselves.

---

### AI Voice Clone Consent

---

#### `grant-clone-consent`

```clarity
(define-public (grant-clone-consent
  (requester     principal)
  (consent-level uint)
  (expires-at    (optional uint))
  (allowed-uses  (string-ascii 256))))
```

**Parameters**
- `requester` — The principal being granted consent (e.g. an AI studio or developer).
- `consent-level` — The level of consent granted. Must be between `CONSENT-TRAINING-ONLY` (1) and `CONSENT-FULL` (3) and cannot exceed the voice actor's own profile consent ceiling.
- `expires-at` — Optional block height at which consent automatically expires. Pass `none` for indefinite consent.
- `allowed-uses` — A human-readable description of the permitted uses (up to 256 ASCII characters).

**Purpose**
Records explicit, on-chain consent from a voice actor for a specific requester to clone or train on their voice. Consent is scoped per requester and can be overwritten by calling this function again with different parameters. Voice actors cannot grant consent that exceeds their own profile-level consent ceiling.

---

#### `revoke-clone-consent`

```clarity
(define-public (revoke-clone-consent (requester principal)))
```

**Parameters**
- `requester` — The principal whose consent should be revoked.

**Purpose**
Marks an existing consent grant as revoked and records the revocation block height. Revoked consent immediately invalidates any new recordings that would reference this consent, though previously registered recordings and issued licenses are not retroactively affected.

---

### Royalty Splits

---

#### `add-royalty-split`

```clarity
(define-public (add-royalty-split
  (recipient principal)
  (share-bps uint)
  (label     (string-ascii 64))))
```

**Parameters**
- `recipient` — The principal to receive a share of royalties. Cannot be the calling voice actor.
- `share-bps` — The share of the voice actor's royalties to forward, in basis points.
- `label` — A label identifying the recipient's role (e.g. "manager", "co-performer").

**Purpose**
Designates a co-recipient for a portion of the voice actor's royalty earnings. The sum of all active split allocations for a voice ID cannot exceed 10,000 basis points. Note that royalty splits are recorded on-chain as intent but actual distribution logic at license issuance time routes the full royalty amount to the voice actor's owner principal — off-chain or follow-on contracts are expected to handle downstream split distribution using this data.

---

#### `remove-royalty-split`

```clarity
(define-public (remove-royalty-split (recipient principal)))
```

**Parameters**
- `recipient` — The principal whose split should be removed.

**Purpose**
Marks a royalty split entry as inactive and subtracts its basis points from the voice actor's total split allocation, freeing capacity for future splits.

---

### Licensing and Payments

---

#### `issue-license`

```clarity
(define-public (issue-license
  (recording-id   uint)
  (license-type   uint)
  (expires-at     (optional uint))
  (usage-scope    (string-ascii 256))
  (transferable   bool)
  (sub-licensable bool)))
```

**Parameters**
- `recording-id` — The ID of the recording to license.
- `license-type` — One of `LICENSE-PERSONAL` (1), `LICENSE-COMMERCIAL` (2), `LICENSE-EXCLUSIVE` (3), or `LICENSE-PERPETUAL` (4).
- `expires-at` — Optional block height at which the license expires. Pass `none` for a perpetual term.
- `usage-scope` — Human-readable description of the permitted usage (up to 256 ASCII characters).
- `transferable` — Whether the licensee may later transfer this license to another principal.
- `sub-licensable` — Whether the licensee may sub-license this recording.

**Purpose**
Issues a new license to the calling principal for a registered recording and executes on-chain royalty distribution. The caller must not be the recording owner. The associated voice profile must be active.

If the recording floor price is greater than zero, three STX transfers are executed atomically:

1. Platform fee (2.5% of floor price) is sent to the platform treasury.
2. Royalty amount (voice actor's `royalty-bps` applied to the net amount after platform fee) is sent to the voice actor's owner principal.
3. Remaining amount is sent to the recording owner.

The voice actor's `total-earnings` counter is updated, and the platform-wide `total-royalties-paid` and `total-licenses-issued` counters are incremented.

---

#### `revoke-license`

```clarity
(define-public (revoke-license (license-id uint)))
```

**Parameters**
- `license-id` — The ID of the license to revoke.

**Purpose**
Marks a license as inactive. Can be called by the recording owner or any platform administrator. No refund is issued on revocation. The licensee's holdings entry is also marked inactive.

---

#### `transfer-license`

```clarity
(define-public (transfer-license (license-id uint) (new-licensee principal)))
```

**Parameters**
- `license-id` — The ID of the license to transfer.
- `new-licensee` — The principal that will become the new licensee.

**Purpose**
Transfers an active, transferable license to another principal. The caller must be the current licensee and cannot transfer to themselves. The license must be active and have been issued with `transferable` set to `true`.

---

### Dispute Resolution

---

#### `file-dispute`

```clarity
(define-public (file-dispute
  (respondent   principal)
  (recording-id (optional uint))
  (voice-id     (optional uint))
  (reason       (string-ascii 512))))
```

**Parameters**
- `respondent` — The principal the dispute is filed against.
- `recording-id` — Optional recording ID that is the subject of the dispute.
- `voice-id` — Optional voice profile ID that is the subject of the dispute.
- `reason` — Description of the dispute. Must be at least one character.

**Purpose**
Files a new dispute on-chain and assigns it an ID with `DISPUTE-OPEN` status. The caller cannot file a dispute against themselves. Both `recording-id` and `voice-id` are optional — a dispute may reference either, both, or neither.

---

#### `resolve-dispute`

```clarity
(define-public (resolve-dispute
  (dispute-id      uint)
  (resolution-note (string-ascii 256))
  (uphold          bool)))
```

**Parameters**
- `dispute-id` — The ID of the open dispute to resolve.
- `resolution-note` — A brief note explaining the resolution decision (up to 256 ASCII characters).
- `uphold` — `true` to uphold the complainant's claim (`DISPUTE-RESOLVED`); `false` to reject it (`DISPUTE-REJECTED`).

**Purpose**
Closes an open dispute and records the outcome. Only callable by the contract owner or active moderators. A dispute can only be resolved once — attempting to resolve an already-closed dispute returns `ERR-ALREADY-CLAIMED`.

---

### Read-Only Queries

---

#### `get-voice-profile`

```clarity
(define-read-only (get-voice-profile (voice-id uint)))
```

Returns the full voice profile map entry for the given `voice-id`, or `none` if not found.

---

#### `get-voice-id-for-principal`

```clarity
(define-read-only (get-voice-id-for-principal (addr principal)))
```

Returns the `voice-id` associated with the given principal, or `none` if the principal has no registered profile.

---

#### `get-recording`

```clarity
(define-read-only (get-recording (recording-id uint)))
```

Returns the full recording map entry for the given `recording-id`, or `none` if not found.

---

#### `get-license`

```clarity
(define-read-only (get-license (license-id uint)))
```

Returns the full license map entry for the given `license-id`, or `none` if not found.

---

#### `get-clone-consent`

```clarity
(define-read-only (get-clone-consent (voice-id uint) (requester principal)))
```

Returns the clone consent record for the given voice and requester pair, or `none` if no consent has been granted.

---

#### `get-royalty-split`

```clarity
(define-read-only (get-royalty-split (voice-id uint) (recipient principal)))
```

Returns the royalty split record for the given voice and recipient pair, or `none` if none exists.

---

#### `get-voice-split-total`

```clarity
(define-read-only (get-voice-split-total (voice-id uint)))
```

Returns the total basis points currently allocated across all active royalty splits for the given voice ID. Returns `0` if none are configured.

---

#### `get-dispute`

```clarity
(define-read-only (get-dispute (dispute-id uint)))
```

Returns the full dispute map entry for the given `dispute-id`, or `none` if not found.

---

#### `get-recording-license-count`

```clarity
(define-read-only (get-recording-license-count (recording-id uint)))
```

Returns the total number of licenses ever issued for the given recording.

---

#### `has-active-license`

```clarity
(define-read-only (has-active-license (licensee principal) (license-id uint)))
```

Returns `true` if the given principal currently holds an active entry for the given license ID in the holdings map. This does not account for expiry — use `is-license-valid` for full validity checking.

---

#### `is-license-valid`

```clarity
(define-read-only (is-license-valid (license-id uint)))
```

Returns `true` if the license exists, is marked active, and has not passed its expiry block height. Returns `false` in all other cases including if the license does not exist.

---

#### `check-consent-valid`

```clarity
(define-read-only (check-consent-valid (voice-id uint) (requester principal)))
```

Returns `true` if a consent grant exists for the given voice and requester, has not been revoked, and has not passed its expiry block (if one was set).

---

#### `get-platform-stats`

```clarity
(define-read-only (get-platform-stats))
```

Returns a tuple with the following platform-wide statistics:

| Field | Description |
|---|---|
| `total-voice-actors` | Total number of registered voice profiles |
| `total-recordings` | Total number of registered recordings |
| `total-licenses` | Total number of licenses ever issued |
| `total-royalties` | Cumulative royalties paid in micro-STX |
| `platform-fee-bps` | Current platform fee in basis points |
| `contract-paused` | Whether the contract is currently paused |

---

#### `estimate-license-cost`

```clarity
(define-read-only (estimate-license-cost (recording-id uint)))
```

**Parameters**
- `recording-id` — The ID of the recording to estimate.

Returns a tuple breaking down the cost of licensing the given recording at its current floor price:

| Field | Description |
|---|---|
| `total-cost` | Full floor price in micro-STX |
| `platform-fee` | Amount going to platform treasury |
| `royalty` | Amount going to the voice actor |
| `owner-share` | Amount going to the recording owner |

Returns `ERR-NOT-FOUND` if the recording or its associated voice profile does not exist.

---

#### `get-consent-level-label`

```clarity
(define-read-only (get-consent-level-label (level uint)))
```

Returns a human-readable string for a consent level constant: `"none"`, `"training-only"`, `"commercial"`, `"full"`, or `"unknown"`.

---

#### `get-license-type-label`

```clarity
(define-read-only (get-license-type-label (ltype uint)))
```

Returns a human-readable string for a license type constant: `"personal"`, `"commercial"`, `"exclusive"`, `"perpetual"`, or `"unknown"`.

---

## Error Reference

| Code | Constant | Description |
|---|---|---|
| `u100` | `ERR-NOT-AUTHORIZED` | Caller does not have permission for the operation |
| `u101` | `ERR-NOT-FOUND` | The requested resource does not exist |
| `u102` | `ERR-ALREADY-EXISTS` | A resource for this principal or ID already exists |
| `u103` | `ERR-INVALID-PARAMS` | One or more parameters failed validation |
| `u104` | `ERR-CONSENT-REQUIRED` | A valid consent record is required but absent |
| `u105` | `ERR-CONSENT-REVOKED` | The referenced consent has been revoked |
| `u106` | `ERR-LICENSE-EXPIRED` | The license is inactive or has expired |
| `u107` | `ERR-INSUFFICIENT-ROYALTY` | Royalty amount does not meet the minimum requirement |
| `u108` | `ERR-TRANSFER-LOCKED` | The resource is not marked as transferable |
| `u109` | `ERR-ALREADY-CLAIMED` | The operation has already been performed (e.g. dispute resolved) |
| `u110` | `ERR-DISPUTE-OPEN` | A dispute is currently open on the referenced resource |
| `u111` | `ERR-INVALID-RATING` | A rating value is out of range |
| `u112` | `ERR-SELF-OPERATION` | Caller attempted an operation against themselves |
| `u113` | `ERR-PAUSED` | The contract is paused and not accepting write operations |
| `u114` | `ERR-ZERO-AMOUNT` | An amount of zero was provided where a positive value is required |

---

## Payment Flow

When `issue-license` is called on a recording with a floor price greater than zero, payments flow as follows:

```
Licensee pays: floor_price micro-STX

  floor_price
      |
      +---> platform_fee = floor_price * 250 / 10000       --> platform treasury
      |
      +---> net = floor_price - platform_fee
              |
              +---> royalty = net * royalty_bps / 10000     --> voice actor owner
              |
              +---> owner_share = net - royalty              --> recording owner
```

All three transfers are executed atomically within the same transaction. If any transfer fails, the entire transaction is reverted and no license is issued.

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2.0 or later
- [Node.js](https://nodejs.org/) v18 or later (for Clarinet JS SDK tests)
- A Stacks wallet with STX for deployment (mainnet or testnet)

### Clone and Initialize

```bash
git clone https://github.com/your-org/timbre
cd timbre
```

### Set Up Clarinet Project

If starting from scratch, initialize a Clarinet project and place the contract file:

```bash
clarinet new timbre
cd timbre
```

Copy the contract source to `contracts/timbre.clar`.

Register the contract in `Clarinet.toml`:

```toml
[contracts.timbre]
path = "contracts/timbre.clar"
clarity_version = 2
epoch = "2.5"
```

### Verify the Project

```bash
clarinet check
```

This runs the Clarity syntax checker and type checker against all contracts in the project. All checks should pass with no errors before proceeding.

---

## Testing

### Run the Console

```bash
clarinet console
```

Use the interactive console to manually call contract functions against a simulated chain:

```clarity
;; Register a voice actor
(contract-call? .timbre register-voice-actor
  "Aria Voss"
  "Voiceover artist and audiobook narrator"
  0x000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f
  u1000
  u2
)

;; Check platform stats
(contract-call? .timbre get-platform-stats)

;; Estimate license cost for recording ID 1
(contract-call? .timbre estimate-license-cost u1)
```

### Run Automated Tests

Place test files in the `tests/` directory. Using the Clarinet SDK with Vitest:

```bash
npm install
npm test
```

A minimal test suite should cover:

- Voice actor registration and duplicate registration rejection
- Profile update and voice hash update with verification flag reset
- Recording registration with and without AI source voice consent
- Consent grant, expiry validation, and revocation
- License issuance with correct STX transfer amounts
- License transfer and revocation
- Royalty split addition and removal
- Dispute filing and resolution
- Admin pause and unpause behavior
- All error paths returning the correct error codes

---

## Deployment

### Testnet Deployment

Configure your testnet account in `settings/Testnet.toml`:

```toml
[network]
name = "testnet"

[accounts.deployer]
mnemonic = "your testnet mnemonic here"
```

Deploy using the Clarinet CLI:

```bash
clarinet deployments generate --testnet
clarinet deployments apply --testnet
```

The deployment plan will be generated at `deployments/testnet.plan.yaml`. Review it before applying to confirm the contract name and deployer address.

Alternatively, deploy directly using the Stacks CLI:

```bash
stx deploy_contract timbre contracts/timbre.clar 2000 0 --testnet
```

### Mainnet Deployment

```bash
clarinet deployments generate --mainnet
clarinet deployments apply --mainnet
```

Confirm the deployment transaction on the Stacks Explorer at `https://explorer.hiro.so`.

### Post-Deployment Checklist

1. Confirm the contract is deployed and the `CONTRACT-OWNER` is set to the intended deployer address.
2. Verify `get-platform-stats` returns expected initial values (all zeros, unpaused).
3. Call `set-platform-treasury` to point platform fees to the correct treasury principal if it differs from the deployer.
4. Add moderators with `add-moderator` for each platform administrator principal.
5. Register a test voice profile and issue a test license on testnet to validate the full payment flow before mainnet launch.

---

## Security Considerations

**Contract Owner Key** — The `CONTRACT-OWNER` constant is bound at deploy time to `tx-sender`. This address controls pausing, treasury, moderator management, and all admin overrides. Secure this key with a hardware wallet or multi-sig arrangement before mainnet deployment.

**Consent Validation at Registration** — Consent is checked at recording registration time, not at license issuance time. If a voice actor revokes consent after an AI-generated recording has already been registered, the recording and its licenses are not automatically invalidated. Rights holders should use the dispute mechanism to address post-registration consent changes.

**No Royalty Split Distribution** — The `royalty-splits` map records intended splits on-chain but `issue-license` routes royalties entirely to the voice actor's owner principal. Any downstream split distribution must be handled by the receiving principal or a separate contract that reads the split data.

**Floor Price is Minimum, Not Maximum** — The `floor-price` field sets the minimum license cost. The current implementation does not support above-floor variable pricing; all licenses are issued at exactly the floor price.

**Block Height Expiry** — License and consent expiry is measured in Stacks block heights, not wall-clock time. Ensure expiry values account for expected block production rates (~10 minutes per block on mainnet) when setting expiry parameters.

**Integer Arithmetic** — All fee and royalty calculations use integer division and may result in rounding down by up to 1 micro-STX per transaction. This is by design and the rounding difference accrues to the recording owner's share.