;; TownDAO - Townhall Governance Contract
;; This contract manages townhall meetings, proposals, voting, and decision tracking

;; Constants for governance management
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-UNAUTHORIZED (err u200))
(define-constant ERR-NOT-FOUND (err u201))
(define-constant ERR-MEETING-NOT-ACTIVE (err u202))
(define-constant ERR-ALREADY-VOTED (err u203))
(define-constant ERR-INSUFFICIENT-VOTING-POWER (err u204))
(define-constant ERR-PROPOSAL-CLOSED (err u205))
(define-constant ERR-QUORUM-NOT-MET (err u206))
(define-constant ERR-INVALID-TIME (err u207))
(define-constant ERR-ALREADY-ATTENDED (err u208))
(define-constant ERR-MEETING-ENDED (err u209))

;; Governance configuration constants
(define-constant MINIMUM-VOTING-POWER u100) ;; Minimum tokens required to vote
(define-constant QUORUM-PERCENTAGE u2500) ;; 25% quorum requirement (basis points)
(define-constant VOTING-PERIOD-BLOCKS u10080) ;; ~1 week voting period
(define-constant PROPOSAL-SUBMISSION-PERIOD u1440) ;; ~1 day for proposal submission
(define-constant ATTENDANCE-REWARD u50) ;; Voice tokens for meeting attendance

;; Data variables for governance management
(define-data-var total-meetings uint u0)
(define-data-var total-proposals uint u0)
(define-data-var governance-administrator principal CONTRACT-OWNER)
(define-data-var next-meeting-id uint u1)
(define-data-var next-proposal-id uint u1)

;; Proposal types enumeration
(define-constant PROPOSAL-TYPE-POLICY u1)
(define-constant PROPOSAL-TYPE-BUDGET u2)
(define-constant PROPOSAL-TYPE-INFRASTRUCTURE u3)
(define-constant PROPOSAL-TYPE-EMERGENCY u4)

;; Meeting status enumeration
(define-constant MEETING-STATUS-SCHEDULED u1)
(define-constant MEETING-STATUS-ACTIVE u2)
(define-constant MEETING-STATUS-ENDED u3)
(define-constant MEETING-STATUS-CANCELLED u4)

;; Townhall meeting structure
(define-map townhall-meetings
  { meeting-id: uint }
  {
    title: (string-ascii 100),
    description: (string-ascii 300),
    organizer: principal,
    start-time: uint,
    duration-blocks: uint,
    status: uint,
    total-attendees: uint,
    proposal-count: uint,
    creation-block: uint,
    quorum-met: bool
  }
)

;; Proposal structure for townhall meetings
(define-map meeting-proposals
  { proposal-id: uint }
  {
    meeting-id: uint,
    title: (string-ascii 100),
    description: (string-ascii 400),
    proposer: principal,
    proposal-type: uint,
    submission-block: uint,
    voting-start-block: uint,
    voting-end-block: uint,
    votes-for: uint,
    votes-against: uint,
    total-votes: uint,
    status: uint, ;; 1=active, 2=passed, 3=failed, 4=cancelled
    executed: bool
  }
)

;; Vote tracking for proposals
(define-map proposal-votes
  { proposal-id: uint, voter: principal }
  {
    voting-power: uint,
    vote-for: bool,
    vote-block: uint
  }
)

;; Meeting attendance tracking
(define-map meeting-attendance
  { meeting-id: uint, attendee: principal }
  {
    attendance-block: uint,
    participation-score: uint,
    contribution-count: uint
  }
)

;; Meeting agenda management
(define-map meeting-agenda
  { meeting-id: uint, item-id: uint }
  {
    title: (string-ascii 100),
    description: (string-ascii 200),
    duration-estimate: uint,
    priority: uint
  }
)

;; Decision tracking and implementation
(define-map governance-decisions
  { decision-id: uint }
  {
    proposal-id: uint,
    decision-block: uint,
    implementation-status: uint, ;; 1=pending, 2=in-progress, 3=completed, 4=failed
    implementation-notes: (string-ascii 200)
  }
)

