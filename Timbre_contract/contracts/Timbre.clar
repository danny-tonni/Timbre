;; Timbre - Voice Performance Rights Registry
;; Voice actor recordings, AI voice-clone consent, and audio content ownership
;; for the synthetic era.

;; ============================================================
;; CONSTANTS
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)

(define-constant ERR-NOT-AUTHORIZED          (err u100))
(define-constant ERR-NOT-FOUND               (err u101))
(define-constant ERR-ALREADY-EXISTS          (err u102))
(define-constant ERR-INVALID-PARAMS          (err u103))
(define-constant ERR-CONSENT-REQUIRED        (err u104))
(define-constant ERR-CONSENT-REVOKED         (err u105))
(define-constant ERR-LICENSE-EXPIRED         (err u106))
(define-constant ERR-INSUFFICIENT-ROYALTY    (err u107))
(define-constant ERR-TRANSFER-LOCKED         (err u108))
(define-constant ERR-ALREADY-CLAIMED         (err u109))
(define-constant ERR-DISPUTE-OPEN            (err u110))
(define-constant ERR-INVALID-RATING          (err u111))
(define-constant ERR-SELF-OPERATION          (err u112))
(define-constant ERR-PAUSED                  (err u113))
(define-constant ERR-ZERO-AMOUNT             (err u114))

;; Voice profile status codes
(define-constant STATUS-ACTIVE    u1)
(define-constant STATUS-SUSPENDED u2)
(define-constant STATUS-DELETED   u3)

;; Consent types
(define-constant CONSENT-NONE          u0)
(define-constant CONSENT-TRAINING-ONLY u1)
(define-constant CONSENT-COMMERCIAL    u2)
(define-constant CONSENT-FULL          u3)

;; License types
(define-constant LICENSE-PERSONAL      u1)
(define-constant LICENSE-COMMERCIAL    u2)
(define-constant LICENSE-EXCLUSIVE     u3)
(define-constant LICENSE-PERPETUAL     u4)

;; Dispute status
(define-constant DISPUTE-OPEN     u1)
(define-constant DISPUTE-RESOLVED u2)
(define-constant DISPUTE-REJECTED u3)

;; Fee basis points (100 = 1%)
(define-constant PLATFORM-FEE-BPS u250)   ;; 2.5%
(define-constant BPS-DENOMINATOR  u10000)

;; Maximum royalty BPS a voice actor can set (95%)
(define-constant MAX-ROYALTY-BPS u9500)

;; ============================================================
;; DATA VARS
;; ============================================================

(define-data-var next-voice-id     uint u1)
(define-data-var next-recording-id uint u1)
(define-data-var next-license-id   uint u1)
(define-data-var next-dispute-id   uint u1)
(define-data-var contract-paused   bool false)
(define-data-var platform-treasury principal CONTRACT-OWNER)
(define-data-var total-royalties-paid  uint u0)
(define-data-var total-licenses-issued uint u0)

;; ============================================================
;; DATA MAPS
;; ============================================================

;; ----- Voice Actor Profiles -----
(define-map voice-profiles
  { voice-id: uint }
  {
    owner:           principal,
    display-name:    (string-ascii 64),
    bio:             (string-ascii 256),
    voice-hash:      (buff 32),       ;; SHA-256 fingerprint of canonical voice sample
    royalty-bps:     uint,            ;; basis points charged for clone/sync licensing
    consent-level:   uint,            ;; CONSENT-* constant
    status:          uint,            ;; STATUS-* constant
    registered-at:   uint,            ;; stacks-block-height at registration
    updated-at:      uint,
    total-earnings:  uint,            ;; cumulative royalties in micro-STX
    verified:        bool             ;; platform-verified identity flag
  }
)

;; Reverse lookup: principal -> voice-id
(define-map principal-to-voice-id
  { owner: principal }
  { voice-id: uint }
)

