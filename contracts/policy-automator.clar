;; Policy Automator - Decentralized Insurance Smart Contract
;; This contract manages parametric insurance policies with automated claims processing

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-POLICY-NOT-FOUND (err u101))
(define-constant ERR-INSUFFICIENT-PREMIUM (err u102))
(define-constant ERR-POLICY-EXPIRED (err u103))
(define-constant ERR-CLAIM-ALREADY-PROCESSED (err u104))
(define-constant ERR-INVALID-TRIGGER-VALUE (err u105))
(define-constant ERR-POLICY-NOT-ACTIVE (err u106))
(define-constant ERR-INSUFFICIENT-FUNDS (err u107))

;; Data Variables
(define-data-var policy-counter uint u0)
(define-data-var total-pool-funds uint u0)
(define-data-var oracle-address principal tx-sender)

;; Policy Structure
(define-map policies
  { policy-id: uint }
  {
    holder: principal,
    premium-amount: uint,
    coverage-amount: uint,
    trigger-condition: (string-ascii 50),
    trigger-threshold: uint,
    expiry-block: uint,
    is-active: bool,
    claim-processed: bool,
    created-block: uint
  }
)

;; Premium Payments
(define-map premium-payments
  { policy-id: uint }
  {
    total-paid: uint,
    last-payment-block: uint,
    payment-frequency: uint
  }
)

;; Claim Records
(define-map claims
  { policy-id: uint }
  {
    claim-amount: uint,
    trigger-data: uint,
    processed-block: uint,
    payout-recipient: principal
  }
)

;; Oracle Data Feed
(define-map oracle-data
  { data-key: (string-ascii 50) }
  {
    value: uint,
    timestamp: uint,
    reporter: principal
  }
)

;; Pool Contributions
(define-map pool-contributions
  { contributor: principal }
  { amount: uint }
)

;; Public Functions

;; Create a new parametric insurance policy
(define-public (create-policy 
  (premium-amount uint) 
  (coverage-amount uint) 
  (trigger-condition (string-ascii 50)) 
  (trigger-threshold uint)
  (duration-blocks uint))
  (let
    (
      (policy-id (+ (var-get policy-counter) u1))
      (expiry-block (+ stacks-block-height duration-blocks))
    )
    (asserts! (> premium-amount u0) ERR-INSUFFICIENT-PREMIUM)
    (asserts! (> coverage-amount u0) (err u108))
    (asserts! (> trigger-threshold u0) ERR-INVALID-TRIGGER-VALUE)
    
    ;; Transfer premium from policy holder
    (try! (stx-transfer? premium-amount tx-sender (as-contract tx-sender)))
    
    ;; Store policy details
    (map-set policies
      { policy-id: policy-id }
      {
        holder: tx-sender,
        premium-amount: premium-amount,
        coverage-amount: coverage-amount,
        trigger-condition: trigger-condition,
        trigger-threshold: trigger-threshold,
        expiry-block: expiry-block,
        is-active: true,
        claim-processed: false,
        created-block: stacks-block-height
      }
    )
    
    ;; Initialize premium payment tracking
    (map-set premium-payments
      { policy-id: policy-id }
      {
        total-paid: premium-amount,
        last-payment-block: stacks-block-height,
        payment-frequency: u144 ;; Daily payments (assuming 144 blocks per day)
      }
    )
    
    ;; Update policy counter and pool funds
    (var-set policy-counter policy-id)
    (var-set total-pool-funds (+ (var-get total-pool-funds) premium-amount))
    
    (ok policy-id)
  )
)

;; Process automatic claim based on oracle data
(define-public (process-claim (policy-id uint) (trigger-data uint))
  (let
    (
      (policy (unwrap! (map-get? policies { policy-id: policy-id }) ERR-POLICY-NOT-FOUND))
      (coverage-amount (get coverage-amount policy))
    )
    (asserts! (get is-active policy) ERR-POLICY-NOT-ACTIVE)
    (asserts! (not (get claim-processed policy)) ERR-CLAIM-ALREADY-PROCESSED)
    (asserts! (<= stacks-block-height (get expiry-block policy)) ERR-POLICY-EXPIRED)
    (asserts! (>= trigger-data (get trigger-threshold policy)) ERR-INVALID-TRIGGER-VALUE)
    (asserts! (>= (var-get total-pool-funds) coverage-amount) ERR-INSUFFICIENT-FUNDS)
    
    ;; Process payout
    (try! (as-contract (stx-transfer? coverage-amount tx-sender (get holder policy))))
    
    ;; Update policy status
    (map-set policies
      { policy-id: policy-id }
      (merge policy { claim-processed: true, is-active: false })
    )
    
    ;; Record claim details
    (map-set claims
      { policy-id: policy-id }
      {
        claim-amount: coverage-amount,
        trigger-data: trigger-data,
        processed-block: stacks-block-height,
        payout-recipient: (get holder policy)
      }
    )
    
    ;; Update total pool funds
    (var-set total-pool-funds (- (var-get total-pool-funds) coverage-amount))
    
    (ok coverage-amount)
  )
)

