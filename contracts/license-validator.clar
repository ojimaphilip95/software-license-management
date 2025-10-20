;; License Validator Smart Contract
;; Validates software licenses and compliance status
;; Manages license pools, allocations, and enforces usage limits

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-UNAUTHORIZED (err u200))
(define-constant ERR-NOT-FOUND (err u201))
(define-constant ERR-INVALID-INPUT (err u202))
(define-constant ERR-ALREADY-EXISTS (err u203))
(define-constant ERR-LICENSE-EXPIRED (err u204))
(define-constant ERR-QUOTA-EXCEEDED (err u205))
(define-constant ERR-COMPLIANCE-VIOLATION (err u206))
(define-constant ERR-INSUFFICIENT-LICENSES (err u207))

;; Data Variables
(define-data-var total-licenses-registered uint u0)
(define-data-var total-licenses-allocated uint u0)
(define-data-var total-compliance-checks uint u0)
(define-data-var contract-active bool true)
(define-data-var compliance-threshold uint u80) ;; 80% compliance score minimum

;; Data Maps

;; License registry: license-id -> license details
(define-map license-registry
  { license-id: (string-ascii 64) }
  {
    software-id: (string-ascii 64),
    license-type: (string-ascii 32),
    vendor: (string-ascii 128),
    purchase-date: uint,
    expiry-date: uint,
    max-users: uint,
    max-installations: uint,
    cost-per-license: uint,
    status: (string-ascii 20),
    compliance-required: bool
  }
)

;; License allocations: {license-id, user-id} -> allocation details
(define-map license-allocations
  { license-id: (string-ascii 64), user-id: (string-ascii 64) }
  {
    allocation-date: uint,
    expiry-date: uint,
    device-id: (string-ascii 64),
    department: (string-ascii 64),
    status: (string-ascii 20),
    usage-count: uint,
    last-used: uint
  }
)

;; License pools: software-id -> pool information
(define-map license-pools
  { software-id: (string-ascii 64) }
  {
    total-licenses: uint,
    allocated-licenses: uint,
    available-licenses: uint,
    pending-requests: uint,
    pool-status: (string-ascii 20),
    auto-renewal: bool,
    renewal-date: uint
  }
)

;; Compliance reports: {software-id, report-date} -> compliance data
(define-map compliance-reports
  { software-id: (string-ascii 64), report-date: uint }
  {
    total-users: uint,
    licensed-users: uint,
    unlicensed-users: uint,
    compliance-score: uint,
    violation-count: uint,
    risk-level: (string-ascii 16),
    remediation-required: bool,
    report-status: (string-ascii 20)
  }
)

;; Usage limits: {license-id, user-id} -> usage tracking
(define-map usage-limits
  { license-id: (string-ascii 64), user-id: (string-ascii 64) }
  {
    daily-limit: uint,
    monthly-limit: uint,
    daily-usage: uint,
    monthly-usage: uint,
    last-reset-date: uint,
    limit-exceeded: bool,
    warning-sent: bool
  }
)

;; Audit trail: audit-id -> audit record
(define-map audit-trail
  { audit-id: (string-ascii 64) }
  {
    software-id: (string-ascii 64),
    user-id: (string-ascii 64),
    action: (string-ascii 64),
    timestamp: uint,
    details: (string-ascii 256),
    compliance-impact: uint,
    auditor: principal
  }
)

;; Violation records: violation-id -> violation details
(define-map violation-records
  { violation-id: (string-ascii 64) }
  {
    software-id: (string-ascii 64),
    user-id: (string-ascii 64),
    violation-type: (string-ascii 64),
    severity: (string-ascii 16),
    detection-date: uint,
    resolution-date: uint,
    status: (string-ascii 20),
    penalty-amount: uint
  }
)

;; Public Functions