;; === PUBLIC FUNCTIONS ===

;; Schedule a townhall meeting
(define-public (schedule-meeting 
  (title (string-ascii 100))
  (description (string-ascii 300))
  (start-time uint)
  (duration-blocks uint)
)
  (let (
    (organizer tx-sender)
    (meeting-id (var-get next-meeting-id))
  )
    ;; Validate meeting timing
    (asserts! (> start-time stacks-block-height) ERR-INVALID-TIME)
    (asserts! (> duration-blocks u0) ERR-INVALID-TIME)
    
    ;; Create the meeting
    (map-set townhall-meetings
      { meeting-id: meeting-id }
      {
        title: title,
        description: description,
        organizer: organizer,
        start-time: start-time,
        duration-blocks: duration-blocks,
        status: MEETING-STATUS-SCHEDULED,
        total-attendees: u0,
        proposal-count: u0,
        creation-block: stacks-block-height,
        quorum-met: false
      }
    )
    
    ;; Update meeting counter
    (var-set total-meetings (+ (var-get total-meetings) u1))
    (var-set next-meeting-id (+ meeting-id u1))
    
    (ok meeting-id)
  )
)

;; Submit a proposal for a townhall meeting
(define-public (submit-proposal
  (meeting-id uint)
  (title (string-ascii 100))
  (description (string-ascii 400))
  (proposal-type uint)
)
  (let (
    (proposer tx-sender)
    (meeting-data (unwrap! (map-get? townhall-meetings { meeting-id: meeting-id }) ERR-NOT-FOUND))
    (proposal-id (var-get next-proposal-id))
  )
    ;; Validate meeting and proposal submission timing
    (asserts! (is-eq (get status meeting-data) MEETING-STATUS-SCHEDULED) ERR-MEETING-NOT-ACTIVE)
    (asserts! (< stacks-block-height (- (get start-time meeting-data) PROPOSAL-SUBMISSION-PERIOD)) ERR-INVALID-TIME)
    (asserts! (and (>= proposal-type u1) (<= proposal-type u4)) ERR-UNAUTHORIZED)
    
    ;; Create the proposal
    (map-set meeting-proposals
      { proposal-id: proposal-id }
      {
        meeting-id: meeting-id,
        title: title,
        description: description,
        proposer: proposer,
        proposal-type: proposal-type,
        submission-block: stacks-block-height,
        voting-start-block: (get start-time meeting-data),
        voting-end-block: (+ (get start-time meeting-data) VOTING-PERIOD-BLOCKS),
        votes-for: u0,
        votes-against: u0,
        total-votes: u0,
        status: u1, ;; Active
        executed: false
      }
    )
    
    ;; Update meeting proposal count
    (map-set townhall-meetings
      { meeting-id: meeting-id }
      (merge meeting-data {
        proposal-count: (+ (get proposal-count meeting-data) u1)
      })
    )
    
    ;; Update proposal counter
    (var-set total-proposals (+ (var-get total-proposals) u1))
    (var-set next-proposal-id (+ proposal-id u1))
    
    (ok proposal-id)
  )
)

;; Attend a townhall meeting
(define-public (attend-meeting (meeting-id uint))
  (let (
    (attendee tx-sender)
    (meeting-data (unwrap! (map-get? townhall-meetings { meeting-id: meeting-id }) ERR-NOT-FOUND))
  )
    ;; Check if meeting is active and attendee hasn't already attended
    (asserts! (>= stacks-block-height (get start-time meeting-data)) ERR-MEETING-NOT-ACTIVE)
    (asserts! (<= stacks-block-height (+ (get start-time meeting-data) (get duration-blocks meeting-data))) ERR-MEETING-ENDED)
    (asserts! (is-none (map-get? meeting-attendance { meeting-id: meeting-id, attendee: attendee })) ERR-ALREADY-ATTENDED)
    
    ;; Record attendance
    (map-set meeting-attendance
      { meeting-id: meeting-id, attendee: attendee }
      {
        attendance-block: stacks-block-height,
        participation-score: u100,
        contribution-count: u0
      }
    )
    
    ;; Update meeting attendance count
    (map-set townhall-meetings
      { meeting-id: meeting-id }
      (merge meeting-data {
        total-attendees: (+ (get total-attendees meeting-data) u1)
      })
    )
    
    (ok true)
  )
)

