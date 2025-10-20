;; Usage Tracker Smart Contract
;; Tracks software installation and usage across enterprise environments
;; Records user access patterns, session data, and provides usage analytics

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-UNAUTHORIZED (err u100))
(define-constant ERR-NOT-FOUND (err u101))
(define-constant ERR-INVALID-INPUT (err u102))
(define-constant ERR-ALREADY-EXISTS (err u103))
(define-constant ERR-SESSION-ACTIVE (err u104))

;; Data Variables
(define-data-var total-software-tracked uint u0)
(define-data-var total-users-tracked uint u0)
(define-data-var total-sessions-recorded uint u0)
(define-data-var contract-active bool true)

;; Data Maps

;; Software registry: software-id -> {name, version, vendor, install-date, status}
(define-map software-registry
  { software-id: (string-ascii 64) }
  {
    name: (string-ascii 128),
    version: (string-ascii 32),
    vendor: (string-ascii 128),
    install-date: uint,
    status: (string-ascii 20),
    total-installations: uint,
    total-users: uint,
    last-used: uint
  }
)

;; User software installations: {software-id, user-id} -> {device-id, install-date, status}
(define-map user-installations
  { software-id: (string-ascii 64), user-id: (string-ascii 64) }
  {
    device-id: (string-ascii 64),
    install-date: uint,
    status: (string-ascii 20),
    last-access: uint,
    total-sessions: uint,
    total-usage-time: uint
  }
)

;; Active usage sessions: {software-id, user-id} -> {session-id, start-time, device-id}
(define-map active-sessions
  { software-id: (string-ascii 64), user-id: (string-ascii 64) }
  {
    session-id: (string-ascii 64),
    start-time: uint,
    device-id: (string-ascii 64),
    activity-level: uint
  }
)

;; Usage session history: session-id -> {software-id, user-id, device-id, start-time, end-time, duration}
(define-map session-history
  { session-id: (string-ascii 64) }
  {
    software-id: (string-ascii 64),
    user-id: (string-ascii 64),
    device-id: (string-ascii 64),
    start-time: uint,
    end-time: uint,
    duration: uint,
    activity-score: uint
  }
)

;; Device registry: device-id -> {device-name, os, location, user-id}
(define-map device-registry
  { device-id: (string-ascii 64) }
  {
    device-name: (string-ascii 128),
    os: (string-ascii 32),
    location: (string-ascii 128),
    primary-user: (string-ascii 64),
    registration-date: uint,
    last-active: uint
  }
)

;; Usage analytics: {software-id, period} -> aggregated stats
(define-map usage-analytics
  { software-id: (string-ascii 64), period: (string-ascii 16) }
  {
    total-sessions: uint,
    total-duration: uint,
    unique-users: uint,
    peak-usage-time: uint,
    average-session-duration: uint,
    compliance-score: uint
  }
)

;; Public Functions

;; Register new software for tracking
(define-public (register-software (software-id (string-ascii 64)) (name (string-ascii 128)) (version (string-ascii 32)) (vendor (string-ascii 128)))
  (begin
    (asserts! (var-get contract-active) ERR-UNAUTHORIZED)
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (is-none (map-get? software-registry {software-id: software-id})) ERR-ALREADY-EXISTS)
    (map-set software-registry
      {software-id: software-id}
      {
        name: name,
        version: version,
        vendor: vendor,
        install-date: block-height,
        status: "active",
        total-installations: u0,
        total-users: u0,
        last-used: u0
      }
    )
    (var-set total-software-tracked (+ (var-get total-software-tracked) u1))
    (ok true)
  )
)

;; Track software installation on user device
(define-public (track-installation (software-id (string-ascii 64)) (user-id (string-ascii 64)) (device-id (string-ascii 64)))
  (let (
    (software-info (unwrap! (map-get? software-registry {software-id: software-id}) ERR-NOT-FOUND))
    (installation-key {software-id: software-id, user-id: user-id})
  )
    (asserts! (var-get contract-active) ERR-UNAUTHORIZED)
    (asserts! (is-none (map-get? user-installations installation-key)) ERR-ALREADY-EXISTS)
    
    ;; Record the installation
    (map-set user-installations
      installation-key
      {
        device-id: device-id,
        install-date: block-height,
        status: "installed",
        last-access: u0,
        total-sessions: u0,
        total-usage-time: u0
      }
    )
    
    ;; Update software registry statistics
    (map-set software-registry
      {software-id: software-id}
      (merge software-info {
        total-installations: (+ (get total-installations software-info) u1),
        total-users: (+ (get total-users software-info) u1)
      })
    )
    
    (var-set total-users-tracked (+ (var-get total-users-tracked) u1))
    (ok true)
  )
)

