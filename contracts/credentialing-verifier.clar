;; Healthcare Provider Credentialing Verifier
;; Verify medical licenses, track certifications, monitor malpractice claims,
;; manage renewal dates, and ensure provider compliance

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-input (err u104))
(define-constant err-expired (err u105))
(define-constant err-not-verified (err u106))
(define-constant err-already-verified (err u107))

;; Data Variables
(define-data-var license-nonce uint u0)
(define-data-var certification-nonce uint u0)
(define-data-var malpractice-nonce uint u0)

;; Data Maps

;; Provider profiles
(define-map providers
  { provider: principal }
  {
    full-name: (string-utf8 200),
    primary-specialty: (string-utf8 100),
    npi-number: (string-ascii 10),
    registered-at: uint,
    is-active: bool,
    compliance-status: (string-ascii 20),
    last-reviewed: uint
  }
)

;; Medical licenses
(define-map licenses
  { license-id: uint }
  {
    provider: principal,
    license-number: (string-ascii 50),
    license-type: (string-utf8 100),
    issuing-state: (string-ascii 2),
    issue-date: uint,
    expiration-date: uint,
    is-verified: bool,
    verified-by: (optional principal),
    verified-at: (optional uint),
    is-active: bool
  }
)

;; Provider license mapping
(define-map provider-licenses
  { provider: principal, license-id: uint }
  { exists: bool }
)

;; Board certifications
(define-map certifications
  { certification-id: uint }
  {
    provider: principal,
    board-name: (string-utf8 200),
    specialty: (string-utf8 100),
    certification-date: uint,
    expiration-date: uint,
    is-verified: bool,
    verified-by: (optional principal),
    moc-status: (string-ascii 20),
    is-active: bool
  }
)

;; Provider certification mapping
(define-map provider-certifications
  { provider: principal, certification-id: uint }
  { exists: bool }
)

;; Malpractice records
(define-map malpractice-claims
  { claim-id: uint }
  {
    provider: principal,
    claim-description: (string-utf8 1000),
    filed-date: uint,
    status: (string-ascii 20),
    settlement-amount: uint,
    resolved-date: (optional uint),
    claim-type: (string-utf8 100),
    severity: (string-ascii 20)
  }
)

;; Provider malpractice mapping
(define-map provider-malpractice
  { provider: principal, claim-id: uint }
  { exists: bool }
)

;; Authorized verifiers
(define-map verifiers
  { verifier: principal }
  { is-authorized: bool, added-at: uint }
)

;; License count per provider
(define-map provider-license-count
  { provider: principal }
  { count: uint }
)

;; Certification count per provider
(define-map provider-certification-count
  { provider: principal }
  { count: uint }
)

;; Malpractice count per provider
(define-map provider-malpractice-count
  { provider: principal }
  { count: uint }
)

;; Read-only functions

(define-read-only (get-provider (provider principal))
  (map-get? providers { provider: provider })
)

(define-read-only (get-license (license-id uint))
  (map-get? licenses { license-id: license-id })
)

(define-read-only (get-certification (certification-id uint))
  (map-get? certifications { certification-id: certification-id })
)

(define-read-only (get-malpractice-claim (claim-id uint))
  (map-get? malpractice-claims { claim-id: claim-id })
)

(define-read-only (is-verifier (verifier principal))
  (default-to
    false
    (get is-authorized (map-get? verifiers { verifier: verifier }))
  )
)

(define-read-only (get-provider-license-count (provider principal))
  (default-to
    { count: u0 }
    (map-get? provider-license-count { provider: provider })
  )
)

(define-read-only (get-provider-certification-count (provider principal))
  (default-to
    { count: u0 }
    (map-get? provider-certification-count { provider: provider })
  )
)

(define-read-only (get-provider-malpractice-count (provider principal))
  (default-to
    { count: u0 }
    (map-get? provider-malpractice-count { provider: provider })
  )
)

(define-read-only (check-compliance (provider principal))
  (let
    (
      (provider-data (unwrap! (map-get? providers { provider: provider }) err-not-found))
    )
    (ok {
      is-active: (get is-active provider-data),
      compliance-status: (get compliance-status provider-data),
      has-active-credentials: (> (get count (get-provider-license-count provider)) u0)
    })
  )
)

