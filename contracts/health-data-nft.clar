;; Health Data NFT Contract
;; Enables patients to mint, control, and monetize their anonymized health data as NFTs

;; Error codes
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-NOT-FOUND (err u101))
(define-constant ERR-ALREADY-EXISTS (err u102))
(define-constant ERR-INVALID-PRICE (err u103))
(define-constant ERR-INSUFFICIENT-PAYMENT (err u104))
(define-constant ERR-TRANSFER-FAILED (err u105))
(define-constant ERR-INVALID-DATA (err u106))
(define-constant ERR-ACCESS-DENIED (err u107))
(define-constant ERR-CONTRACT-PAUSED (err u108))

;; Contract owner
(define-constant CONTRACT-OWNER tx-sender)

;; Contract state
(define-data-var contract-paused bool false)
(define-data-var next-token-id uint u1)
(define-data-var platform-fee-percentage uint u5) ;; 5% platform fee

;; Health data record structure
(define-map health-data-records
  uint ;; token-id
  {
    data-hash: (buff 32),
    metadata-uri: (string-ascii 256),
    data-type: (string-ascii 64),
    anonymization-level: uint,
    timestamp: uint,
    patient-address: principal,
    access-price: uint,
    total-sales: uint,
    is-active: bool
  }
)

;; NFT ownership mapping
(define-map token-owners uint principal)

;; Data access rights
(define-map data-access-rights
  { token-id: uint, buyer: principal }
  {
    access-granted: bool,
    purchase-timestamp: uint,
    access-duration: uint,
    access-type: (string-ascii 32)
  }
)

;; Revenue tracking
(define-map patient-revenue
  principal
  {
    total-earned: uint,
    total-sales-count: uint,
    pending-withdrawal: uint
  }
)

;; Platform revenue
(define-data-var platform-revenue uint u0)

;; Data category mappings
(define-map data-categories
  (string-ascii 64)
  {
    category-active: bool,
    min-price: uint,
    max-price: uint
  }
)

;; Patient reputation system
(define-map patient-reputation
  principal
  {
    reputation-score: uint,
    verified-data-count: uint,
    quality-rating: uint
  }
)

;; Initialize data categories
(define-private (init-categories)
  (begin
    (map-set data-categories "medical-imaging" { category-active: true, min-price: u1000000, max-price: u10000000 })
    (map-set data-categories "lab-results" { category-active: true, min-price: u500000, max-price: u5000000 })
    (map-set data-categories "genetic-data" { category-active: true, min-price: u5000000, max-price: u50000000 })
    (map-set data-categories "vital-signs" { category-active: true, min-price: u100000, max-price: u1000000 })
    (map-set data-categories "medication-history" { category-active: true, min-price: u300000, max-price: u3000000 })
    (map-set data-categories "diagnostic-reports" { category-active: true, min-price: u800000, max-price: u8000000 })
    (ok true)
  )
)

;; Initialize contract
(init-categories)

;; Read-only functions

;; Get NFT owner
(define-read-only (get-owner (token-id uint))
  (ok (map-get? token-owners token-id))
)

;; Get health data record
(define-read-only (get-health-data (token-id uint))
  (map-get? health-data-records token-id)
)

;; Get data access rights
(define-read-only (get-access-rights (token-id uint) (buyer principal))
  (map-get? data-access-rights { token-id: token-id, buyer: buyer })
)

;; Get patient revenue
(define-read-only (get-patient-revenue (patient principal))
  (default-to 
    { total-earned: u0, total-sales-count: u0, pending-withdrawal: u0 }
    (map-get? patient-revenue patient)
  )
)

;; Get patient reputation
(define-read-only (get-patient-reputation (patient principal))
  (default-to
    { reputation-score: u100, verified-data-count: u0, quality-rating: u0 }
    (map-get? patient-reputation patient)
  )
)

;; Get next token ID
(define-read-only (get-next-token-id)
  (var-get next-token-id)
)

;; Get platform fee
(define-read-only (get-platform-fee-percentage)
  (var-get platform-fee-percentage)
)

;; Check if data category is valid
(define-read-only (is-valid-category (category (string-ascii 64)))
  (is-some (map-get? data-categories category))
)

;; Get category info
(define-read-only (get-category-info (category (string-ascii 64)))
  (map-get? data-categories category)
)

;; Check if contract is paused
(define-read-only (is-contract-paused)
  (var-get contract-paused)
)

;; Private functions

;; Calculate platform fee
(define-private (calculate-platform-fee (amount uint))
  (/ (* amount (var-get platform-fee-percentage)) u100)
)

;; Calculate patient payment
(define-private (calculate-patient-payment (amount uint))
  (- amount (calculate-platform-fee amount))
)

;; Validate data hash
(define-private (is-valid-data-hash (data-hash (buff 32)))
  (not (is-eq data-hash 0x0000000000000000000000000000000000000000000000000000000000000000))
)

