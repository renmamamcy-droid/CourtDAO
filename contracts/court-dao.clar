;; CourtDAO - Decentralized Judiciary DAO Smart Contract
;; A transparent arbitration system with decentralized voting

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-amount (err u103))
(define-constant err-case-closed (err u104))
(define-constant err-already-voted (err u105))
(define-constant err-judge-not-registered (err u106))
(define-constant err-insufficient-fee (err u107))
(define-constant err-case-not-ready (err u108))
(define-constant err-invalid-case-id (err u109))

;; Minimum fee required to submit a case (1 STX)
(define-constant min-case-fee u1000000)

;; Case status enumeration
(define-constant status-open u0)
(define-constant status-voting u1)
(define-constant status-closed u2)

;; Data Variables
(define-data-var next-case-id uint u1)
(define-data-var next-judge-id uint u1)
(define-data-var total-judges uint u0)
(define-data-var min-judges-required uint u3)

;; Data Maps

;; Case information storage
(define-map cases 
  { case-id: uint }
  {
    plaintiff: principal,
    defendant: principal,
    title: (string-utf8 100),
    description: (string-utf8 500),
    evidence: (string-utf8 500),
    fee-amount: uint,
    status: uint,
    votes-for: uint,
    votes-against: uint,
    total-votes: uint,
    created-at: uint,
    finalized-at: (optional uint)
  }
)

;; Judge registry
(define-map judges 
  { judge-id: uint }
  {
    address: principal,
    name: (string-utf8 50),
    qualifications: (string-utf8 200),
    cases-judged: uint,
    reputation-score: uint,
    active: bool,
    registered-at: uint
  }
)

;; Judge address to ID mapping
(define-map judge-addresses
  { address: principal }
  { judge-id: uint }
)

;; Individual votes on cases
(define-map case-votes
  { case-id: uint, judge-id: uint }
  {
    vote: bool,
    reasoning: (string-utf8 200),
    voted-at: uint
  }
)

;; Judge participation in cases
(define-map judge-case-participation
  { judge-id: uint, case-id: uint }
  { participated: bool }
)

;; Case evidence entries
(define-map case-evidence
  { case-id: uint, evidence-id: uint }
  {
    submitted-by: principal,
    evidence-type: (string-utf8 50),
    evidence-data: (string-utf8 500),
    timestamp: uint
  }
)

;; Read-only functions

;; Get case information
(define-read-only (get-case-info (case-id uint))
  (map-get? cases { case-id: case-id })
)

;; Get judge information by ID
(define-read-only (get-judge-info (judge-id uint))
  (map-get? judges { judge-id: judge-id })
)

;; Get judge information by address
(define-read-only (get-judge-by-address (address principal))
  (match (map-get? judge-addresses { address: address })
    judge-data (map-get? judges { judge-id: (get judge-id judge-data) })
    none
  )
)

;; Get vote information
(define-read-only (get-vote-info (case-id uint) (judge-id uint))
  (map-get? case-votes { case-id: case-id, judge-id: judge-id })
)

;; Get current case ID counter
(define-read-only (get-next-case-id)
  (var-get next-case-id)
)

;; Get current judge ID counter
(define-read-only (get-next-judge-id)
  (var-get next-judge-id)
)

;; Get total number of judges
(define-read-only (get-total-judges)
  (var-get total-judges)
)

;; Check if address is a registered judge
(define-read-only (is-registered-judge (address principal))
  (match (map-get? judge-addresses { address: address })
    judge-data 
      (match (map-get? judges { judge-id: (get judge-id judge-data) })
        judge-info (get active judge-info)
        false
      )
    false
  )
)

;; Get case status
(define-read-only (get-case-status (case-id uint))
  (match (map-get? cases { case-id: case-id })
    case-info (ok (get status case-info))
    (err err-not-found)
  )
)

;; Check if judge has voted on a case
(define-read-only (has-judge-voted (case-id uint) (judge-id uint))
  (is-some (map-get? case-votes { case-id: case-id, judge-id: judge-id }))
)

;; Get minimum fee required
(define-read-only (get-min-case-fee)
  min-case-fee
)

;; Public functions