;; Public functions

;; Register provider
(define-public (register-provider
  (full-name (string-utf8 200))
  (primary-specialty (string-utf8 100))
  (npi-number (string-ascii 10))
)
  (let
    (
      (existing-provider (map-get? providers { provider: tx-sender }))
    )
    (asserts! (is-none existing-provider) err-already-exists)
    (asserts! (> (len full-name) u0) err-invalid-input)
    (asserts! (> (len npi-number) u0) err-invalid-input)
    
    (ok (map-set providers
      { provider: tx-sender }
      {
        full-name: full-name,
        primary-specialty: primary-specialty,
        npi-number: npi-number,
        registered-at: block-height,
        is-active: true,
        compliance-status: "pending",
        last-reviewed: block-height
      }
    ))
  )
)

;; Add license
(define-public (add-license
  (license-number (string-ascii 50))
  (license-type (string-utf8 100))
  (issuing-state (string-ascii 2))
  (issue-date uint)
  (expiration-date uint)
)
  (let
    (
      (provider-data (unwrap! (map-get? providers { provider: tx-sender }) err-not-found))
      (license-id (var-get license-nonce))
      (current-count (get count (get-provider-license-count tx-sender)))
    )
    (asserts! (get is-active provider-data) err-unauthorized)
    (asserts! (> (len license-number) u0) err-invalid-input)
    (asserts! (> expiration-date block-height) err-expired)
    (asserts! (> expiration-date issue-date) err-invalid-input)
    
    ;; Create license
    (map-set licenses
      { license-id: license-id }
      {
        provider: tx-sender,
        license-number: license-number,
        license-type: license-type,
        issuing-state: issuing-state,
        issue-date: issue-date,
        expiration-date: expiration-date,
        is-verified: false,
        verified-by: none,
        verified-at: none,
        is-active: true
      }
    )
    
    ;; Link license to provider
    (map-set provider-licenses
      { provider: tx-sender, license-id: license-id }
      { exists: true }
    )
    
    ;; Update count
    (map-set provider-license-count
      { provider: tx-sender }
      { count: (+ current-count u1) }
    )
    
    (var-set license-nonce (+ license-id u1))
    (ok license-id)
  )
)

;; Verify license (by authorized verifier)
(define-public (verify-license (license-id uint))
  (let
    (
      (license-data (unwrap! (map-get? licenses { license-id: license-id }) err-not-found))
    )
    (asserts! (is-verifier tx-sender) err-unauthorized)
    (asserts! (not (get is-verified license-data)) err-already-verified)
    (asserts! (get is-active license-data) err-invalid-input)
    (asserts! (> (get expiration-date license-data) block-height) err-expired)
    
    (ok (map-set licenses
      { license-id: license-id }
      (merge license-data {
        is-verified: true,
        verified-by: (some tx-sender),
        verified-at: (some block-height)
      })
    ))
  )
)

;; Add certification
(define-public (add-certification
  (board-name (string-utf8 200))
  (specialty (string-utf8 100))
  (certification-date uint)
  (expiration-date uint)
  (moc-status (string-ascii 20))
)
  (let
    (
      (provider-data (unwrap! (map-get? providers { provider: tx-sender }) err-not-found))
      (certification-id (var-get certification-nonce))
      (current-count (get count (get-provider-certification-count tx-sender)))
    )
    (asserts! (get is-active provider-data) err-unauthorized)
    (asserts! (> (len board-name) u0) err-invalid-input)
    (asserts! (> expiration-date block-height) err-expired)
    
    (map-set certifications
      { certification-id: certification-id }
      {
        provider: tx-sender,
        board-name: board-name,
        specialty: specialty,
        certification-date: certification-date,
        expiration-date: expiration-date,
        is-verified: false,
        verified-by: none,
        moc-status: moc-status,
        is-active: true
      }
    )
    
    (map-set provider-certifications
      { provider: tx-sender, certification-id: certification-id }
      { exists: true }
    )
    
    (map-set provider-certification-count
      { provider: tx-sender }
      { count: (+ current-count u1) }
    )
    
    (var-set certification-nonce (+ certification-id u1))
    (ok certification-id)
  )
)