;; Update patient reputation
(define-private (update-patient-reputation (patient principal))
  (let ((current-rep (get-patient-reputation patient)))
    (map-set patient-reputation patient
      {
        reputation-score: (+ (get reputation-score current-rep) u10),
        verified-data-count: (+ (get verified-data-count current-rep) u1),
        quality-rating: (get quality-rating current-rep)
      }
    )
  )
)

;; Public functions

;; Mint health data NFT
(define-public (mint-health-nft 
  (data-hash (buff 32))
  (metadata-uri (string-ascii 256))
  (data-type (string-ascii 64))
  (anonymization-level uint)
  (access-price uint)
)
  (let (
    (token-id (var-get next-token-id))
    (patient tx-sender)
    (category-info (get-category-info data-type))
  )
    (asserts! (not (var-get contract-paused)) ERR-CONTRACT-PAUSED)
    (asserts! (is-valid-data-hash data-hash) ERR-INVALID-DATA)
    (asserts! (is-some category-info) ERR-INVALID-DATA)
    (asserts! (>= access-price (get min-price (unwrap-panic category-info))) ERR-INVALID-PRICE)
    (asserts! (<= access-price (get max-price (unwrap-panic category-info))) ERR-INVALID-PRICE)
    (asserts! (> anonymization-level u0) ERR-INVALID-DATA)
    (asserts! (<= anonymization-level u5) ERR-INVALID-DATA)

    ;; Create health data record
    (map-set health-data-records token-id
      {
        data-hash: data-hash,
        metadata-uri: metadata-uri,
        data-type: data-type,
        anonymization-level: anonymization-level,
        timestamp: stacks-block-height,
        patient-address: patient,
        access-price: access-price,
        total-sales: u0,
        is-active: true
      }
    )

    ;; Set NFT owner
    (map-set token-owners token-id patient)

    ;; Initialize patient revenue if first NFT
    (if (is-none (map-get? patient-revenue patient))
      (map-set patient-revenue patient
        { total-earned: u0, total-sales-count: u0, pending-withdrawal: u0 }
      )
      true
    )

    ;; Update patient reputation
    (update-patient-reputation patient)

    ;; Increment next token ID
    (var-set next-token-id (+ token-id u1))

    (ok token-id)
  )
)

;; Purchase data access
(define-public (purchase-data-access 
  (token-id uint) 
  (access-duration uint)
  (access-type (string-ascii 32))
)
  (let (
    (data-record (unwrap! (map-get? health-data-records token-id) ERR-NOT-FOUND))
    (buyer tx-sender)
    (access-price (get access-price data-record))
    (patient (get patient-address data-record))
    (platform-fee (calculate-platform-fee access-price))
    (patient-payment (calculate-patient-payment access-price))
    (current-patient-revenue (get-patient-revenue patient))
  )
    (asserts! (not (var-get contract-paused)) ERR-CONTRACT-PAUSED)
    (asserts! (get is-active data-record) ERR-ACCESS-DENIED)
    (asserts! (> access-duration u0) ERR-INVALID-DATA)
    (asserts! (<= access-duration u365) ERR-INVALID-DATA) ;; Max 1 year access

    ;; Check if buyer has sufficient STX
    (asserts! (>= (stx-get-balance buyer) access-price) ERR-INSUFFICIENT-PAYMENT)

    ;; Transfer payment from buyer to contract
    (try! (stx-transfer? access-price buyer (as-contract tx-sender)))

    ;; Update patient revenue
    (map-set patient-revenue patient
      {
        total-earned: (+ (get total-earned current-patient-revenue) patient-payment),
        total-sales-count: (+ (get total-sales-count current-patient-revenue) u1),
        pending-withdrawal: (+ (get pending-withdrawal current-patient-revenue) patient-payment)
      }
    )

    ;; Update platform revenue
    (var-set platform-revenue (+ (var-get platform-revenue) platform-fee))

    ;; Grant data access
    (map-set data-access-rights
      { token-id: token-id, buyer: buyer }
      {
        access-granted: true,
        purchase-timestamp: stacks-block-height,
        access-duration: access-duration,
        access-type: access-type
      }
    )

    ;; Update health data record sales count
    (map-set health-data-records token-id
      (merge data-record { total-sales: (+ (get total-sales data-record) u1) })
    )

    (ok true)
  )
)

;; Transfer NFT ownership
(define-public (transfer-nft (token-id uint) (new-owner principal))
  (let (
    (current-owner (unwrap! (map-get? token-owners token-id) ERR-NOT-FOUND))
    (data-record (unwrap! (map-get? health-data-records token-id) ERR-NOT-FOUND))
  )
    (asserts! (is-eq tx-sender current-owner) ERR-NOT-AUTHORIZED)
    (asserts! (not (var-get contract-paused)) ERR-CONTRACT-PAUSED)

    ;; Transfer ownership
    (map-set token-owners token-id new-owner)

    ;; Update data record patient address
    (map-set health-data-records token-id
      (merge data-record { patient-address: new-owner })
    )

    (ok true)
  )
)