;; Register as a judge
(define-public (register-judge (name (string-utf8 50)) (qualifications (string-utf8 200)))
  (let (
    (judge-id (var-get next-judge-id))
    (caller tx-sender)
  )
    ;; Check if already registered
    (asserts! (is-none (map-get? judge-addresses { address: caller })) (err err-unauthorized))
    
    ;; Store judge information
    (map-set judges 
      { judge-id: judge-id }
      {
        address: caller,
        name: name,
        qualifications: qualifications,
        cases-judged: u0,
        reputation-score: u100, ;; Start with base reputation
        active: true,
        registered-at: stacks-block-height
      }
    )
    
    ;; Map address to judge ID
    (map-set judge-addresses 
      { address: caller }
      { judge-id: judge-id }
    )
    
    ;; Update counters
    (var-set next-judge-id (+ judge-id u1))
    (var-set total-judges (+ (var-get total-judges) u1))
    
    (ok judge-id)
  )
)

;; Submit a new case for arbitration
(define-public (submit-case 
  (defendant principal)
  (title (string-utf8 100))
  (description (string-utf8 500))
  (evidence (string-utf8 500))
  (fee-amount uint)
)
  (let (
    (case-id (var-get next-case-id))
    (caller tx-sender)
  )
    ;; Validate fee amount
    (asserts! (>= fee-amount min-case-fee) (err err-insufficient-fee))
    
    ;; Transfer fee to contract
    (unwrap! (stx-transfer? fee-amount caller (as-contract tx-sender)) (err err-invalid-amount))
    
    ;; Store case information
    (map-set cases 
      { case-id: case-id }
      {
        plaintiff: caller,
        defendant: defendant,
        title: title,
        description: description,
        evidence: evidence,
        fee-amount: fee-amount,
        status: status-open,
        votes-for: u0,
        votes-against: u0,
        total-votes: u0,
        created-at: stacks-block-height,
        finalized-at: none
      }
    )
    
    ;; Update case counter
    (var-set next-case-id (+ case-id u1))
    
    (ok case-id)
  )
)

;; Cast a vote on a case (judges only)
(define-public (cast-vote (case-id uint) (vote bool) (reasoning (string-utf8 200)))
  (let (
    (caller tx-sender)
    (judge-data (unwrap! (map-get? judge-addresses { address: caller }) (err err-judge-not-registered)))
    (judge-id (get judge-id judge-data))
    (case-info (unwrap! (map-get? cases { case-id: case-id }) (err err-not-found)))
  )
    ;; Verify judge is registered and active
    (asserts! (is-registered-judge caller) (err err-judge-not-registered))
    
    ;; Verify case is in voting status or open
    (asserts! (or (is-eq (get status case-info) status-open) 
                  (is-eq (get status case-info) status-voting)) 
              (err err-case-closed))
    
    ;; Check if judge has already voted
    (asserts! (not (has-judge-voted case-id judge-id)) (err err-already-voted))
    
    ;; Record the vote
    (map-set case-votes
      { case-id: case-id, judge-id: judge-id }
      {
        vote: vote,
        reasoning: reasoning,
        voted-at: stacks-block-height
      }
    )
    
    ;; Update case vote counts
    (let (
      (new-total-votes (+ (get total-votes case-info) u1))
      (new-votes-for (if vote (+ (get votes-for case-info) u1) (get votes-for case-info)))
      (new-votes-against (if (not vote) (+ (get votes-against case-info) u1) (get votes-against case-info)))
    )
      (map-set cases 
        { case-id: case-id }
        (merge case-info {
          votes-for: new-votes-for,
          votes-against: new-votes-against,
          total-votes: new-total-votes,
          status: status-voting
        })
      )
      
      ;; Update judge statistics
      (match (map-get? judges { judge-id: judge-id })
        judge-info
          (map-set judges 
            { judge-id: judge-id }
            (merge judge-info {
              cases-judged: (+ (get cases-judged judge-info) u1)
            })
          )
        false
      )
    )
    
    (ok true)
  )
)