;; Update oracle data (restricted to oracle address)
(define-public (update-oracle-data (data-key (string-ascii 50)) (value uint))
  (begin
    (asserts! (is-eq tx-sender (var-get oracle-address)) ERR-NOT-AUTHORIZED)
    
    (map-set oracle-data
      { data-key: data-key }
      {
        value: value,
        timestamp: stacks-block-height,
        reporter: tx-sender
      }
    )
    
    (ok true)
  )
)

;; Make additional premium payment
(define-public (pay-premium (policy-id uint) (amount uint))
  (let
    (
      (policy (unwrap! (map-get? policies { policy-id: policy-id }) ERR-POLICY-NOT-FOUND))
      (payment-info (unwrap! (map-get? premium-payments { policy-id: policy-id }) ERR-POLICY-NOT-FOUND))
    )
    (asserts! (is-eq tx-sender (get holder policy)) ERR-NOT-AUTHORIZED)
    (asserts! (get is-active policy) ERR-POLICY-NOT-ACTIVE)
    (asserts! (> amount u0) ERR-INSUFFICIENT-PREMIUM)
    
    ;; Transfer premium payment
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    
    ;; Update payment tracking
    (map-set premium-payments
      { policy-id: policy-id }
      (merge payment-info 
        {
          total-paid: (+ (get total-paid payment-info) amount),
          last-payment-block: stacks-block-height
        }
      )
    )
    
    ;; Update pool funds
    (var-set total-pool-funds (+ (var-get total-pool-funds) amount))
    
    (ok true)
  )
)

;; Cancel policy (only before any claims)
(define-public (cancel-policy (policy-id uint))
  (let
    (
      (policy (unwrap! (map-get? policies { policy-id: policy-id }) ERR-POLICY-NOT-FOUND))
      (payment-info (unwrap! (map-get? premium-payments { policy-id: policy-id }) ERR-POLICY-NOT-FOUND))
      (refund-amount (/ (get total-paid payment-info) u2)) ;; 50% refund
    )
    (asserts! (is-eq tx-sender (get holder policy)) ERR-NOT-AUTHORIZED)
    (asserts! (get is-active policy) ERR-POLICY-NOT-ACTIVE)
    (asserts! (not (get claim-processed policy)) ERR-CLAIM-ALREADY-PROCESSED)
    
    ;; Process refund
    (try! (as-contract (stx-transfer? refund-amount tx-sender (get holder policy))))
    
    ;; Deactivate policy
    (map-set policies
      { policy-id: policy-id }
      (merge policy { is-active: false })
    )
    
    ;; Update pool funds
    (var-set total-pool-funds (- (var-get total-pool-funds) refund-amount))
    
    (ok refund-amount)
  )
)

;; Admin function to contribute to insurance pool
(define-public (contribute-to-pool (amount uint))
  (begin
    (asserts! (> amount u0) (err u109))
    
    ;; Transfer contribution
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    
    ;; Track contribution
    (map-set pool-contributions
      { contributor: tx-sender }
      { amount: (+ (default-to u0 (get amount (map-get? pool-contributions { contributor: tx-sender }))) amount) }
    )
    
    ;; Update total pool
    (var-set total-pool-funds (+ (var-get total-pool-funds) amount))
    
    (ok true)
  )
)

;; Admin functions

;; Set new oracle address (only contract owner)
(define-public (set-oracle-address (new-oracle principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (var-set oracle-address new-oracle)
    (ok true)
  )
)

;; Read-only functions

;; Get policy details
(define-read-only (get-policy (policy-id uint))
  (map-get? policies { policy-id: policy-id })
)

;; Get premium payment information
(define-read-only (get-payment-info (policy-id uint))
  (map-get? premium-payments { policy-id: policy-id })
)

;; Get claim details
(define-read-only (get-claim (policy-id uint))
  (map-get? claims { policy-id: policy-id })
)

;; Get oracle data
(define-read-only (get-oracle-data (data-key (string-ascii 50)))
  (map-get? oracle-data { data-key: data-key })
)

;; Get current policy counter
(define-read-only (get-policy-counter)
  (var-get policy-counter)
)

;; Get total pool funds
(define-read-only (get-pool-funds)
  (var-get total-pool-funds)
)

;; Get oracle address
(define-read-only (get-oracle-address)
  (var-get oracle-address)
)

;; Check if policy is eligible for claim
(define-read-only (check-claim-eligibility (policy-id uint) (current-trigger-value uint))
  (match (map-get? policies { policy-id: policy-id })
    policy
    (and
      (get is-active policy)
      (not (get claim-processed policy))
      (<= stacks-block-height (get expiry-block policy))
      (>= current-trigger-value (get trigger-threshold policy))
    )
    false
  )
)

;; Get policy holder's active policies count
(define-read-only (get-holder-policy-count (holder principal))
  (let
    (
      (counter (var-get policy-counter))
    )
    ;; This is a simplified implementation
    ;; In a production environment, you'd maintain a separate map for this
    counter
  )
)

;; title: policy-automator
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

