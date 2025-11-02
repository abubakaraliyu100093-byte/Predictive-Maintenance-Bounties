;; Fault Verifier Contract
;; Correlates OCPP error/event codes with predictions

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-already-exists (err u202))
(define-constant err-invalid-severity (err u203))
(define-constant err-invalid-charger (err u204))
(define-constant err-unauthorized (err u205))
(define-constant err-invalid-error-code (err u206))
(define-constant err-correlation-failed (err u207))

;; Severity levels
(define-constant severity-critical u4)
(define-constant severity-high u3)
(define-constant severity-medium u2)
(define-constant severity-low u1)

;; Data Variables
(define-data-var fault-counter uint u0)
(define-data-var error-code-counter uint u0)
(define-data-var authorized-reporter-count uint u0)
(define-data-var correlation-time-window uint u144) ;; ~24 hours in blocks

;; Data Maps
(define-map ocpp-error-codes
  (string-ascii 32)
  {
    description: (string-ascii 128),
    severity: uint,
    category: (string-ascii 32),
    registered-at: uint,
    active: bool
  }
)

(define-map fault-events
  uint
  {
    charger-id: (string-ascii 64),
    error-code: (string-ascii 32),
    timestamp: uint,
    severity: uint,
    reporter: principal,
    metadata: (string-ascii 256),
    correlated: bool,
    verified: bool
  }
)

(define-map charger-fault-history
  (string-ascii 64)
  (list 100 uint)
)

(define-map authorized-reporters
  principal
  {
    authorized-at: uint,
    total-reports: uint,
    accurate-reports: uint,
    active: bool
  }
)

(define-map correlation-records
  uint
  {
    fault-id: uint,
    commitment-id: uint,
    correlation-score: uint,
    time-delta: uint,
    verified-at: uint
  }
)

(define-map charger-status
  (string-ascii 64)
  {
    operational: bool,
    last-fault: uint,
    total-faults: uint,
    critical-faults: uint
  }
)

;; Private Functions
(define-private (is-valid-severity (severity uint))
  (and (>= severity u1) (<= severity u4))
)

(define-private (calculate-correlation-score
  (time-delta uint)
  (confidence uint)
  (severity uint)
)
  (let
    (
      (time-score (if (<= time-delta u72) ;; Within 12 hours
        u50
        (if (<= time-delta u144) ;; Within 24 hours
          u30
          u10
        )
      ))
      (severity-multiplier (if (>= severity severity-high) u15 u10))
    )
    (+ time-score (/ (* confidence severity-multiplier) u100))
  )
)

(define-private (is-within-correlation-window
  (prediction-time uint)
  (fault-time uint)
)
  (let
    (
      (time-diff (if (> fault-time prediction-time)
        (- fault-time prediction-time)
        u0
      ))
    )
    (and
      (> fault-time prediction-time)
      (<= time-diff (var-get correlation-time-window))
    )
  )
)

;; Public Functions

;; Register OCPP error code
(define-public (register-error-code
  (error-code (string-ascii 32))
  (description (string-ascii 128))
  (severity uint)
  (category (string-ascii 32))
)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-valid-severity severity) err-invalid-severity)
    (asserts! (is-none (map-get? ocpp-error-codes error-code)) err-already-exists)
    
    (map-set ocpp-error-codes
      error-code
      {
        description: description,
        severity: severity,
        category: category,
        registered-at: stacks-block-height,
        active: true
      }
    )
    
    (var-set error-code-counter (+ (var-get error-code-counter) u1))
    (ok true)
  )
)

;; Authorize fault reporter
(define-public (authorize-reporter (reporter principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-none (map-get? authorized-reporters reporter)) err-already-exists)
    
    (map-set authorized-reporters
      reporter
      {
        authorized-at: stacks-block-height,
        total-reports: u0,
        accurate-reports: u0,
        active: true
      }
    )
    
    (var-set authorized-reporter-count (+ (var-get authorized-reporter-count) u1))
    (ok true)
  )
)