;; Finalize a case based on voting results
(define-public (finalize-case (case-id uint))
  (let (
    (case-info (unwrap! (map-get? cases { case-id: case-id }) (err err-not-found)))
    (votes-for (get votes-for case-info))
    (votes-against (get votes-against case-info))
    (total-votes (get total-votes case-info))
    (min-votes-required (var-get min-judges-required))
  )
    ;; Verify case is not already closed
    (asserts! (not (is-eq (get status case-info) status-closed)) (err err-case-closed))
    
    ;; Verify minimum votes received
    (asserts! (>= total-votes min-votes-required) (err err-case-not-ready))
    
    ;; Update case status to closed
    (map-set cases
      { case-id: case-id }
      (merge case-info {
        status: status-closed,
        finalized-at: (some stacks-block-height)
      })
    )
    
    ;; Distribute fees to voting judges
    (try! (distribute-judge-fees case-id))
    
    (ok {
      case-id: case-id,
      verdict: (> votes-for votes-against),
      votes-for: votes-for,
      votes-against: votes-against,
      total-votes: total-votes
    })
  )
)

;; Add additional evidence to a case
(define-public (add-evidence 
  (case-id uint) 
  (evidence-type (string-utf8 50)) 
  (evidence-data (string-utf8 500))
)
  (let (
    (case-info (unwrap! (map-get? cases { case-id: case-id }) (err err-not-found)))
    (caller tx-sender)
    (evidence-id u1) ;; Simplified evidence ID for this implementation
  )
    ;; Verify case is not closed
    (asserts! (not (is-eq (get status case-info) status-closed)) (err err-case-closed))
    
    ;; Verify caller is plaintiff or defendant
    (asserts! (or (is-eq caller (get plaintiff case-info)) 
                  (is-eq caller (get defendant case-info))) 
              (err err-unauthorized))
    
    ;; Store evidence
    (map-set case-evidence
      { case-id: case-id, evidence-id: evidence-id }
      {
        submitted-by: caller,
        evidence-type: evidence-type,
        evidence-data: evidence-data,
        timestamp: stacks-block-height
      }
    )
    
    (ok evidence-id)
  )
)

;; Update judge status (owner only)
(define-public (update-judge-status (judge-id uint) (active bool))
  (let (
    (judge-info (unwrap! (map-get? judges { judge-id: judge-id }) (err err-not-found)))
  )
    ;; Only contract owner can update judge status
    (asserts! (is-eq tx-sender contract-owner) (err err-owner-only))
    
    ;; Update judge active status
    (map-set judges
      { judge-id: judge-id }
      (merge judge-info { active: active })
    )
    
    (ok true)
  )
)

;; Private functions

;; Distribute fees to judges who voted on a case
(define-private (distribute-judge-fees (case-id uint))
  (let (
    (case-info (unwrap! (map-get? cases { case-id: case-id }) (err err-not-found)))
    (total-fee (get fee-amount case-info))
    (total-votes (get total-votes case-info))
    (fee-per-judge (if (> total-votes u0) (/ total-fee total-votes) u0))
  )
    (if (> fee-per-judge u0)
      (begin
        ;; In a real implementation, we would iterate through all voting judges
        ;; For simplicity, this is a placeholder for fee distribution logic
        (ok true)
      )
      (ok true)
    )
  )
)

;; Emergency functions (owner only)

;; Emergency pause (owner only)
(define-public (emergency-pause-case (case-id uint))
  (let (
    (case-info (unwrap! (map-get? cases { case-id: case-id }) (err err-not-found)))
  )
    (asserts! (is-eq tx-sender contract-owner) (err err-owner-only))
    
    (map-set cases
      { case-id: case-id }
      (merge case-info { status: status-closed })
    )
    
    (ok true)
  )
)

;; Update minimum judges required (owner only)
(define-public (set-min-judges-required (min-judges uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) (err err-owner-only))
    (var-set min-judges-required min-judges)
    (ok true)
  )
)

;; Get contract statistics
(define-read-only (get-contract-stats)
  {
    total-cases: (- (var-get next-case-id) u1),
    total-judges: (var-get total-judges),
    min-judges-required: (var-get min-judges-required),
    min-case-fee: min-case-fee
  }
)

;; title: court-dao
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