;; ----- Recording Registry -----
(define-map recordings
  { recording-id: uint }
  {
    voice-id:        uint,
    title:           (string-ascii 128),
    description:     (string-ascii 512),
    content-hash:    (buff 32),       ;; SHA-256 of the audio file
    metadata-uri:    (string-ascii 256),
    duration-secs:   uint,
    genre-tag:       (string-ascii 32),
    is-ai-generated: bool,
    source-voice-id: (optional uint), ;; if AI-generated, the consenting source voice actor
    is-transferable: bool,
    floor-price:     uint,            ;; minimum license price in micro-STX
    registered-at:   uint,
    owner:           principal        ;; may differ from voice actor (e.g. work-for-hire)
  }
)

;; ----- AI Voice Clone Consent Ledger -----
;; Records explicit consent from a voice actor for a specific requester
(define-map clone-consents
  { voice-id: uint, requester: principal }
  {
    consent-level:  uint,
    granted-at:     uint,
    expires-at:     (optional uint),  ;; none = indefinite
    allowed-uses:   (string-ascii 256),
    revoked:        bool,
    revoked-at:     (optional uint)
  }
)

;; ----- Licenses -----
(define-map licenses
  { license-id: uint }
  {
    recording-id:    uint,
    voice-id:        uint,
    licensee:        principal,
    license-type:    uint,            ;; LICENSE-* constant
    granted-at:      uint,
    expires-at:      (optional uint),
    price-paid:      uint,            ;; micro-STX
    royalty-paid:    uint,
    usage-scope:     (string-ascii 256),
    is-active:       bool,
    transferable:    bool,
    sub-licensable:  bool
  }
)

;; Recording license counter
(define-map recording-license-count
  { recording-id: uint }
  { count: uint }
)

;; Licensee holdings: licensee -> license-id -> active flag
(define-map licensee-holdings
  { licensee: principal, license-id: uint }
  { active: bool }
)

;; ----- Royalty Splits -----
;; Allows a voice actor to designate royalty co-recipients (e.g. manager, co-performers)
(define-map royalty-splits
  { voice-id: uint, recipient: principal }
  {
    share-bps:  uint,
    label:      (string-ascii 64),
    active:     bool,
    added-at:   uint
  }
)

(define-map voice-split-total
  { voice-id: uint }
  { total-bps: uint }
)

;; ----- Disputes -----
(define-map disputes
  { dispute-id: uint }
  {
    complainant:     principal,
    respondent:      principal,
    recording-id:    (optional uint),
    voice-id:        (optional uint),
    reason:          (string-ascii 512),
    status:          uint,
    filed-at:        uint,
    resolved-at:     (optional uint),
    resolution-note: (optional (string-ascii 256))
  }
)

;; ----- Platform Moderators -----
(define-map moderators
  { moderator: principal }
  { active: bool, added-at: uint }
)

;; ============================================================
;; PRIVATE HELPERS
;; ============================================================

(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (is-moderator (addr principal))
  (default-to false (get active (map-get? moderators { moderator: addr })))
)

(define-private (is-authorized-admin)
  (or (is-contract-owner) (is-moderator tx-sender))
)

(define-private (contract-active)
  (not (var-get contract-paused))
)

(define-private (get-voice-id-of (addr principal))
  (get voice-id (map-get? principal-to-voice-id { owner: addr }))
)

(define-private (voice-exists (voice-id uint))
  (is-some (map-get? voice-profiles { voice-id: voice-id }))
)

(define-private (recording-exists (recording-id uint))
  (is-some (map-get? recordings { recording-id: recording-id }))
)

;; Calculate platform fee from an amount
(define-private (calc-platform-fee (amount uint))
  (/ (* amount PLATFORM-FEE-BPS) BPS-DENOMINATOR)
)

;; Calculate royalty amount from net amount and royalty basis points
(define-private (calc-royalty (amount uint) (royalty-bps uint))
  (/ (* amount royalty-bps) BPS-DENOMINATOR)
)

;; ============================================================
;; ADMIN FUNCTIONS
;; ============================================================

(define-public (set-paused (paused bool))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (var-set contract-paused paused)
    (ok paused)
  )
)