;; Vote on a proposal
(define-public (vote-on-proposal (proposal-id uint) (vote-for bool) (voting-power uint))
  (let (
    (voter tx-sender)
    (proposal-data (unwrap! (map-get? meeting-proposals { proposal-id: proposal-id }) ERR-NOT-FOUND))
  )
    ;; Validate voting conditions
    (asserts! (>= stacks-block-height (get voting-start-block proposal-data)) ERR-PROPOSAL-CLOSED)
    (asserts! (<= stacks-block-height (get voting-end-block proposal-data)) ERR-PROPOSAL-CLOSED)
    (asserts! (>= voting-power MINIMUM-VOTING-POWER) ERR-INSUFFICIENT-VOTING-POWER)
    (asserts! (is-none (map-get? proposal-votes { proposal-id: proposal-id, voter: voter })) ERR-ALREADY-VOTED)
    
    ;; Record the vote
    (map-set proposal-votes
      { proposal-id: proposal-id, voter: voter }
      {
        voting-power: voting-power,
        vote-for: vote-for,
        vote-block: stacks-block-height
      }
    )
    
    ;; Update proposal vote counts
    (let (
      (new-votes-for (if vote-for (+ (get votes-for proposal-data) voting-power) (get votes-for proposal-data)))
      (new-votes-against (if vote-for (get votes-against proposal-data) (+ (get votes-against proposal-data) voting-power)))
      (new-total-votes (+ (get total-votes proposal-data) voting-power))
    )
      (map-set meeting-proposals
        { proposal-id: proposal-id }
        (merge proposal-data {
          votes-for: new-votes-for,
          votes-against: new-votes-against,
          total-votes: new-total-votes
        })
      )
    )
    
    (ok true)
  )
)

;; Finalize proposal after voting period
(define-public (finalize-proposal (proposal-id uint))
  (let (
    (proposal-data (unwrap! (map-get? meeting-proposals { proposal-id: proposal-id }) ERR-NOT-FOUND))
    (meeting-data (unwrap! (map-get? townhall-meetings { meeting-id: (get meeting-id proposal-data) }) ERR-NOT-FOUND))
  )
    ;; Check if voting period has ended
    (asserts! (>= stacks-block-height (get voting-end-block proposal-data)) ERR-PROPOSAL-CLOSED)
    (asserts! (is-eq (get status proposal-data) u1) ERR-PROPOSAL-CLOSED) ;; Must be active
    
    ;; Calculate if quorum was met and proposal passed
    (let (
      (total-community-tokens u10000) ;; This would normally come from community-voice contract
      (required-quorum (/ (* total-community-tokens QUORUM-PERCENTAGE) u10000))
      (quorum-met (>= (get total-votes proposal-data) required-quorum))
      (proposal-passed (and quorum-met (> (get votes-for proposal-data) (get votes-against proposal-data))))
      (new-status (if quorum-met (if proposal-passed u2 u3) u3)) ;; 2=passed, 3=failed
    )
      ;; Update proposal status
      (map-set meeting-proposals
        { proposal-id: proposal-id }
        (merge proposal-data { status: new-status })
      )
      
      ;; If proposal passed, create governance decision record
      (if proposal-passed
        (map-set governance-decisions
          { decision-id: proposal-id }
          {
            proposal-id: proposal-id,
            decision-block: stacks-block-height,
            implementation-status: u1, ;; Pending
            implementation-notes: "Approved by community vote"
          }
        )
        true
      )
      
      (ok proposal-passed)
    )
  )
)

