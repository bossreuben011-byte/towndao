;; TownDAO - Community Voice Tracking Contract
;; This contract manages community members, voice tokens, and participation tracking

;; Constants for community management
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-UNAUTHORIZED (err u100))
(define-constant ERR-NOT-FOUND (err u101))
(define-constant ERR-ALREADY-REGISTERED (err u102))
(define-constant ERR-INSUFFICIENT-BALANCE (err u103))
(define-constant ERR-INVALID-AMOUNT (err u104))
(define-constant ERR-INVALID-CONTRIBUTION (err u105))
(define-constant ERR-DELEGATION-FAILED (err u106))
(define-constant ERR-CANNOT-DELEGATE-TO-SELF (err u107))
(define-constant ERR-INVALID-HOURS (err u108))

;; Community configuration constants
(define-constant INITIAL-VOICE-TOKENS u1000) ;; Initial voice tokens for new members
(define-constant CONTRIBUTION-REWARD-RATE u10) ;; Voice tokens per hour contributed
(define-constant MINIMUM-CONTRIBUTION-HOURS u1) ;; Minimum hours for a valid contribution
(define-constant MAXIMUM-CONTRIBUTION-HOURS u168) ;; Maximum weekly hours (24*7)
(define-constant DELEGATION-MINIMUM u100) ;; Minimum tokens required for delegation

;; Data variables for community management
(define-data-var total-voice-tokens uint u0)
(define-data-var total-community-members uint u0)
(define-data-var total-community-hours uint u0)
(define-data-var community-administrator principal CONTRACT-OWNER)
(define-data-var next-contribution-id uint u1)

;; Member profile structure
(define-map community-members
  { member: principal }
  {
    name: (string-ascii 50),
    bio: (string-ascii 200),
    voice-balance: uint,
    delegated-tokens: uint,
    total-contributions: uint,
    total-hours-contributed: uint,
    registration-block: uint,
    last-activity-block: uint,
    reputation-score: uint,
    is-active: bool
  }
)

;; Community contribution tracking
(define-map contributions
  { member: principal, contribution-id: uint }
  {
    description: (string-ascii 200),
    hours: uint,
    reward-tokens: uint,
    contribution-block: uint,
    verified: bool,
    category: (string-ascii 30)
  }
)

;; Voice token delegation system
(define-map voice-delegations
  { delegator: principal, delegate: principal }
  {
    delegated-amount: uint,
    delegation-block: uint,
    active: bool
  }
)

;; Community reputation and recognition
(define-map member-recognition
  { member: principal }
  {
    total-votes-cast: uint,
    meetings-attended: uint,
    proposals-submitted: uint,
    community-endorsements: uint
  }
)

;; Pending contribution claims
(define-map pending-contributions
  { member: principal, contribution-id: uint }
  {
    description: (string-ascii 200),
    hours: uint,
    submit-block: uint,
    claimed: bool
  }
)

;; === PUBLIC FUNCTIONS ===

;; Register as a community member
(define-public (register-member (name (string-ascii 50)) (bio (string-ascii 200)))
  (let (
    (member tx-sender)
  )
    ;; Check if member is already registered
    (asserts! (is-none (map-get? community-members { member: member })) ERR-ALREADY-REGISTERED)
    
    ;; Register the member with initial voice tokens
    (map-set community-members
      { member: member }
      {
        name: name,
        bio: bio,
        voice-balance: INITIAL-VOICE-TOKENS,
        delegated-tokens: u0,
        total-contributions: u0,
        total-hours-contributed: u0,
        registration-block: stacks-block-height,
        last-activity-block: stacks-block-height,
        reputation-score: u100, ;; Starting reputation score
        is-active: true
      }
    )
    
    ;; Initialize member recognition
    (map-set member-recognition
      { member: member }
      {
        total-votes-cast: u0,
        meetings-attended: u0,
        proposals-submitted: u0,
        community-endorsements: u0
      }
    )
    
    ;; Update community statistics
    (var-set total-voice-tokens (+ (var-get total-voice-tokens) INITIAL-VOICE-TOKENS))
    (var-set total-community-members (+ (var-get total-community-members) u1))
    
    (ok true)
  )
)