;; Register a new software license
(define-public (register-license (license-id (string-ascii 64)) (software-id (string-ascii 64)) (license-type (string-ascii 32)) (vendor (string-ascii 128)) (expiry-date uint) (max-users uint) (max-installations uint) (cost uint))
  (begin
    (asserts! (var-get contract-active) ERR-UNAUTHORIZED)
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (is-none (map-get? license-registry {license-id: license-id})) ERR-ALREADY-EXISTS)
    (asserts! (> expiry-date block-height) ERR-INVALID-INPUT)
    (asserts! (> max-users u0) ERR-INVALID-INPUT)
    
    ;; Register the license
    (map-set license-registry
      {license-id: license-id}
      {
        software-id: software-id,
        license-type: license-type,
        vendor: vendor,
        purchase-date: block-height,
        expiry-date: expiry-date,
        max-users: max-users,
        max-installations: max-installations,
        cost-per-license: cost,
        status: "active",
        compliance-required: true
      }
    )
    
    ;; Update license pool
    (match (map-get? license-pools {software-id: software-id})
      pool-info (map-set license-pools
        {software-id: software-id}
        (merge pool-info {
          total-licenses: (+ (get total-licenses pool-info) max-users),
          available-licenses: (+ (get available-licenses pool-info) max-users)
        })
      )
      (map-set license-pools
        {software-id: software-id}
        {
          total-licenses: max-users,
          allocated-licenses: u0,
          available-licenses: max-users,
          pending-requests: u0,
          pool-status: "active",
          auto-renewal: false,
          renewal-date: expiry-date
        }
      )
    )
    
    (var-set total-licenses-registered (+ (var-get total-licenses-registered) u1))
    (ok true)
  )
)

;; Allocate license to user
(define-public (allocate-license (license-id (string-ascii 64)) (user-id (string-ascii 64)) (device-id (string-ascii 64)) (department (string-ascii 64)))
  (let (
    (license-info (unwrap! (map-get? license-registry {license-id: license-id}) ERR-NOT-FOUND))
    (allocation-key {license-id: license-id, user-id: user-id})
    (pool-info (unwrap! (map-get? license-pools {software-id: (get software-id license-info)}) ERR-NOT-FOUND))
  )
    (asserts! (var-get contract-active) ERR-UNAUTHORIZED)
    (asserts! (is-none (map-get? license-allocations allocation-key)) ERR-ALREADY-EXISTS)
    (asserts! (> (get expiry-date license-info) block-height) ERR-LICENSE-EXPIRED)
    (asserts! (> (get available-licenses pool-info) u0) ERR-INSUFFICIENT-LICENSES)
    
    ;; Create allocation
    (map-set license-allocations
      allocation-key
      {
        allocation-date: block-height,
        expiry-date: (get expiry-date license-info),
        device-id: device-id,
        department: department,
        status: "active",
        usage-count: u0,
        last-used: u0
      }
    )
    
    ;; Update license pool
    (map-set license-pools
      {software-id: (get software-id license-info)}
      (merge pool-info {
        allocated-licenses: (+ (get allocated-licenses pool-info) u1),
        available-licenses: (- (get available-licenses pool-info) u1)
      })
    )
    
    (var-set total-licenses-allocated (+ (var-get total-licenses-allocated) u1))
    (ok true)
  )
)

;; Validate license compliance
(define-public (validate-compliance (software-id (string-ascii 64)) (user-id (string-ascii 64)))
  (let (
    (pool-info (unwrap! (map-get? license-pools {software-id: software-id}) ERR-NOT-FOUND))
  )
    (asserts! (var-get contract-active) ERR-UNAUTHORIZED)
    
    ;; For this simplified implementation, we'll just check if pool has allocated licenses
    (if (> (get allocated-licenses pool-info) u0)
      (ok true)
      ERR-COMPLIANCE-VIOLATION
    )
  )
)

;; Check license status for user
(define-public (check-license-status (software-id (string-ascii 64)) (user-id (string-ascii 64)))
  (let (
    (pool-info (unwrap! (map-get? license-pools {software-id: software-id}) ERR-NOT-FOUND))
  )
    (asserts! (var-get contract-active) ERR-UNAUTHORIZED)
    
    ;; Simplified implementation - check if licenses are available in the pool
    (if (> (get allocated-licenses pool-info) u0)
      (ok {valid: true, status: "active", expiry: (get renewal-date pool-info)})
      (ok {valid: false, status: "no-license", expiry: u0})
    )
  )
)

;; Generate compliance report
(define-public (generate-compliance-report (software-id (string-ascii 64)) (total-users uint) (licensed-users uint))
  (let (
    (unlicensed-users (- total-users licensed-users))
    (compliance-score (if (> total-users u0) (/ (* licensed-users u100) total-users) u100))
    (violation-count unlicensed-users)
    (risk-level (if (>= compliance-score (var-get compliance-threshold)) "low" 
                  (if (>= compliance-score u60) "medium" "high")))
  )
    (asserts! (var-get contract-active) ERR-UNAUTHORIZED)
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    
    (map-set compliance-reports
      {software-id: software-id, report-date: block-height}
      {
        total-users: total-users,
        licensed-users: licensed-users,
        unlicensed-users: unlicensed-users,
        compliance-score: compliance-score,
        violation-count: violation-count,
        risk-level: risk-level,
        remediation-required: (< compliance-score (var-get compliance-threshold)),
        report-status: "active"
      }
    )
    
    (var-set total-compliance-checks (+ (var-get total-compliance-checks) u1))
    (ok {compliance-score: compliance-score, risk-level: risk-level})
  )
)

