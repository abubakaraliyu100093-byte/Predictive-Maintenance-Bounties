;; Anomaly Attestor Contract
;; Model signal commitments for predictive maintenance

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-invalid-confidence (err u103))
(define-constant err-invalid-timestamp (err u104))
(define-constant err-unauthorized (err u105))
(define-constant err-commitment-expired (err u106))
(define-constant err-already-revealed (err u107))
(define-constant err-invalid-reveal (err u108))

;; Data Variables
(define-data-var commitment-counter uint u0)
(define-data-var provider-counter uint u0)
(define-data-var commitment-validity-period uint u1008) ;; ~1 week in blocks

;; Data Maps
(define-map model-providers
  principal
  {
    registered-at: uint,
    reputation-score: uint,
    total-predictions: uint,
    accurate-predictions: uint,
    active: bool
  }
)

(define-map anomaly-commitments
  uint
  {
    provider: principal,
    commitment-hash: (buff 32),
    charger-id: (string-ascii 64),
    timestamp: uint,
    confidence-score: uint,
    revealed: bool,
    verified: bool,
    anomaly-type: (string-ascii 32)
  }
)

(define-map revealed-predictions
  uint
  {
    prediction-data: (string-ascii 256),
    revealed-at: uint,
    salt: (buff 32)
  }
)

(define-map charger-commitments
  (string-ascii 64)
  (list 100 uint)
)

;; Private Functions
(define-private (is-valid-confidence (confidence uint))
  (and (>= confidence u0) (<= confidence u100))
)

(define-private (calculate-reputation-update (accurate bool) (confidence uint))
  (if accurate
    (+ u10 (/ confidence u10))
    (if (> confidence u50) u0 u5)
  )
)

(define-private (is-commitment-valid (commitment-id uint))
  (match (map-get? anomaly-commitments commitment-id)
    commitment
      (let
        (
          (current-height stacks-block-height)
          (commitment-height (get timestamp commitment))
        )
        (<= (- current-height commitment-height) (var-get commitment-validity-period))
      )
    false
  )
)

;; Public Functions

;; Register as a model provider
(define-public (register-provider)
  (let
    (
      (provider tx-sender)
    )
    (asserts! (is-none (map-get? model-providers provider)) err-already-exists)
    (map-set model-providers
      provider
      {
        registered-at: stacks-block-height,
        reputation-score: u100,
        total-predictions: u0,
        accurate-predictions: u0,
        active: true
      }
    )
    (var-set provider-counter (+ (var-get provider-counter) u1))
    (ok true)
  )
)

;; Submit anomaly prediction commitment
(define-public (submit-commitment
  (commitment-hash (buff 32))
  (charger-id (string-ascii 64))
  (confidence-score uint)
  (anomaly-type (string-ascii 32))
)
  (let
    (
      (provider tx-sender)
      (commitment-id (var-get commitment-counter))
      (current-commitments (default-to (list) (map-get? charger-commitments charger-id)))
    )
    (asserts! (is-some (map-get? model-providers provider)) err-unauthorized)
    (asserts! (is-valid-confidence confidence-score) err-invalid-confidence)
    (asserts! (get active (unwrap! (map-get? model-providers provider) err-not-found)) err-unauthorized)
    
    ;; Store commitment
    (map-set anomaly-commitments
      commitment-id
      {
        provider: provider,
        commitment-hash: commitment-hash,
        charger-id: charger-id,
        timestamp: stacks-block-height,
        confidence-score: confidence-score,
        revealed: false,
        verified: false,
        anomaly-type: anomaly-type
      }
    )
    
    ;; Update charger commitments list
    (map-set charger-commitments
      charger-id
      (unwrap! (as-max-len? (append current-commitments commitment-id) u100) err-already-exists)
    )
    
    ;; Update provider stats
    (map-set model-providers
      provider
      (merge (unwrap! (map-get? model-providers provider) err-not-found)
        { total-predictions: (+ (get total-predictions (unwrap! (map-get? model-providers provider) err-not-found)) u1) }
      )
    )
    
    (var-set commitment-counter (+ commitment-id u1))
    (ok commitment-id)
  )
)