(define-public (set-platform-treasury (new-treasury principal))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (var-set platform-treasury new-treasury)
    (ok new-treasury)
  )
)

(define-public (add-moderator (moderator principal))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (not (is-eq moderator tx-sender)) ERR-SELF-OPERATION)
    (map-set moderators
      { moderator: moderator }
      { active: true, added-at: stacks-block-height }
    )
    (ok true)
  )
)

(define-public (remove-moderator (moderator principal))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (map-set moderators
      { moderator: moderator }
      { active: false, added-at: stacks-block-height }
    )
    (ok true)
  )
)

(define-public (verify-voice-actor (voice-id uint))
  (let (
    (profile (unwrap! (map-get? voice-profiles { voice-id: voice-id }) ERR-NOT-FOUND))
  )
    (asserts! (is-authorized-admin) ERR-NOT-AUTHORIZED)
    (map-set voice-profiles
      { voice-id: voice-id }
      (merge profile { verified: true, updated-at: stacks-block-height })
    )
    (ok true)
  )
)

(define-public (suspend-voice-actor (voice-id uint))
  (let (
    (profile (unwrap! (map-get? voice-profiles { voice-id: voice-id }) ERR-NOT-FOUND))
  )
    (asserts! (is-authorized-admin) ERR-NOT-AUTHORIZED)
    (map-set voice-profiles
      { voice-id: voice-id }
      (merge profile { status: STATUS-SUSPENDED, updated-at: stacks-block-height })
    )
    (ok true)
  )
)

(define-public (reinstate-voice-actor (voice-id uint))
  (let (
    (profile (unwrap! (map-get? voice-profiles { voice-id: voice-id }) ERR-NOT-FOUND))
  )
    (asserts! (is-authorized-admin) ERR-NOT-AUTHORIZED)
    (map-set voice-profiles
      { voice-id: voice-id }
      (merge profile { status: STATUS-ACTIVE, updated-at: stacks-block-height })
    )
    (ok true)
  )
)

;; ============================================================
;; VOICE ACTOR PROFILE MANAGEMENT
;; ============================================================

(define-public (register-voice-actor
    (display-name  (string-ascii 64))
    (bio           (string-ascii 256))
    (voice-hash    (buff 32))
    (royalty-bps   uint)
    (consent-level uint)
  )
  (let (
    (new-id (var-get next-voice-id))
  )
    (asserts! (contract-active) ERR-PAUSED)
    (asserts! (is-none (get-voice-id-of tx-sender)) ERR-ALREADY-EXISTS)
    (asserts! (> (len display-name) u0) ERR-INVALID-PARAMS)
    (asserts! (<= royalty-bps MAX-ROYALTY-BPS) ERR-INVALID-PARAMS)
    (asserts! (<= consent-level CONSENT-FULL) ERR-INVALID-PARAMS)

    (map-set voice-profiles
      { voice-id: new-id }
      {
        owner:          tx-sender,
        display-name:   display-name,
        bio:            bio,
        voice-hash:     voice-hash,
        royalty-bps:    royalty-bps,
        consent-level:  consent-level,
        status:         STATUS-ACTIVE,
        registered-at:  stacks-block-height,
        updated-at:     stacks-block-height,
        total-earnings: u0,
        verified:       false
      }
    )
    (map-set principal-to-voice-id { owner: tx-sender } { voice-id: new-id })
    (var-set next-voice-id (+ new-id u1))
    (ok new-id)
  )
)