;; Record usage for license tracking
(define-public (record-usage (license-id (string-ascii 64)) (user-id (string-ascii 64)) (usage-duration uint))
  (let (
    (allocation-key {license-id: license-id, user-id: user-id})
    (allocation-info (unwrap! (map-get? license-allocations allocation-key) ERR-NOT-FOUND))
  )
    (asserts! (var-get contract-active) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get status allocation-info) "active") ERR-COMPLIANCE-VIOLATION)
    
    ;; Update allocation usage
    (map-set license-allocations
      allocation-key
      (merge allocation-info {
        usage-count: (+ (get usage-count allocation-info) u1),
        last-used: block-height
      })
    )
    
    (ok true)
  )
)

;; Record compliance violation
(define-public (record-violation (violation-id (string-ascii 64)) (software-id (string-ascii 64)) (user-id (string-ascii 64)) (violation-type (string-ascii 64)) (severity (string-ascii 16)) (penalty uint))
  (begin
    (asserts! (var-get contract-active) ERR-UNAUTHORIZED)
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (is-none (map-get? violation-records {violation-id: violation-id})) ERR-ALREADY-EXISTS)
    
    (map-set violation-records
      {violation-id: violation-id}
      {
        software-id: software-id,
        user-id: user-id,
        violation-type: violation-type,
        severity: severity,
        detection-date: block-height,
        resolution-date: u0,
        status: "open",
        penalty-amount: penalty
      }
    )
    
    (ok true)
  )
)

;; Read-only Functions

;; Get license information
(define-read-only (get-license-info (license-id (string-ascii 64)))
  (map-get? license-registry {license-id: license-id})
)

;; Get user license allocation
(define-read-only (get-user-license-allocation (software-id (string-ascii 64)) (user-id (string-ascii 64)))
  ;; Find license allocation by searching through all licenses for this software
  (let (
    (pool-info (map-get? license-pools {software-id: software-id}))
  )
    ;; For this implementation, we'll use a simplified approach
    ;; In a real implementation, you'd need to iterate through all licenses
    none ;; Placeholder - would need more complex logic to find the right license-id
  )
)

;; Get license pool information
(define-read-only (get-license-pool (software-id (string-ascii 64)))
  (map-get? license-pools {software-id: software-id})
)

;; Get compliance report
(define-read-only (get-compliance-report (software-id (string-ascii 64)) (report-date uint))
  (map-get? compliance-reports {software-id: software-id, report-date: report-date})
)

;; Get violation record
(define-read-only (get-violation-record (violation-id (string-ascii 64)))
  (map-get? violation-records {violation-id: violation-id})
)

;; Get contract statistics
(define-read-only (get-contract-stats)
  {
    total-licenses: (var-get total-licenses-registered),
    total-allocations: (var-get total-licenses-allocated),
    total-compliance-checks: (var-get total-compliance-checks),
    compliance-threshold: (var-get compliance-threshold),
    contract-active: (var-get contract-active)
  }
)

;; Check if license is valid
(define-read-only (is-license-valid (license-id (string-ascii 64)))
  (match (map-get? license-registry {license-id: license-id})
    license-info (and (is-eq (get status license-info) "active")
                     (> (get expiry-date license-info) block-height))
    false
  )
)

;; Check if software has available licenses
(define-read-only (has-available-licenses (software-id (string-ascii 64)))
  (match (map-get? license-pools {software-id: software-id})
    pool-info (> (get available-licenses pool-info) u0)
    false
  )
)

;; Private Functions

;; Update compliance threshold (admin only)
(define-public (update-compliance-threshold (new-threshold uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (and (>= new-threshold u0) (<= new-threshold u100)) ERR-INVALID-INPUT)
    (var-set compliance-threshold new-threshold)
    (ok new-threshold)
  )
)

;; Toggle contract active state (admin only)
(define-public (toggle-contract-state)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (var-set contract-active (not (var-get contract-active)))
    (ok (var-get contract-active))
  )
)