;; Log a community contribution
(define-public (contribute-to-community 
  (description (string-ascii 200))
  (hours uint)
  (category (string-ascii 30))
)
  (let (
    (member tx-sender)
    (member-data (unwrap! (map-get? community-members { member: member }) ERR-NOT-FOUND))
    (contribution-id (var-get next-contribution-id))
    (reward-tokens (* hours CONTRIBUTION-REWARD-RATE))
  )
    ;; Validate contribution
    (asserts! (get is-active member-data) ERR-UNAUTHORIZED)
    (asserts! (>= hours MINIMUM-CONTRIBUTION-HOURS) ERR-INVALID-HOURS)
    (asserts! (<= hours MAXIMUM-CONTRIBUTION-HOURS) ERR-INVALID-HOURS)
    
    ;; Record the contribution as pending
    (map-set pending-contributions
      { member: member, contribution-id: contribution-id }
      {
        description: description,
        hours: hours,
        submit-block: stacks-block-height,
        claimed: false
      }
    )
    
    ;; Create contribution record
    (map-set contributions
      { member: member, contribution-id: contribution-id }
      {
        description: description,
        hours: hours,
        reward-tokens: reward-tokens,
        contribution-block: stacks-block-height,
        verified: false, ;; Requires community verification
        category: category
      }
    )
    
    ;; Update member activity
    (map-set community-members
      { member: member }
      (merge member-data {
        last-activity-block: stacks-block-height,
        total-contributions: (+ (get total-contributions member-data) u1)
      })
    )
    
    ;; Increment contribution ID counter
    (var-set next-contribution-id (+ contribution-id u1))
    
    (ok contribution-id)
  )
)

;; Claim rewards for verified contributions
(define-public (claim-contribution-rewards (contribution-id uint))
  (let (
    (member tx-sender)
    (member-data (unwrap! (map-get? community-members { member: member }) ERR-NOT-FOUND))
    (contribution-data (unwrap! (map-get? contributions { member: member, contribution-id: contribution-id }) ERR-NOT-FOUND))
    (pending-data (unwrap! (map-get? pending-contributions { member: member, contribution-id: contribution-id }) ERR-NOT-FOUND))
  )
    ;; Check if contribution is verified and not already claimed
    (asserts! (get verified contribution-data) ERR-UNAUTHORIZED)
    (asserts! (not (get claimed pending-data)) ERR-ALREADY-REGISTERED)
    
    ;; Award voice tokens and update member data
    (let (
      (reward-tokens (get reward-tokens contribution-data))
      (contribution-hours (get hours contribution-data))
      (new-voice-balance (+ (get voice-balance member-data) reward-tokens))
      (new-total-hours (+ (get total-hours-contributed member-data) contribution-hours))
    )
      ;; Update member balance and statistics
      (map-set community-members
        { member: member }
        (merge member-data {
          voice-balance: new-voice-balance,
          total-hours-contributed: new-total-hours,
          last-activity-block: stacks-block-height
        })
      )
      
      ;; Mark contribution as claimed
      (map-set pending-contributions
        { member: member, contribution-id: contribution-id }
        (merge pending-data { claimed: true })
      )
      
      ;; Update community totals
      (var-set total-voice-tokens (+ (var-get total-voice-tokens) reward-tokens))
      (var-set total-community-hours (+ (var-get total-community-hours) contribution-hours))
      
      (ok reward-tokens)
    )
  )
)

;; Delegate voice tokens to another member
(define-public (delegate-voice (delegate-to principal) (amount uint))
  (let (
    (delegator tx-sender)
    (delegator-data (unwrap! (map-get? community-members { member: delegator }) ERR-NOT-FOUND))
    (delegate-data (unwrap! (map-get? community-members { member: delegate-to }) ERR-NOT-FOUND))
  )
    ;; Validation checks
    (asserts! (not (is-eq delegator delegate-to)) ERR-CANNOT-DELEGATE-TO-SELF)
    (asserts! (>= (get voice-balance delegator-data) amount) ERR-INSUFFICIENT-BALANCE)
    (asserts! (>= amount DELEGATION-MINIMUM) ERR-INVALID-AMOUNT)
    (asserts! (get is-active delegator-data) ERR-UNAUTHORIZED)
    (asserts! (get is-active delegate-data) ERR-UNAUTHORIZED)
    
    ;; Create or update delegation
    (map-set voice-delegations
      { delegator: delegator, delegate: delegate-to }
      {
        delegated-amount: amount,
        delegation-block: stacks-block-height,
        active: true
      }
    )
    
    ;; Update delegator balance (remove delegated tokens)
    (map-set community-members
      { member: delegator }
      (merge delegator-data {
        voice-balance: (- (get voice-balance delegator-data) amount),
        last-activity-block: stacks-block-height
      })
    )
    
    ;; Update delegate's delegated tokens balance
    (map-set community-members
      { member: delegate-to }
      (merge delegate-data {
        delegated-tokens: (+ (get delegated-tokens delegate-data) amount)
      })
    )
    
    (ok true)
  )
)