(define-public (update-voice-profile
    (display-name  (string-ascii 64))
    (bio           (string-ascii 256))
    (royalty-bps   uint)
    (consent-level uint)
  )
  (let (
    (vid     (unwrap! (get-voice-id-of tx-sender) ERR-NOT-FOUND))
    (profile (unwrap! (map-get? voice-profiles { voice-id: vid }) ERR-NOT-FOUND))
  )
    (asserts! (contract-active) ERR-PAUSED)
    (asserts! (is-eq (get owner profile) tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (not (is-eq (get status profile) STATUS-SUSPENDED)) ERR-NOT-AUTHORIZED)
    (asserts! (<= royalty-bps MAX-ROYALTY-BPS) ERR-INVALID-PARAMS)
    (asserts! (<= consent-level CONSENT-FULL) ERR-INVALID-PARAMS)

    (map-set voice-profiles
      { voice-id: vid }
      (merge profile {
        display-name:  display-name,
        bio:           bio,
        royalty-bps:   royalty-bps,
        consent-level: consent-level,
        updated-at:    stacks-block-height
      })
    )
    (ok vid)
  )
)

;; Update canonical voice hash (re-triggers verification requirement)
(define-public (update-voice-hash (new-hash (buff 32)))
  (let (
    (vid     (unwrap! (get-voice-id-of tx-sender) ERR-NOT-FOUND))
    (profile (unwrap! (map-get? voice-profiles { voice-id: vid }) ERR-NOT-FOUND))
  )
    (asserts! (contract-active) ERR-PAUSED)
    (asserts! (is-eq (get owner profile) tx-sender) ERR-NOT-AUTHORIZED)
    (map-set voice-profiles
      { voice-id: vid }
      (merge profile {
        voice-hash: new-hash,
        verified:   false,        ;; re-verification required after hash change
        updated-at: stacks-block-height
      })
    )
    (ok true)
  )
)

;; ============================================================
;; RECORDING REGISTRY
;; ============================================================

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
    (floor-price     uint)
  )
  (let (
    (new-id  (var-get next-recording-id))
    (vid     (unwrap! (get-voice-id-of tx-sender) ERR-NOT-FOUND))
    (profile (unwrap! (map-get? voice-profiles { voice-id: vid }) ERR-NOT-FOUND))
  )
    (asserts! (contract-active) ERR-PAUSED)
    (asserts! (is-eq (get status profile) STATUS-ACTIVE) ERR-NOT-AUTHORIZED)
    (asserts! (> (len title) u0) ERR-INVALID-PARAMS)
    (asserts! (> duration-secs u0) ERR-INVALID-PARAMS)

    ;; If AI-generated with a named source voice, verify consent is on record
    (match source-voice-id
      src-vid
        (let ((consent (map-get? clone-consents { voice-id: src-vid, requester: tx-sender })))
          (asserts!
            (and
              (is-some consent)
              (not (get revoked (unwrap-panic consent)))
              (>= (get consent-level (unwrap-panic consent)) CONSENT-COMMERCIAL)
            )
            ERR-CONSENT-REQUIRED
          )
        )
      true
    )

    (map-set recordings
      { recording-id: new-id }
      {
        voice-id:        vid,
        title:           title,
        description:     description,
        content-hash:    content-hash,
        metadata-uri:    metadata-uri,
        duration-secs:   duration-secs,
        genre-tag:       genre-tag,
        is-ai-generated: is-ai-generated,
        source-voice-id: source-voice-id,
        is-transferable: is-transferable,
        floor-price:     floor-price,
        registered-at:   stacks-block-height,
        owner:           tx-sender
      }
    )
    (map-set recording-license-count { recording-id: new-id } { count: u0 })
    (var-set next-recording-id (+ new-id u1))
    (ok new-id)
  )
)

(define-public (update-recording-floor-price (recording-id uint) (new-floor uint))
  (let (
    (rec (unwrap! (map-get? recordings { recording-id: recording-id }) ERR-NOT-FOUND))
  )
    (asserts! (contract-active) ERR-PAUSED)
    (asserts! (is-eq (get owner rec) tx-sender) ERR-NOT-AUTHORIZED)
    (map-set recordings
      { recording-id: recording-id }
      (merge rec { floor-price: new-floor })
    )
    (ok true)
  )
)

(define-public (update-recording-metadata
    (recording-id uint)
    (metadata-uri (string-ascii 256))
  )
  (let (
    (rec (unwrap! (map-get? recordings { recording-id: recording-id }) ERR-NOT-FOUND))
  )
    (asserts! (contract-active) ERR-PAUSED)
    (asserts! (is-eq (get owner rec) tx-sender) ERR-NOT-AUTHORIZED)
    (map-set recordings
      { recording-id: recording-id }
      (merge rec { metadata-uri: metadata-uri })
    )
    (ok true)
  )
)