;; Update data pricing
(define-public (set-data-price (token-id uint) (new-price uint))
  (let (
    (owner (unwrap! (map-get? token-owners token-id) ERR-NOT-FOUND))
    (data-record (unwrap! (map-get? health-data-records token-id) ERR-NOT-FOUND))
    (category-info (unwrap! (get-category-info (get data-type data-record)) ERR-INVALID-DATA))
  )
    (asserts! (is-eq tx-sender owner) ERR-NOT-AUTHORIZED)
    (asserts! (not (var-get contract-paused)) ERR-CONTRACT-PAUSED)
    (asserts! (>= new-price (get min-price category-info)) ERR-INVALID-PRICE)
    (asserts! (<= new-price (get max-price category-info)) ERR-INVALID-PRICE)

    (map-set health-data-records token-id
      (merge data-record { access-price: new-price })
    )

    (ok true)
  )
)

;; Withdraw patient revenue
(define-public (claim-revenue)
  (let (
    (patient tx-sender)
    (revenue-data (get-patient-revenue patient))
    (pending-amount (get pending-withdrawal revenue-data))
  )
    (asserts! (> pending-amount u0) ERR-INSUFFICIENT-PAYMENT)
    (asserts! (not (var-get contract-paused)) ERR-CONTRACT-PAUSED)

    ;; Transfer STX to patient
    (try! (as-contract (stx-transfer? pending-amount tx-sender patient)))

    ;; Update patient revenue
    (map-set patient-revenue patient
      (merge revenue-data { pending-withdrawal: u0 })
    )

    (ok pending-amount)
  )
)

;; Deactivate data (pause sales)
(define-public (deactivate-data (token-id uint))
  (let (
    (owner (unwrap! (map-get? token-owners token-id) ERR-NOT-FOUND))
    (data-record (unwrap! (map-get? health-data-records token-id) ERR-NOT-FOUND))
  )
    (asserts! (is-eq tx-sender owner) ERR-NOT-AUTHORIZED)
    (asserts! (not (var-get contract-paused)) ERR-CONTRACT-PAUSED)

    (map-set health-data-records token-id
      (merge data-record { is-active: false })
    )

    (ok true)
  )
)

;; Reactivate data
(define-public (reactivate-data (token-id uint))
  (let (
    (owner (unwrap! (map-get? token-owners token-id) ERR-NOT-FOUND))
    (data-record (unwrap! (map-get? health-data-records token-id) ERR-NOT-FOUND))
  )
    (asserts! (is-eq tx-sender owner) ERR-NOT-AUTHORIZED)
    (asserts! (not (var-get contract-paused)) ERR-CONTRACT-PAUSED)

    (map-set health-data-records token-id
      (merge data-record { is-active: true })
    )

    (ok true)
  )
)

;; Admin functions (only contract owner)

;; Pause/unpause contract
(define-public (set-contract-paused (paused bool))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (var-set contract-paused paused)
    (ok paused)
  )
)

;; Update platform fee
(define-public (set-platform-fee (new-fee-percentage uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (<= new-fee-percentage u20) ERR-INVALID-PRICE) ;; Max 20% fee
    (var-set platform-fee-percentage new-fee-percentage)
    (ok new-fee-percentage)
  )
)

;; Withdraw platform revenue
(define-public (withdraw-platform-revenue)
  (let (
    (amount (var-get platform-revenue))
  )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (> amount u0) ERR-INSUFFICIENT-PAYMENT)

    (try! (as-contract (stx-transfer? amount tx-sender CONTRACT-OWNER)))
    (var-set platform-revenue u0)

    (ok amount)
  )
)

;; Add new data category
(define-public (add-data-category 
  (category (string-ascii 64))
  (min-price uint)
  (max-price uint)
)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (< min-price max-price) ERR-INVALID-PRICE)
    (asserts! (is-none (map-get? data-categories category)) ERR-ALREADY-EXISTS)

    (map-set data-categories category
      {
        category-active: true,
        min-price: min-price,
        max-price: max-price
      }
    )

    (ok true)
  )
)

;; Emergency functions

;; Emergency data removal (only by patient or admin)
(define-public (emergency-remove-data (token-id uint))
  (let (
    (owner (unwrap! (map-get? token-owners token-id) ERR-NOT-FOUND))
    (data-record (unwrap! (map-get? health-data-records token-id) ERR-NOT-FOUND))
  )
    (asserts! (or (is-eq tx-sender owner) (is-eq tx-sender CONTRACT-OWNER)) ERR-NOT-AUTHORIZED)

    ;; Deactivate the data permanently
    (map-set health-data-records token-id
      (merge data-record { is-active: false })
    )

    (ok true)
  )
)

;; title: health-data-nft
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

