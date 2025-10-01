;; Risk Assessment - Insurance Risk Calculation Smart Contract
;; This contract handles risk scoring and premium calculation for insurance policies

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u200))
(define-constant ERR-INVALID-RISK-SCORE (err u201))
(define-constant ERR-INVALID-PARAMETERS (err u202))
(define-constant ERR-RISK-MODEL-NOT-FOUND (err u203))
(define-constant ERR-INSUFFICIENT-DATA (err u204))

;; Risk scoring constants
(define-constant MIN-RISK-SCORE u1)
(define-constant MAX-RISK-SCORE u100)
(define-constant BASE-PREMIUM-RATE u1000) ;; Base rate in basis points (10%)

;; Data Variables
(define-data-var risk-model-counter uint u0)
(define-data-var assessment-counter uint u0)

;; Risk Models Structure
(define-map risk-models
  { model-id: uint }
  {
    name: (string-ascii 50),
    category: (string-ascii 30),
    base-rate: uint,
    risk-multiplier: uint,
    min-coverage: uint,
    max-coverage: uint,
    created-by: principal,
    is-active: bool
  }
)

;; Historical Risk Data
(define-map historical-data
  { data-key: (string-ascii 50) }
  {
    average-claims: uint,
    total-policies: uint,
    claim-frequency: uint,
    severity-score: uint,
    last-updated: uint
  }
)

;; Risk Assessments
(define-map risk-assessments
  { assessment-id: uint }
  {
    subject: principal,
    risk-score: uint,
    premium-rate: uint,
    coverage-limit: uint,
    assessment-date: uint,
    model-used: uint,
    assessor: principal,
    validity-period: uint
  }
)

;; Risk Factors
(define-map risk-factors
  { factor-name: (string-ascii 30) }
  {
    weight: uint,
    min-value: uint,
    max-value: uint,
    impact-type: (string-ascii 20) ;; "positive" or "negative"
  }
)

;; Subject Risk Profiles
(define-map risk-profiles
  { subject: principal }
  {
    overall-score: uint,
    last-assessment: uint,
    claim-history: uint,
    risk-category: (string-ascii 20),
    premium-modifier: uint
  }
)

;; Public Functions

;; Create a new risk assessment model
(define-public (create-risk-model 
  (name (string-ascii 50))
  (category (string-ascii 30))
  (base-rate uint)
  (risk-multiplier uint)
  (min-coverage uint)
  (max-coverage uint))
  (let
    (
      (model-id (+ (var-get risk-model-counter) u1))
    )
    (asserts! (> base-rate u0) ERR-INVALID-PARAMETERS)
    (asserts! (> risk-multiplier u0) ERR-INVALID-PARAMETERS)
    (asserts! (< min-coverage max-coverage) ERR-INVALID-PARAMETERS)
    
    ;; Store risk model
    (map-set risk-models
      { model-id: model-id }
      {
        name: name,
        category: category,
        base-rate: base-rate,
        risk-multiplier: risk-multiplier,
        min-coverage: min-coverage,
        max-coverage: max-coverage,
        created-by: tx-sender,
        is-active: true
      }
    )
    
    ;; Update counter
    (var-set risk-model-counter model-id)
    
    (ok model-id)
  )
)

;; Perform risk assessment for a subject
(define-public (assess-risk 
  (subject principal)
  (model-id uint)
  (risk-factors-data (list 10 uint))
  (coverage-amount uint))
  (let
    (
      (model (unwrap! (map-get? risk-models { model-id: model-id }) ERR-RISK-MODEL-NOT-FOUND))
      (assessment-id (+ (var-get assessment-counter) u1))
      (base-score (calculate-base-risk-score risk-factors-data))
      (adjusted-score (adjust-risk-score subject base-score))
      (premium-rate (calculate-premium-rate adjusted-score (get base-rate model)))
      (coverage-limit (if (<= coverage-amount (get max-coverage model)) coverage-amount (get max-coverage model)))
    )
    (asserts! (get is-active model) ERR-RISK-MODEL-NOT-FOUND)
    (asserts! (>= coverage-amount (get min-coverage model)) ERR-INVALID-PARAMETERS)
    (asserts! (and (>= adjusted-score MIN-RISK-SCORE) (<= adjusted-score MAX-RISK-SCORE)) ERR-INVALID-RISK-SCORE)
    
    ;; Store assessment
    (map-set risk-assessments
      { assessment-id: assessment-id }
      {
        subject: subject,
        risk-score: adjusted-score,
        premium-rate: premium-rate,
        coverage-limit: coverage-limit,
        assessment-date: stacks-block-height,
        model-used: model-id,
        assessor: tx-sender,
        validity-period: u2160 ;; Valid for approximately 15 days
      }
    )
    
    ;; Update subject's risk profile
    (update-risk-profile subject adjusted-score)
    
    ;; Update counter
    (var-set assessment-counter assessment-id)
    
    (ok assessment-id)
  )
)

;; Update historical risk data
(define-public (update-historical-data 
  (data-key (string-ascii 50))
  (average-claims uint)
  (total-policies uint)
  (claim-frequency uint)
  (severity-score uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    
    (map-set historical-data
      { data-key: data-key }
      {
        average-claims: average-claims,
        total-policies: total-policies,
        claim-frequency: claim-frequency,
        severity-score: severity-score,
        last-updated: stacks-block-height
      }
    )
    
    (ok true)
  )
)

;; Define risk factors
(define-public (define-risk-factor 
  (factor-name (string-ascii 30))
  (weight uint)
  (min-value uint)
  (max-value uint)
  (impact-type (string-ascii 20)))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (> weight u0) ERR-INVALID-PARAMETERS)
    (asserts! (< min-value max-value) ERR-INVALID-PARAMETERS)
    
    (map-set risk-factors
      { factor-name: factor-name }
      {
        weight: weight,
        min-value: min-value,
        max-value: max-value,
        impact-type: impact-type
      }
    )
    
    (ok true)
  )
)