;; Transfer recording ownership (work-for-hire / assignment)
(define-public (transfer-recording (recording-id uint) (new-owner principal))
  (let (
    (rec (unwrap! (map-get? recordings { recording-id: recording-id }) ERR-NOT-FOUND))
  )
    (asserts! (contract-active) ERR-PAUSED)
    (asserts! (is-eq (get owner rec) tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (get is-transferable rec) ERR-TRANSFER-LOCKED)
    (asserts! (not (is-eq new-owner tx-sender)) ERR-SELF-OPERATION)
    (map-set recordings
      { recording-id: recording-id }
      (merge rec { owner: new-owner })
    )
    (ok true)
  )
)

;; ============================================================
;; AI VOICE CLONE CONSENT
;; ============================================================

;; Grant consent to a requester to clone or train on this voice
(define-public (grant-clone-consent
    (requester     principal)
    (consent-level uint)
    (expires-at    (optional uint))
    (allowed-uses  (string-ascii 256))
  )
  (let (
    (vid     (unwrap! (get-voice-id-of tx-sender) ERR-NOT-FOUND))
    (profile (unwrap! (map-get? voice-profiles { voice-id: vid }) ERR-NOT-FOUND))
  )
    (asserts! (contract-active) ERR-PAUSED)
    (asserts! (is-eq (get owner profile) tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (not (is-eq requester tx-sender)) ERR-SELF-OPERATION)
    (asserts! (> consent-level CONSENT-NONE) ERR-INVALID-PARAMS)
    (asserts! (<= consent-level CONSENT-FULL) ERR-INVALID-PARAMS)
    ;; Granted consent level cannot exceed the actor's own profile consent ceiling
    (asserts! (<= consent-level (get consent-level profile)) ERR-NOT-AUTHORIZED)

    (map-set clone-consents
      { voice-id: vid, requester: requester }
      {
        consent-level: consent-level,
        granted-at:    stacks-block-height,
        expires-at:    expires-at,
        allowed-uses:  allowed-uses,
        revoked:       false,
        revoked-at:    none
      }
    )
    (ok vid)
  )
)

;; Revoke previously granted clone consent
(define-public (revoke-clone-consent (requester principal))
  (let (
    (vid     (unwrap! (get-voice-id-of tx-sender) ERR-NOT-FOUND))
    (consent (unwrap! (map-get? clone-consents { voice-id: vid, requester: requester }) ERR-NOT-FOUND))
  )
    (asserts! (contract-active) ERR-PAUSED)
    (map-set clone-consents
      { voice-id: vid, requester: requester }
      (merge consent {
        revoked:    true,
        revoked-at: (some stacks-block-height)
      })
    )
    (ok true)
  )
)

;; Read-only check: is consent currently active and unexpired?
(define-read-only (check-consent-valid (voice-id uint) (requester principal))
  (match (map-get? clone-consents { voice-id: voice-id, requester: requester })
    consent
      (if (get revoked consent)
        false
        (match (get expires-at consent)
          exp (< stacks-block-height exp)
          true
        )
      )
    false
  )
)

;; ============================================================
;; ROYALTY SPLITS
;; ============================================================

;; Add a royalty co-recipient for a voice actor's earnings
(define-public (add-royalty-split
    (recipient principal)
    (share-bps uint)
    (label     (string-ascii 64))
  )
  (let (
    (vid           (unwrap! (get-voice-id-of tx-sender) ERR-NOT-FOUND))
    (current-total (default-to u0 (get total-bps (map-get? voice-split-total { voice-id: vid }))))
    (new-total     (+ current-total share-bps))
  )
    (asserts! (contract-active) ERR-PAUSED)
    (asserts! (not (is-eq recipient tx-sender)) ERR-SELF-OPERATION)
    (asserts! (> share-bps u0) ERR-INVALID-PARAMS)
    (asserts! (<= new-total BPS-DENOMINATOR) ERR-INVALID-PARAMS)

    (map-set royalty-splits
      { voice-id: vid, recipient: recipient }
      {
        share-bps: share-bps,
        label:     label,
        active:    true,
        added-at:  stacks-block-height
      }
    )
    (map-set voice-split-total { voice-id: vid } { total-bps: new-total })
    (ok true)
  )
)

;; Remove a royalty split (marks inactive and reduces total)
(define-public (remove-royalty-split (recipient principal))
  (let (
    (vid           (unwrap! (get-voice-id-of tx-sender) ERR-NOT-FOUND))
    (split         (unwrap! (map-get? royalty-splits { voice-id: vid, recipient: recipient }) ERR-NOT-FOUND))
    (current-total (default-to u0 (get total-bps (map-get? voice-split-total { voice-id: vid }))))
  )
    (asserts! (contract-active) ERR-PAUSED)
    (map-set royalty-splits
      { voice-id: vid, recipient: recipient }
      (merge split { active: false })
    )
    (map-set voice-split-total
      { voice-id: vid }
      { total-bps: (- current-total (get share-bps split)) }
    )
    (ok true)
  )
)

;; ============================================================
;; LICENSING AND PAYMENTS
;; ============================================================

;; Issue a license for a recording and distribute royalties on-chain.
;; Payment flow: licensee pays floor-price STX ->
;;   2.5% platform fee -> treasury
;;   royalty-bps% of remainder -> voice actor
;;   remainder -> recording owner
(define-public (issue-license
    (recording-id   uint)
    (license-type   uint)
    (expires-at     (optional uint))
    (usage-scope    (string-ascii 256))
    (transferable   bool)
    (sub-licensable bool)
  )
  (let (
    (new-lid     (var-get next-license-id))
    (rec         (unwrap! (map-get? recordings { recording-id: recording-id }) ERR-NOT-FOUND))
    (voice-id    (get voice-id rec))
    (profile     (unwrap! (map-get? voice-profiles { voice-id: voice-id }) ERR-NOT-FOUND))
    (floor       (get floor-price rec))
    (royalty-bps (get royalty-bps profile))
    (pfee        (calc-platform-fee floor))
    (net         (- floor pfee))
    (royalty-amt (calc-royalty net royalty-bps))
    (owner-amt   (- net royalty-amt))
    (treasury    (var-get platform-treasury))
    (rec-owner   (get owner rec))
    (voice-owner (get owner profile))
  )
    (asserts! (contract-active) ERR-PAUSED)
    (asserts! (recording-exists recording-id) ERR-NOT-FOUND)
    (asserts! (is-eq (get status profile) STATUS-ACTIVE) ERR-NOT-AUTHORIZED)
    (asserts! (not (is-eq tx-sender rec-owner)) ERR-SELF-OPERATION)
    (asserts! (and (>= license-type LICENSE-PERSONAL) (<= license-type LICENSE-PERPETUAL)) ERR-INVALID-PARAMS)

    ;; Collect STX payment when floor > 0
    (if (> floor u0)
      (begin
        (try! (stx-transfer? pfee tx-sender treasury))
        (if (> royalty-amt u0)
          (try! (stx-transfer? royalty-amt tx-sender voice-owner))
          true
        )
        (if (> owner-amt u0)
          (try! (stx-transfer? owner-amt tx-sender rec-owner))
          true
        )
      )
      true
    )

    (map-set licenses
      { license-id: new-lid }
      {
        recording-id:   recording-id,
        voice-id:       voice-id,
        licensee:       tx-sender,
        license-type:   license-type,
        granted-at:     stacks-block-height,
        expires-at:     expires-at,
        price-paid:     floor,
        royalty-paid:   royalty-amt,
        usage-scope:    usage-scope,
        is-active:      true,
        transferable:   transferable,
        sub-licensable: sub-licensable
      }
    )

    (map-set licensee-holdings
      { licensee: tx-sender, license-id: new-lid }
      { active: true }
    )

    (let (
      (lc (default-to u0 (get count (map-get? recording-license-count { recording-id: recording-id }))))
    )
      (map-set recording-license-count { recording-id: recording-id } { count: (+ lc u1) })
    )

    ;; Update voice actor cumulative earnings
    (map-set voice-profiles
      { voice-id: voice-id }
      (merge profile {
        total-earnings: (+ (get total-earnings profile) royalty-amt),
        updated-at:     stacks-block-height
      })
    )

    (var-set total-royalties-paid  (+ (var-get total-royalties-paid)  royalty-amt))
    (var-set total-licenses-issued (+ (var-get total-licenses-issued) u1))
    (var-set next-license-id (+ new-lid u1))
    (ok new-lid)
  )
)

;; Revoke a license - only recording owner or admin may do this
(define-public (revoke-license (license-id uint))
  (let (
    (lic (unwrap! (map-get? licenses { license-id: license-id }) ERR-NOT-FOUND))
    (rec (unwrap! (map-get? recordings { recording-id: (get recording-id lic) }) ERR-NOT-FOUND))
  )
    (asserts! (contract-active) ERR-PAUSED)
    (asserts!
      (or (is-eq (get owner rec) tx-sender) (is-authorized-admin))
      ERR-NOT-AUTHORIZED
    )
    (map-set licenses
      { license-id: license-id }
      (merge lic { is-active: false })
    )
    (map-set licensee-holdings
      { licensee: (get licensee lic), license-id: license-id }
      { active: false }
    )
    (ok true)
  )
)

;; Transfer a license to another principal (requires license to be transferable)
(define-public (transfer-license (license-id uint) (new-licensee principal))
  (let (
    (lic (unwrap! (map-get? licenses { license-id: license-id }) ERR-NOT-FOUND))
  )
    (asserts! (contract-active) ERR-PAUSED)
    (asserts! (is-eq (get licensee lic) tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (get transferable lic) ERR-TRANSFER-LOCKED)
    (asserts! (get is-active lic) ERR-LICENSE-EXPIRED)
    (asserts! (not (is-eq new-licensee tx-sender)) ERR-SELF-OPERATION)

    (map-set licenses
      { license-id: license-id }
      (merge lic { licensee: new-licensee })
    )
    (map-set licensee-holdings
      { licensee: tx-sender, license-id: license-id }
      { active: false }
    )
    (map-set licensee-holdings
      { licensee: new-licensee, license-id: license-id }
      { active: true }
    )
    (ok true)
  )
)

;; ============================================================
;; DISPUTE RESOLUTION
;; ============================================================

(define-public (file-dispute
    (respondent   principal)
    (recording-id (optional uint))
    (voice-id     (optional uint))
    (reason       (string-ascii 512))
  )
  (let (
    (new-did (var-get next-dispute-id))
  )
    (asserts! (contract-active) ERR-PAUSED)
    (asserts! (not (is-eq respondent tx-sender)) ERR-SELF-OPERATION)
    (asserts! (> (len reason) u0) ERR-INVALID-PARAMS)

    (map-set disputes
      { dispute-id: new-did }
      {
        complainant:     tx-sender,
        respondent:      respondent,
        recording-id:    recording-id,
        voice-id:        voice-id,
        reason:          reason,
        status:          DISPUTE-OPEN,
        filed-at:        stacks-block-height,
        resolved-at:     none,
        resolution-note: none
      }
    )
    (var-set next-dispute-id (+ new-did u1))
    (ok new-did)
  )
)

(define-public (resolve-dispute
    (dispute-id      uint)
    (resolution-note (string-ascii 256))
    (uphold          bool)            ;; true = complainant upheld, false = rejected
  )
  (let (
    (dispute (unwrap! (map-get? disputes { dispute-id: dispute-id }) ERR-NOT-FOUND))
  )
    (asserts! (is-authorized-admin) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status dispute) DISPUTE-OPEN) ERR-ALREADY-CLAIMED)
    (map-set disputes
      { dispute-id: dispute-id }
      (merge dispute {
        status:          (if uphold DISPUTE-RESOLVED DISPUTE-REJECTED),
        resolved-at:     (some stacks-block-height),
        resolution-note: (some resolution-note)
      })
    )
    (ok true)
  )
)

;; ============================================================
;; READ-ONLY QUERIES
;; ============================================================

(define-read-only (get-voice-profile (voice-id uint))
  (map-get? voice-profiles { voice-id: voice-id })
)

(define-read-only (get-voice-id-for-principal (addr principal))
  (map-get? principal-to-voice-id { owner: addr })
)

(define-read-only (get-recording (recording-id uint))
  (map-get? recordings { recording-id: recording-id })
)

(define-read-only (get-license (license-id uint))
  (map-get? licenses { license-id: license-id })
)

(define-read-only (get-clone-consent (voice-id uint) (requester principal))
  (map-get? clone-consents { voice-id: voice-id, requester: requester })
)

(define-read-only (get-royalty-split (voice-id uint) (recipient principal))
  (map-get? royalty-splits { voice-id: voice-id, recipient: recipient })
)

(define-read-only (get-voice-split-total (voice-id uint))
  (default-to u0 (get total-bps (map-get? voice-split-total { voice-id: voice-id })))
)

(define-read-only (get-dispute (dispute-id uint))
  (map-get? disputes { dispute-id: dispute-id })
)

(define-read-only (get-recording-license-count (recording-id uint))
  (default-to u0 (get count (map-get? recording-license-count { recording-id: recording-id })))
)

(define-read-only (has-active-license (licensee principal) (license-id uint))
  (default-to false (get active (map-get? licensee-holdings { licensee: licensee, license-id: license-id })))
)

;; Returns true if license exists, is marked active, and has not expired
(define-read-only (is-license-valid (license-id uint))
  (match (map-get? licenses { license-id: license-id })
    lic
      (if (not (get is-active lic))
        false
        (match (get expires-at lic)
          exp (< stacks-block-height exp)
          true
        )
      )
    false
  )
)

(define-read-only (get-platform-stats)
  {
    total-voice-actors: (- (var-get next-voice-id) u1),
    total-recordings:   (- (var-get next-recording-id) u1),
    total-licenses:     (var-get total-licenses-issued),
    total-royalties:    (var-get total-royalties-paid),
    platform-fee-bps:   PLATFORM-FEE-BPS,
    contract-paused:    (var-get contract-paused)
  }
)

;; Estimate cost breakdown before calling issue-license
(define-read-only (estimate-license-cost (recording-id uint))
  (match (map-get? recordings { recording-id: recording-id })
    rec
      (match (map-get? voice-profiles { voice-id: (get voice-id rec) })
        profile
          (let (
            (floor       (get floor-price rec))
            (pfee        (calc-platform-fee floor))
            (net         (- floor pfee))
            (royalty-amt (calc-royalty net (get royalty-bps profile)))
            (owner-amt   (- net royalty-amt))
          )
            (ok {
              total-cost:   floor,
              platform-fee: pfee,
              royalty:      royalty-amt,
              owner-share:  owner-amt
            })
          )
        ERR-NOT-FOUND
      )
    ERR-NOT-FOUND
  )
)

(define-read-only (get-consent-level-label (level uint))
  (if (is-eq level CONSENT-NONE)          "none"
  (if (is-eq level CONSENT-TRAINING-ONLY) "training-only"
  (if (is-eq level CONSENT-COMMERCIAL)    "commercial"
  (if (is-eq level CONSENT-FULL)          "full"
  "unknown"))))
)

(define-read-only (get-license-type-label (ltype uint))
  (if (is-eq ltype LICENSE-PERSONAL)   "personal"
  (if (is-eq ltype LICENSE-COMMERCIAL) "commercial"
  (if (is-eq ltype LICENSE-EXCLUSIVE)  "exclusive"
  (if (is-eq ltype LICENSE-PERPETUAL)  "perpetual"
  "unknown"))))
)