;; Record fault event
(define-public (record-fault
  (charger-id (string-ascii 64))
  (error-code (string-ascii 32))
  (metadata (string-ascii 256))
)
  (let
    (
      (reporter tx-sender)
      (fault-id (var-get fault-counter))
      (error-info (unwrap! (map-get? ocpp-error-codes error-code) err-invalid-error-code))
      (severity (get severity error-info))
      (current-history (default-to (list) (map-get? charger-fault-history charger-id)))
      (current-status (default-to
        { operational: true, last-fault: u0, total-faults: u0, critical-faults: u0 }
        (map-get? charger-status charger-id)
      ))
      (reporter-data (unwrap! (map-get? authorized-reporters reporter) err-unauthorized))
    )
    (asserts! (get active reporter-data) err-unauthorized)
    (asserts! (get active error-info) err-invalid-error-code)
    
    ;; Record fault event
    (map-set fault-events
      fault-id
      {
        charger-id: charger-id,
        error-code: error-code,
        timestamp: stacks-block-height,
        severity: severity,
        reporter: reporter,
        metadata: metadata,
        correlated: false,
        verified: false
      }
    )
    
    ;; Update fault history
    (map-set charger-fault-history
      charger-id
      (unwrap! (as-max-len? (append current-history fault-id) u100) err-already-exists)
    )
    
    ;; Update charger status
    (map-set charger-status
      charger-id
      {
        operational: (< severity severity-critical),
        last-fault: stacks-block-height,
        total-faults: (+ (get total-faults current-status) u1),
        critical-faults: (if (>= severity severity-critical)
          (+ (get critical-faults current-status) u1)
          (get critical-faults current-status)
        )
      }
    )
    
    ;; Update reporter stats
    (map-set authorized-reporters
      reporter
      (merge reporter-data
        { total-reports: (+ (get total-reports reporter-data) u1) }
      )
    )
    
    (var-set fault-counter (+ fault-id u1))
    (ok fault-id)
  )
)

;; Correlate fault with prediction
(define-public (correlate-with-prediction
  (fault-id uint)
  (commitment-id uint)
  (prediction-timestamp uint)
  (confidence-score uint)
)
  (let
    (
      (fault (unwrap! (map-get? fault-events fault-id) err-not-found))
      (fault-timestamp (get timestamp fault))
      (severity (get severity fault))
      (time-delta (if (> fault-timestamp prediction-timestamp)
        (- fault-timestamp prediction-timestamp)
        u0
      ))
      (correlation-score (calculate-correlation-score time-delta confidence-score severity))
    )
    (asserts! (is-within-correlation-window prediction-timestamp fault-timestamp) err-correlation-failed)
    
    ;; Store correlation record
    (map-set correlation-records
      fault-id
      {
        fault-id: fault-id,
        commitment-id: commitment-id,
        correlation-score: correlation-score,
        time-delta: time-delta,
        verified-at: stacks-block-height
      }
    )
    
    ;; Mark fault as correlated
    (map-set fault-events
      fault-id
      (merge fault { correlated: true })
    )
    
    (ok correlation-score)
  )
)

;; Verify correlation (marks as verified)
(define-public (verify-correlation (fault-id uint))
  (let
    (
      (fault (unwrap! (map-get? fault-events fault-id) err-not-found))
      (correlation (unwrap! (map-get? correlation-records fault-id) err-not-found))
    )
    (asserts! (get correlated fault) err-correlation-failed)
    
    (map-set fault-events
      fault-id
      (merge fault { verified: true })
    )
    
    (ok true)
  )
)

;; Update correlation time window (admin only)
(define-public (update-correlation-window (new-window uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set correlation-time-window new-window)
    (ok true)
  )
)

;; Deactivate error code (admin only)
(define-public (deactivate-error-code (error-code (string-ascii 32)))
  (let
    (
      (error-info (unwrap! (map-get? ocpp-error-codes error-code) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set ocpp-error-codes
      error-code
      (merge error-info { active: false })
    )
    (ok true)
  )
)

;; Revoke reporter authorization (admin only)
(define-public (revoke-reporter (reporter principal))
  (let
    (
      (reporter-data (unwrap! (map-get? authorized-reporters reporter) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set authorized-reporters
      reporter
      (merge reporter-data { active: false })
    )
    (ok true)
  )
)

;; Read-only Functions

(define-read-only (get-fault (fault-id uint))
  (ok (map-get? fault-events fault-id))
)

(define-read-only (get-error-code (error-code (string-ascii 32)))
  (ok (map-get? ocpp-error-codes error-code))
)

(define-read-only (get-charger-status (charger-id (string-ascii 64)))
  (ok (map-get? charger-status charger-id))
)

(define-read-only (get-fault-history (charger-id (string-ascii 64)))
  (ok (map-get? charger-fault-history charger-id))
)

(define-read-only (get-correlation (fault-id uint))
  (ok (map-get? correlation-records fault-id))
)

(define-read-only (get-reporter-info (reporter principal))
  (ok (map-get? authorized-reporters reporter))
)

(define-read-only (is-reporter-authorized (reporter principal))
  (match (map-get? authorized-reporters reporter)
    reporter-data (ok (get active reporter-data))
    (ok false)
  )
)

(define-read-only (get-fault-count)
  (ok (var-get fault-counter))
)

(define-read-only (get-error-code-count)
  (ok (var-get error-code-counter))
)

(define-read-only (is-charger-operational (charger-id (string-ascii 64)))
  (match (map-get? charger-status charger-id)
    status (ok (get operational status))
    (ok true)
  )
)

;; title: fault-verifier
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

