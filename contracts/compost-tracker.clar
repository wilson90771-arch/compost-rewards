;; Compost Rewards System - Community Waste Sorting & Composting Initiative
;; Households earn tokens for verified compost contributions

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-authorized (err u101))
(define-constant err-already-registered (err u102))
(define-constant err-not-registered (err u103))
(define-constant err-invalid-weight (err u104))
(define-constant err-contribution-not-found (err u105))
(define-constant err-already-verified (err u106))
(define-constant err-not-verifier (err u107))
(define-constant err-insufficient-balance (err u108))
(define-constant err-invalid-contribution-status (err u109))
(define-constant err-verifier-already-exists (err u110))
(define-constant err-verifier-not-found (err u111))
(define-constant err-invalid-reward-rate (err u112))
(define-constant err-contribution-already-claimed (err u113))
(define-constant err-contribution-not-verified (err u114))

;; Contribution status constants
(define-constant status-pending u1)
(define-constant status-verified u2)
(define-constant status-rejected u3)
(define-constant status-claimed u4)

;; Data Variables
(define-data-var reward-rate-per-kg uint u10) ;; 10 tokens per kg
(define-data-var min-contribution-weight uint u1) ;; minimum 1 kg
(define-data-var total-compost-collected uint u0)
(define-data-var total-households uint u0)
(define-data-var total-contributions uint u0)
(define-data-var total-rewards-distributed uint u0)
(define-data-var contribution-counter uint u0)

;; Data Maps
(define-map households
  principal
  {
    registered: bool,
    total-contributions: uint,
    total-weight-contributed: uint,
    total-rewards-earned: uint,
    registration-block: uint,
    is-active: bool
  }
)

(define-map contributions
  uint
  {
    household: principal,
    weight-kg: uint,
    submission-block: uint,
    verification-block: uint,
    verifier: (optional principal),
    status: uint,
    reward-amount: uint,
    notes: (string-ascii 256),
    claimed: bool
  }
)

(define-map verifiers
  principal
  {
    authorized: bool,
    total-verifications: uint,
    authorization-block: uint,
    is-active: bool
  }
)

(define-map reward-balances
  principal
  uint
)

(define-map household-contributions
  { household: principal, contribution-id: uint }
  bool
)

;; Private Functions
(define-private (calculate-reward (weight uint))
  (* weight (var-get reward-rate-per-kg))
)

;; Read-Only Functions
(define-read-only (get-household-info (household principal))
  (map-get? households household)
)

(define-read-only (get-contribution-info (contribution-id uint))
  (map-get? contributions contribution-id)
)

(define-read-only (get-verifier-info (verifier principal))
  (map-get? verifiers verifier)
)

(define-read-only (get-reward-balance (household principal))
  (default-to u0 (map-get? reward-balances household))
)

(define-read-only (get-reward-rate)
  (var-get reward-rate-per-kg)
)

(define-read-only (get-min-contribution-weight)
  (var-get min-contribution-weight)
)

(define-read-only (get-total-compost-collected)
  (var-get total-compost-collected)
)

(define-read-only (get-total-households)
  (var-get total-households)
)

(define-read-only (get-total-contributions)
  (var-get total-contributions)
)

(define-read-only (get-total-rewards-distributed)
  (var-get total-rewards-distributed)
)

(define-read-only (get-contribution-counter)
  (var-get contribution-counter)
)

(define-read-only (is-household-registered (household principal))
  (match (map-get? households household)
    household-data (get registered household-data)
    false
  )
)

(define-read-only (is-verifier-authorized (verifier principal))
  (match (map-get? verifiers verifier)
    verifier-data (and (get authorized verifier-data) (get is-active verifier-data))
    false
  )
)

(define-read-only (get-household-contribution-count (household principal))
  (match (map-get? households household)
    household-data (get total-contributions household-data)
    u0
  )
)

(define-read-only (get-household-total-weight (household principal))
  (match (map-get? households household)
    household-data (get total-weight-contributed household-data)
    u0
  )
)

(define-read-only (get-system-statistics)
  {
    total-compost: (var-get total-compost-collected),
    total-households: (var-get total-households),
    total-contributions: (var-get total-contributions),
    total-rewards: (var-get total-rewards-distributed),
    reward-rate: (var-get reward-rate-per-kg),
    min-weight: (var-get min-contribution-weight)
  }
)

;; Public Functions
(define-public (register-household)
  (let
    (
      (caller tx-sender)
      (existing-household (map-get? households caller))
    )
    (asserts! (is-none existing-household) err-already-registered)
    (map-set households caller
      {
        registered: true,
        total-contributions: u0,
        total-weight-contributed: u0,
        total-rewards-earned: u0,
        registration-block: stacks-block-height,
        is-active: true
      }
    )
    (var-set total-households (+ (var-get total-households) u1))
    (ok true)
  )
)