;; Verify certification
(define-public (verify-certification (certification-id uint))
  (let
    (
      (cert-data (unwrap! (map-get? certifications { certification-id: certification-id }) err-not-found))
    )
    (asserts! (is-verifier tx-sender) err-unauthorized)
    (asserts! (not (get is-verified cert-data)) err-already-verified)
    (asserts! (get is-active cert-data) err-invalid-input)
    
    (ok (map-set certifications
      { certification-id: certification-id }
      (merge cert-data {
        is-verified: true,
        verified-by: (some tx-sender)
      })
    ))
  )
)

;; Record malpractice claim
(define-public (record-malpractice-claim
  (provider principal)
  (claim-description (string-utf8 1000))
  (filed-date uint)
  (claim-type (string-utf8 100))
  (severity (string-ascii 20))
)
  (let
    (
      (provider-data (unwrap! (map-get? providers { provider: provider }) err-not-found))
      (claim-id (var-get malpractice-nonce))
      (current-count (get count (get-provider-malpractice-count provider)))
    )
    (asserts! (is-verifier tx-sender) err-unauthorized)
    (asserts! (> (len claim-description) u0) err-invalid-input)
    
    (map-set malpractice-claims
      { claim-id: claim-id }
      {
        provider: provider,
        claim-description: claim-description,
        filed-date: filed-date,
        status: "pending",
        settlement-amount: u0,
        resolved-date: none,
        claim-type: claim-type,
        severity: severity
      }
    )
    
    (map-set provider-malpractice
      { provider: provider, claim-id: claim-id }
      { exists: true }
    )
    
    (map-set provider-malpractice-count
      { provider: provider }
      { count: (+ current-count u1) }
    )
    
    (var-set malpractice-nonce (+ claim-id u1))
    (ok claim-id)
  )
)

;; Resolve malpractice claim
(define-public (resolve-malpractice-claim
  (claim-id uint)
  (settlement-amount uint)
)
  (let
    (
      (claim-data (unwrap! (map-get? malpractice-claims { claim-id: claim-id }) err-not-found))
    )
    (asserts! (is-verifier tx-sender) err-unauthorized)
    (asserts! (is-eq (get status claim-data) "pending") err-invalid-input)
    
    (ok (map-set malpractice-claims
      { claim-id: claim-id }
      (merge claim-data {
        status: "resolved",
        settlement-amount: settlement-amount,
        resolved-date: (some block-height)
      })
    ))
  )
)

;; Update compliance status
(define-public (update-compliance-status
  (provider principal)
  (compliance-status (string-ascii 20))
)
  (let
    (
      (provider-data (unwrap! (map-get? providers { provider: provider }) err-not-found))
    )
    (asserts! (is-verifier tx-sender) err-unauthorized)
    
    (ok (map-set providers
      { provider: provider }
      (merge provider-data {
        compliance-status: compliance-status,
        last-reviewed: block-height
      })
    ))
  )
)

;; Add verifier (owner only)
(define-public (add-verifier (verifier principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set verifiers
      { verifier: verifier }
      { is-authorized: true, added-at: block-height }
    ))
  )
)

;; Revoke license
(define-public (revoke-license (license-id uint))
  (let
    (
      (license-data (unwrap! (map-get? licenses { license-id: license-id }) err-not-found))
    )
    (asserts! (is-verifier tx-sender) err-unauthorized)
    
    (ok (map-set licenses
      { license-id: license-id }
      (merge license-data { is-active: false })
    ))
  )
)

;; Deactivate provider
(define-public (deactivate-provider (provider principal))
  (let
    (
      (provider-data (unwrap! (map-get? providers { provider: provider }) err-not-found))
    )
    (asserts! (is-verifier tx-sender) err-unauthorized)
    
    (ok (map-set providers
      { provider: provider }
      (merge provider-data { is-active: false })
    ))
  )
)


;; title: credentialing-verifier
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