;; Update member profile information
(define-public (update-member-profile (name (string-ascii 50)) (bio (string-ascii 200)))
  (let (
    (member tx-sender)
    (member-data (unwrap! (map-get? community-members { member: member }) ERR-NOT-FOUND))
  )
    ;; Update member profile
    (map-set community-members
      { member: member }
      (merge member-data {
        name: name,
        bio: bio,
        last-activity-block: stacks-block-height
      })
    )
    
    (ok true)
  )
)

;; Verify a community contribution (admin function)
(define-public (verify-contribution (member principal) (contribution-id uint))
  (let (
    (contribution-data (unwrap! (map-get? contributions { member: member, contribution-id: contribution-id }) ERR-NOT-FOUND))
  )
    ;; Only community administrator can verify contributions
    (asserts! (is-eq tx-sender (var-get community-administrator)) ERR-UNAUTHORIZED)
    (asserts! (not (get verified contribution-data)) ERR-ALREADY-REGISTERED)
    
    ;; Mark contribution as verified
    (map-set contributions
      { member: member, contribution-id: contribution-id }
      (merge contribution-data { verified: true })
    )
    
    (ok true)
  )
)

;; Revoke voice delegation
(define-public (revoke-delegation (delegate principal))
  (let (
    (delegator tx-sender)
    (delegator-data (unwrap! (map-get? community-members { member: delegator }) ERR-NOT-FOUND))
    (delegate-data (unwrap! (map-get? community-members { member: delegate }) ERR-NOT-FOUND))
    (delegation-data (unwrap! (map-get? voice-delegations { delegator: delegator, delegate: delegate }) ERR-NOT-FOUND))
  )
    ;; Check if delegation is active
    (asserts! (get active delegation-data) ERR-NOT-FOUND)
    
    (let (
      (delegated-amount (get delegated-amount delegation-data))
    )
      ;; Deactivate delegation
      (map-set voice-delegations
        { delegator: delegator, delegate: delegate }
        (merge delegation-data { active: false })
      )
      
      ;; Return tokens to delegator
      (map-set community-members
        { member: delegator }
        (merge delegator-data {
          voice-balance: (+ (get voice-balance delegator-data) delegated-amount),
          last-activity-block: stacks-block-height
        })
      )
      
      ;; Remove from delegate's delegated tokens
      (map-set community-members
        { member: delegate }
        (merge delegate-data {
          delegated-tokens: (- (get delegated-tokens delegate-data) delegated-amount)
        })
      )
      
      (ok delegated-amount)
    )
  )
)

;; === READ-ONLY FUNCTIONS ===

;; Get member information
(define-read-only (get-member-info (member principal))
  (map-get? community-members { member: member })
)

;; Get member's voice token balance (including delegated tokens)
(define-read-only (get-voice-balance (member principal))
  (match (map-get? community-members { member: member })
    member-data
      (ok (+ (get voice-balance member-data) (get delegated-tokens member-data)))
    ERR-NOT-FOUND
  )
)

;; Get community statistics
(define-read-only (get-community-stats)
  {
    total-members: (var-get total-community-members),
    total-voice-tokens: (var-get total-voice-tokens),
    total-community-hours: (var-get total-community-hours),
    administrator: (var-get community-administrator)
  }
)

;; Get contribution details
(define-read-only (get-contribution-info (member principal) (contribution-id uint))
  (map-get? contributions { member: member, contribution-id: contribution-id })
)

;; Get delegation information
(define-read-only (get-delegation-info (delegator principal) (delegate principal))
  (map-get? voice-delegations { delegator: delegator, delegate: delegate })
)

;; Get member recognition data
(define-read-only (get-member-recognition (member principal))
  (map-get? member-recognition { member: member })
)

;; Check if member is registered
(define-read-only (is-member-registered (member principal))
  (is-some (map-get? community-members { member: member }))
)

;; Get pending contribution status
(define-read-only (get-pending-contribution (member principal) (contribution-id uint))
  (map-get? pending-contributions { member: member, contribution-id: contribution-id })
)

;; Calculate member's total voting power (own + delegated tokens)
(define-read-only (get-total-voting-power (member principal))
  (match (map-get? community-members { member: member })
    member-data
      (ok (+ (get voice-balance member-data) (get delegated-tokens member-data)))
    ERR-NOT-FOUND
  )
)

;; title: community-voice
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