(define-public (submit-contribution (weight-kg uint) (notes (string-ascii 256)))
  (let
    (
      (caller tx-sender)
      (household-data (unwrap! (map-get? households caller) err-not-registered))
      (new-contribution-id (+ (var-get contribution-counter) u1))
    )
    (asserts! (get is-active household-data) err-not-authorized)
    (asserts! (>= weight-kg (var-get min-contribution-weight)) err-invalid-weight)
    
    (map-set contributions new-contribution-id
      {
        household: caller,
        weight-kg: weight-kg,
        submission-block: stacks-block-height,
        verification-block: u0,
        verifier: none,
        status: status-pending,
        reward-amount: u0,
        notes: notes,
        claimed: false
      }
    )
    
    (map-set household-contributions
      { household: caller, contribution-id: new-contribution-id }
      true
    )
    
    (map-set households caller
      (merge household-data
        { total-contributions: (+ (get total-contributions household-data) u1) }
      )
    )
    
    (var-set contribution-counter new-contribution-id)
    (var-set total-contributions (+ (var-get total-contributions) u1))
    
    (ok new-contribution-id)
  )
)

(define-public (verify-contribution (contribution-id uint) (approved bool))
  (let
    (
      (caller tx-sender)
      (verifier-data (unwrap! (map-get? verifiers caller) err-not-verifier))
      (contribution-data (unwrap! (map-get? contributions contribution-id) err-contribution-not-found))
      (household-addr (get household contribution-data))
      (household-data (unwrap! (map-get? households household-addr) err-not-registered))
      (weight (get weight-kg contribution-data))
      (reward (calculate-reward weight))
      (new-status (if approved status-verified status-rejected))
    )
    (asserts! (get is-active verifier-data) err-not-authorized)
    (asserts! (get authorized verifier-data) err-not-verifier)
    (asserts! (is-eq (get status contribution-data) status-pending) err-already-verified)
    
    (if approved
      (begin
        (map-set contributions contribution-id
          (merge contribution-data
            {
              status: new-status,
              verification-block: stacks-block-height,
              verifier: (some caller),
              reward-amount: reward
            }
          )
        )
        
        (map-set households household-addr
          (merge household-data
            {
              total-weight-contributed: (+ (get total-weight-contributed household-data) weight),
              total-rewards-earned: (+ (get total-rewards-earned household-data) reward)
            }
          )
        )
        
        (map-set reward-balances household-addr
          (+ (get-reward-balance household-addr) reward)
        )
        
        (var-set total-compost-collected (+ (var-get total-compost-collected) weight))
        (var-set total-rewards-distributed (+ (var-get total-rewards-distributed) reward))
      )
      (map-set contributions contribution-id
        (merge contribution-data
          {
            status: new-status,
            verification-block: stacks-block-height,
            verifier: (some caller)
          }
        )
      )
    )
    
    (map-set verifiers caller
      (merge verifier-data
        { total-verifications: (+ (get total-verifications verifier-data) u1) }
      )
    )
    
    (ok true)
  )
)

(define-public (claim-rewards)
  (let
    (
      (caller tx-sender)
      (balance (get-reward-balance caller))
    )
    (asserts! (> balance u0) err-insufficient-balance)
    (map-set reward-balances caller u0)
    (ok balance)
  )
)

(define-public (add-verifier (verifier principal))
  (let
    (
      (existing-verifier (map-get? verifiers verifier))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-none existing-verifier) err-verifier-already-exists)
    
    (map-set verifiers verifier
      {
        authorized: true,
        total-verifications: u0,
        authorization-block: stacks-block-height,
        is-active: true
      }
    )
    (ok true)
  )
)

(define-public (remove-verifier (verifier principal))
  (let
    (
      (verifier-data (unwrap! (map-get? verifiers verifier) err-verifier-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set verifiers verifier
      (merge verifier-data { is-active: false })
    )
    (ok true)
  )
)

(define-public (update-reward-rate (new-rate uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> new-rate u0) err-invalid-reward-rate)
    (var-set reward-rate-per-kg new-rate)
    (ok true)
  )
)

(define-public (update-min-contribution-weight (new-weight uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> new-weight u0) err-invalid-weight)
    (var-set min-contribution-weight new-weight)
    (ok true)
  )
)

(define-public (deactivate-household (household principal))
  (let
    (
      (household-data (unwrap! (map-get? households household) err-not-registered))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set households household
      (merge household-data { is-active: false })
    )
    (ok true)
  )
)

(define-public (reactivate-household (household principal))
  (let
    (
      (household-data (unwrap! (map-get? households household) err-not-registered))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set households household
      (merge household-data { is-active: true })
    )
    (ok true)
  )
)

;; title: compost-tracker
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