;; Reveal prediction
(define-public (reveal-prediction
  (commitment-id uint)
  (prediction-data (string-ascii 256))
  (salt (buff 32))
)
  (let
    (
      (commitment (unwrap! (map-get? anomaly-commitments commitment-id) err-not-found))
      (provider tx-sender)
      (computed-hash (sha256 (concat salt (unwrap-panic (to-consensus-buff? prediction-data)))))
    )
    (asserts! (is-eq provider (get provider commitment)) err-unauthorized)
    (asserts! (not (get revealed commitment)) err-already-revealed)
    (asserts! (is-commitment-valid commitment-id) err-commitment-expired)
    (asserts! (is-eq computed-hash (get commitment-hash commitment)) err-invalid-reveal)
    
    ;; Store revealed data
    (map-set revealed-predictions
      commitment-id
      {
        prediction-data: prediction-data,
        revealed-at: stacks-block-height,
        salt: salt
      }
    )
    
    ;; Mark as revealed
    (map-set anomaly-commitments
      commitment-id
      (merge commitment { revealed: true })
    )
    
    (ok true)
  )
)

;; Mark commitment as verified (called by fault-verifier)
(define-public (mark-verified (commitment-id uint) (accurate bool))
  (let
    (
      (commitment (unwrap! (map-get? anomaly-commitments commitment-id) err-not-found))
      (provider (get provider commitment))
      (provider-data (unwrap! (map-get? model-providers provider) err-not-found))
      (confidence (get confidence-score commitment))
    )
    (asserts! (get revealed commitment) err-not-found)
    
    ;; Update commitment verification status
    (map-set anomaly-commitments
      commitment-id
      (merge commitment { verified: true })
    )
    
    ;; Update provider reputation
    (if accurate
      (map-set model-providers
        provider
        (merge provider-data
          {
            accurate-predictions: (+ (get accurate-predictions provider-data) u1),
            reputation-score: (+ (get reputation-score provider-data) (calculate-reputation-update true confidence))
          }
        )
      )
      (map-set model-providers
        provider
        (merge provider-data
          {
            reputation-score: (if (>= (get reputation-score provider-data) u5)
              (- (get reputation-score provider-data) (calculate-reputation-update false confidence))
              u0
            )
          }
        )
      )
    )
    
    (ok true)
  )
)

;; Update commitment validity period (admin only)
(define-public (update-validity-period (new-period uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set commitment-validity-period new-period)
    (ok true)
  )
)

;; Deactivate provider (admin only)
(define-public (deactivate-provider (provider principal))
  (let
    (
      (provider-data (unwrap! (map-get? model-providers provider) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set model-providers
      provider
      (merge provider-data { active: false })
    )
    (ok true)
  )
)

;; Read-only Functions

(define-read-only (get-commitment (commitment-id uint))
  (ok (map-get? anomaly-commitments commitment-id))
)

(define-read-only (get-provider-info (provider principal))
  (ok (map-get? model-providers provider))
)

(define-read-only (get-revealed-prediction (commitment-id uint))
  (ok (map-get? revealed-predictions commitment-id))
)

(define-read-only (get-charger-commitments (charger-id (string-ascii 64)))
  (ok (map-get? charger-commitments charger-id))
)

(define-read-only (get-provider-accuracy (provider principal))
  (match (map-get? model-providers provider)
    provider-data
      (let
        (
          (total (get total-predictions provider-data))
          (accurate (get accurate-predictions provider-data))
        )
        (ok (if (> total u0)
          (/ (* accurate u100) total)
          u0
        ))
      )
    err-not-found
  )
)

(define-read-only (is-provider-active (provider principal))
  (match (map-get? model-providers provider)
    provider-data (ok (get active provider-data))
    (ok false)
  )
)

(define-read-only (get-commitment-count)
  (ok (var-get commitment-counter))
)

(define-read-only (get-provider-count)
  (ok (var-get provider-counter))
)

;; title: anomaly-attestor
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