;; Update risk model status
(define-public (toggle-risk-model (model-id uint))
  (let
    (
      (model (unwrap! (map-get? risk-models { model-id: model-id }) ERR-RISK-MODEL-NOT-FOUND))
    )
    (asserts! (is-eq tx-sender (get created-by model)) ERR-NOT-AUTHORIZED)
    
    (map-set risk-models
      { model-id: model-id }
      (merge model { is-active: (not (get is-active model)) })
    )
    
    (ok true)
  )
)

;; Private Functions

;; Calculate base risk score from factors
(define-private (calculate-base-risk-score (factors (list 10 uint)))
  (fold calculate-weighted-score factors u50) ;; Start with neutral score of 50
)

;; Helper function for risk score calculation
(define-private (calculate-weighted-score (factor uint) (current-score uint))
  (let
    (
      ;; Simple scoring logic - in production, this would be more sophisticated
      (factor-impact (if (> factor u50) (- factor u50) (- u50 factor)))
      (adjusted-impact (/ (* factor-impact u2) u10)) ;; Scale the impact
    )
    (+ current-score adjusted-impact)
  )
)

;; Adjust risk score based on subject's history
(define-private (adjust-risk-score (subject principal) (base-score uint))
  (match (map-get? risk-profiles { subject: subject })
    profile
    (let
      (
        (history-modifier (get premium-modifier profile))
        (adjusted-score (+ base-score (/ (* base-score history-modifier) u100)))
      )
      (if (< adjusted-score MIN-RISK-SCORE) MIN-RISK-SCORE (if (> adjusted-score MAX-RISK-SCORE) MAX-RISK-SCORE adjusted-score))
    )
    base-score ;; If no history, use base score
  )
)

;; Calculate premium rate based on risk score
(define-private (calculate-premium-rate (risk-score uint) (base-rate uint))
  (let
    (
      ;; Premium increases with risk score
      (risk-multiplier (/ (* risk-score u150) u100)) ;; Risk score of 100 = 150% multiplier
      (calculated-rate (/ (* base-rate risk-multiplier) u100))
    )
    (if (> calculated-rate u100) calculated-rate u100) ;; Minimum 1% premium rate
  )
)

;; Update subject's risk profile
(define-private (update-risk-profile (subject principal) (new-score uint))
  (let
    (
      (existing-profile (default-to 
        {
          overall-score: u50,
          last-assessment: u0,
          claim-history: u0,
          risk-category: "medium",
          premium-modifier: u0
        }
        (map-get? risk-profiles { subject: subject })
      ))
      (risk-category (get-risk-category new-score))
      (modifier (calculate-premium-modifier new-score (get claim-history existing-profile)))
    )
    (map-set risk-profiles
      { subject: subject }
      {
        overall-score: new-score,
        last-assessment: stacks-block-height,
        claim-history: (get claim-history existing-profile),
        risk-category: risk-category,
        premium-modifier: modifier
      }
    )
    true
  )
)

;; Determine risk category based on score
(define-private (get-risk-category (score uint))
  (if (<= score u30)
    "low"
    (if (<= score u70)
      "medium"
      "high"
    )
  )
)

;; Calculate premium modifier based on risk and history
(define-private (calculate-premium-modifier (risk-score uint) (claim-history uint))
  (let
    (
      (base-modifier (/ (* risk-score u50) u100)) ;; 0-50% based on risk
      (history-penalty (/ (* claim-history u25) u10)) ;; Up to 25% penalty for claims
    )
    (+ base-modifier history-penalty)
  )
)

;; Read-only Functions

;; Get risk model details
(define-read-only (get-risk-model (model-id uint))
  (map-get? risk-models { model-id: model-id })
)

;; Get risk assessment
(define-read-only (get-assessment (assessment-id uint))
  (map-get? risk-assessments { assessment-id: assessment-id })
)

;; Get historical data
(define-read-only (get-historical-data (data-key (string-ascii 50)))
  (map-get? historical-data { data-key: data-key })
)

;; Get risk factor definition
(define-read-only (get-risk-factor (factor-name (string-ascii 30)))
  (map-get? risk-factors { factor-name: factor-name })
)

;; Get subject's risk profile
(define-read-only (get-risk-profile (subject principal))
  (map-get? risk-profiles { subject: subject })
)

;; Get current counters
(define-read-only (get-model-counter)
  (var-get risk-model-counter)
)

(define-read-only (get-assessment-counter)
  (var-get assessment-counter)
)

;; Calculate recommended premium for coverage amount
(define-read-only (calculate-premium (assessment-id uint) (coverage-amount uint))
  (match (map-get? risk-assessments { assessment-id: assessment-id })
    assessment
    (let
      (
        (premium-rate (get premium-rate assessment))
        (annual-premium (/ (* coverage-amount premium-rate) u10000)) ;; Convert basis points
      )
      (some annual-premium)
    )
    none
  )
)

;; Check if assessment is still valid
(define-read-only (is-assessment-valid (assessment-id uint))
  (match (map-get? risk-assessments { assessment-id: assessment-id })
    assessment
    (let
      (
        (assessment-date (get assessment-date assessment))
        (validity-period (get validity-period assessment))
        (expiry-block (+ assessment-date validity-period))
      )
      (<= stacks-block-height expiry-block)
    )
    false
  )
)

;; title: risk-assessment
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