;; Start a meeting (change status to active)
(define-public (start-meeting (meeting-id uint))
  (let (
    (meeting-data (unwrap! (map-get? townhall-meetings { meeting-id: meeting-id }) ERR-NOT-FOUND))
  )
    ;; Only meeting organizer can start the meeting
    (asserts! (is-eq tx-sender (get organizer meeting-data)) ERR-UNAUTHORIZED)
    (asserts! (>= stacks-block-height (get start-time meeting-data)) ERR-INVALID-TIME)
    (asserts! (is-eq (get status meeting-data) MEETING-STATUS-SCHEDULED) ERR-MEETING-NOT-ACTIVE)
    
    ;; Update meeting status to active
    (map-set townhall-meetings
      { meeting-id: meeting-id }
      (merge meeting-data { status: MEETING-STATUS-ACTIVE })
    )
    
    (ok true)
  )
)

;; End a meeting
(define-public (end-meeting (meeting-id uint))
  (let (
    (meeting-data (unwrap! (map-get? townhall-meetings { meeting-id: meeting-id }) ERR-NOT-FOUND))
  )
    ;; Only meeting organizer or admin can end the meeting
    (asserts! (or 
      (is-eq tx-sender (get organizer meeting-data))
      (is-eq tx-sender (var-get governance-administrator))
    ) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get status meeting-data) MEETING-STATUS-ACTIVE) ERR-MEETING-NOT-ACTIVE)
    
    ;; Update meeting status to ended
    (map-set townhall-meetings
      { meeting-id: meeting-id }
      (merge meeting-data { status: MEETING-STATUS-ENDED })
    )
    
    (ok true)
  )
)

;; === READ-ONLY FUNCTIONS ===

;; Get meeting information
(define-read-only (get-meeting-info (meeting-id uint))
  (map-get? townhall-meetings { meeting-id: meeting-id })
)

;; Get proposal details
(define-read-only (get-proposal-details (proposal-id uint))
  (map-get? meeting-proposals { proposal-id: proposal-id })
)

;; Get voting results for a proposal
(define-read-only (get-voting-results (proposal-id uint))
  (match (map-get? meeting-proposals { proposal-id: proposal-id })
    proposal-data
      (ok {
        votes-for: (get votes-for proposal-data),
        votes-against: (get votes-against proposal-data),
        total-votes: (get total-votes proposal-data),
        status: (get status proposal-data)
      })
    ERR-NOT-FOUND
  )
)

;; Check if user attended a meeting
(define-read-only (get-meeting-attendance (meeting-id uint) (attendee principal))
  (map-get? meeting-attendance { meeting-id: meeting-id, attendee: attendee })
)

;; Get user's vote on a proposal
(define-read-only (get-user-vote (proposal-id uint) (voter principal))
  (map-get? proposal-votes { proposal-id: proposal-id, voter: voter })
)

;; Get governance statistics
(define-read-only (get-governance-stats)
  {
    total-meetings: (var-get total-meetings),
    total-proposals: (var-get total-proposals),
    governance-admin: (var-get governance-administrator)
  }
)

;; Get governance decision details
(define-read-only (get-governance-decision (decision-id uint))
  (map-get? governance-decisions { decision-id: decision-id })
)

;; Check if meeting is currently active
(define-read-only (is-meeting-active (meeting-id uint))
  (match (map-get? townhall-meetings { meeting-id: meeting-id })
    meeting-data
      (ok (and 
        (is-eq (get status meeting-data) MEETING-STATUS-ACTIVE)
        (>= stacks-block-height (get start-time meeting-data))
        (<= stacks-block-height (+ (get start-time meeting-data) (get duration-blocks meeting-data)))
      ))
    ERR-NOT-FOUND
  )
)

;; Check if proposal voting is currently active
(define-read-only (is-proposal-voting-active (proposal-id uint))
  (match (map-get? meeting-proposals { proposal-id: proposal-id })
    proposal-data
      (ok (and
        (is-eq (get status proposal-data) u1)
        (>= stacks-block-height (get voting-start-block proposal-data))
        (<= stacks-block-height (get voting-end-block proposal-data))
      ))
    ERR-NOT-FOUND
  )
)

;; title: townhall-governance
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