;; Start usage session
(define-public (start-session (software-id (string-ascii 64)) (user-id (string-ascii 64)) (session-id (string-ascii 64)) (device-id (string-ascii 64)))
  (let (
    (installation-key {software-id: software-id, user-id: user-id})
    (installation-info (unwrap! (map-get? user-installations installation-key) ERR-NOT-FOUND))
  )
    (asserts! (var-get contract-active) ERR-UNAUTHORIZED)
    (asserts! (is-none (map-get? active-sessions installation-key)) ERR-SESSION-ACTIVE)
    
    ;; Record active session
    (map-set active-sessions
      installation-key
      {
        session-id: session-id,
        start-time: block-height,
        device-id: device-id,
        activity-level: u1
      }
    )
    
    ;; Update installation info
    (map-set user-installations
      installation-key
      (merge installation-info {
        last-access: block-height,
        total-sessions: (+ (get total-sessions installation-info) u1)
      })
    )
    
    (ok true)
  )
)

;; End usage session and record duration
(define-public (end-session (software-id (string-ascii 64)) (user-id (string-ascii 64)) (activity-score uint))
  (let (
    (installation-key {software-id: software-id, user-id: user-id})
    (session-info (unwrap! (map-get? active-sessions installation-key) ERR-NOT-FOUND))
    (installation-info (unwrap! (map-get? user-installations installation-key) ERR-NOT-FOUND))
    (duration (- block-height (get start-time session-info)))
  )
    (asserts! (var-get contract-active) ERR-UNAUTHORIZED)
    
    ;; Record session in history
    (map-set session-history
      {session-id: (get session-id session-info)}
      {
        software-id: software-id,
        user-id: user-id,
        device-id: (get device-id session-info),
        start-time: (get start-time session-info),
        end-time: block-height,
        duration: duration,
        activity-score: activity-score
      }
    )
    
    ;; Update installation usage time
    (map-set user-installations
      installation-key
      (merge installation-info {
        total-usage-time: (+ (get total-usage-time installation-info) duration)
      })
    )
    
    ;; Remove from active sessions
    (map-delete active-sessions installation-key)
    
    (var-set total-sessions-recorded (+ (var-get total-sessions-recorded) u1))
    (ok duration)
  )
)

;; Register device for tracking
(define-public (register-device (device-id (string-ascii 64)) (device-name (string-ascii 128)) (os (string-ascii 32)) (location (string-ascii 128)) (primary-user (string-ascii 64)))
  (begin
    (asserts! (var-get contract-active) ERR-UNAUTHORIZED)
    (asserts! (is-none (map-get? device-registry {device-id: device-id})) ERR-ALREADY-EXISTS)
    (map-set device-registry
      {device-id: device-id}
      {
        device-name: device-name,
        os: os,
        location: location,
        primary-user: primary-user,
        registration-date: block-height,
        last-active: block-height
      }
    )
    (ok true)
  )
)

;; Update usage analytics for a software
(define-public (update-analytics (software-id (string-ascii 64)) (period (string-ascii 16)) (total-sessions uint) (total-duration uint) (unique-users uint) (peak-time uint) (avg-duration uint) (compliance uint))
  (begin
    (asserts! (var-get contract-active) ERR-UNAUTHORIZED)
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (map-set usage-analytics
      {software-id: software-id, period: period}
      {
        total-sessions: total-sessions,
        total-duration: total-duration,
        unique-users: unique-users,
        peak-usage-time: peak-time,
        average-session-duration: avg-duration,
        compliance-score: compliance
      }
    )
    (ok true)
  )
)

;; Read-only Functions

;; Get software information
(define-read-only (get-software-info (software-id (string-ascii 64)))
  (map-get? software-registry {software-id: software-id})
)

;; Get user installation info
(define-read-only (get-installation-info (software-id (string-ascii 64)) (user-id (string-ascii 64)))
  (map-get? user-installations {software-id: software-id, user-id: user-id})
)

;; Get active session info
(define-read-only (get-active-session (software-id (string-ascii 64)) (user-id (string-ascii 64)))
  (map-get? active-sessions {software-id: software-id, user-id: user-id})
)

;; Get session history
(define-read-only (get-session-history (session-id (string-ascii 64)))
  (map-get? session-history {session-id: session-id})
)

;; Get device information
(define-read-only (get-device-info (device-id (string-ascii 64)))
  (map-get? device-registry {device-id: device-id})
)

;; Get usage analytics
(define-read-only (get-usage-analytics (software-id (string-ascii 64)) (period (string-ascii 16)))
  (map-get? usage-analytics {software-id: software-id, period: period})
)

;; Get contract statistics
(define-read-only (get-contract-stats)
  {
    total-software: (var-get total-software-tracked),
    total-users: (var-get total-users-tracked),
    total-sessions: (var-get total-sessions-recorded),
    contract-active: (var-get contract-active)
  }
)

;; Check if software is registered
(define-read-only (is-software-registered (software-id (string-ascii 64)))
  (is-some (map-get? software-registry {software-id: software-id}))
)

;; Check if user has software installed
(define-read-only (has-installation (software-id (string-ascii 64)) (user-id (string-ascii 64)))
  (is-some (map-get? user-installations {software-id: software-id, user-id: user-id}))
)

;; Private Functions

;; Toggle contract active state (admin only)
(define-public (toggle-contract-state)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (var-set contract-active (not (var-get contract-active)))
    (ok (var-get contract-active))
  )
)
