;; Clinical Trial Recruitment Coordinator Contract
;; Matches patients with clinical trials, screens eligibility, protects privacy, coordinates enrollment

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-status (err u104))
(define-constant err-trial-full (err u105))
(define-constant err-not-eligible (err u106))
(define-constant err-already-enrolled (err u107))
(define-constant err-invalid-input (err u108))

;; Data Variables
(define-data-var trial-nonce uint u0)
(define-data-var patient-nonce uint u0)
(define-data-var application-nonce uint u0)
(define-data-var match-nonce uint u0)

;; Status constants
(define-constant status-recruiting u0)
(define-constant status-active u1)
(define-constant status-completed u2)
(define-constant status-suspended u3)

(define-constant app-status-pending u0)
(define-constant app-status-screening u1)
(define-constant app-status-approved u2)
(define-constant app-status-rejected u3)
(define-constant app-status-enrolled u4)

;; Data Maps

;; Clinical trials registry
(define-map trials
  { trial-id: uint }
  {
    coordinator: principal,
    name: (string-ascii 256),
    target-enrollment: uint,
    current-enrollment: uint,
    min-age: uint,
    max-age: uint,
    required-condition: (string-ascii 128),
    status: uint,
    duration-blocks: uint,
    start-block: uint,
    phase: uint,
    created-at: uint
  }
)

;; Patient profiles (privacy-protected)
(define-map patients
  { patient: principal }
  {
    age: uint,
    medical-condition: (string-ascii 128),
    on-medication: bool,
    consent-given: bool,
    active-trials: uint,
    completed-trials: uint,
    data-hash: (buff 32),
    registered-at: uint
  }
)

;; Trial applications
(define-map applications
  { application-id: uint }
  {
    trial-id: uint,
    patient: principal,
    status: uint,
    submitted-at: uint,
    reviewed-at: uint,
    reviewer: (optional principal),
    notes: (string-ascii 256)
  }
)

;; Enrollments (confirmed participants)
(define-map enrollments
  { enrollment-id: uint }
  {
    trial-id: uint,
    patient: principal,
    enrolled-at: uint,
    consent-recorded: bool,
    coordinator: principal
  }
)

(define-map enrollment-nonce
  { key: (string-ascii 16) }
  { value: uint }
)

;; Patient-trial matches
(define-map matches
  { match-id: uint }
  {
    patient: principal,
    trial-id: uint,
    eligibility-score: uint,
    matched-at: uint,
    notified: bool
  }
)

;; Trial coordinators
(define-map coordinators
  { coordinator: principal }
  {
    organization: (string-ascii 128),
    active-trials: uint,
    total-enrolled: uint,
    is-verified: bool,
    registered-at: uint
  }
)

;; Patient-trial enrollment tracking
(define-map patient-trial-enrollment
  { patient: principal, trial-id: uint }
  { enrolled: bool }
)

;; Recruitment metrics
(define-map trial-metrics
  { trial-id: uint }
  {
    total-applications: uint,
    approved-applications: uint,
    rejected-applications: uint,
    screening-rate: uint,
    enrollment-rate: uint
  }
)

;; Administrator roles
(define-map administrators
  { admin: principal }
  { is-active: bool }
)

;; Initialize contract owner as admin
(map-set administrators { admin: contract-owner } { is-active: true })
(map-set enrollment-nonce { key: "global" } { value: u0 })

;; Read-only functions

(define-read-only (get-trial (trial-id uint))
  (map-get? trials { trial-id: trial-id })
)

(define-read-only (get-patient (patient principal))
  (map-get? patients { patient: patient })
)

(define-read-only (get-application (application-id uint))
  (map-get? applications { application-id: application-id })
)

(define-read-only (get-enrollment (enrollment-id uint))
  (map-get? enrollments { enrollment-id: enrollment-id })
)

(define-read-only (get-match (match-id uint))
  (map-get? matches { match-id: match-id })
)

(define-read-only (get-coordinator (coordinator principal))
  (map-get? coordinators { coordinator: coordinator })
)

(define-read-only (get-trial-metrics (trial-id uint))
  (map-get? trial-metrics { trial-id: trial-id })
)

(define-read-only (is-administrator (admin principal))
  (default-to false (get is-active (map-get? administrators { admin: admin })))
)

(define-read-only (is-patient-enrolled (patient principal) (trial-id uint))
  (default-to false (get enrolled (map-get? patient-trial-enrollment { patient: patient, trial-id: trial-id })))
)

(define-read-only (get-trial-nonce)
  (var-get trial-nonce)
)

(define-read-only (get-patient-nonce)
  (var-get patient-nonce)
)

;; Private functions

(define-private (is-owner)
  (is-eq tx-sender contract-owner)
)

(define-private (is-admin-or-owner)
  (or (is-owner) (is-administrator tx-sender))
)

(define-private (check-eligibility (patient-data (tuple (age uint) (medical-condition (string-ascii 128)) (on-medication bool) (consent-given bool) (active-trials uint) (completed-trials uint) (data-hash (buff 32)) (registered-at uint))) (trial-data (tuple (coordinator principal) (name (string-ascii 256)) (target-enrollment uint) (current-enrollment uint) (min-age uint) (max-age uint) (required-condition (string-ascii 128)) (status uint) (duration-blocks uint) (start-block uint) (phase uint) (created-at uint))))
  (and
    (>= (get age patient-data) (get min-age trial-data))
    (<= (get age patient-data) (get max-age trial-data))
    (is-eq (get medical-condition patient-data) (get required-condition trial-data))
    (get consent-given patient-data)
  )
)

;; Public functions

;; Register as a trial coordinator
(define-public (register-coordinator (organization (string-ascii 128)))
  (let
    (
      (existing-coordinator (map-get? coordinators { coordinator: tx-sender }))
    )
    (asserts! (is-none existing-coordinator) err-already-exists)
    
    (map-set coordinators
      { coordinator: tx-sender }
      {
        organization: organization,
        active-trials: u0,
        total-enrolled: u0,
        is-verified: false,
        registered-at: block-height
      }
    )
    
    (ok true)
  )
)

;; Verify coordinator (admin only)
(define-public (verify-coordinator (coordinator principal))
  (let
    (
      (coordinator-data (unwrap! (map-get? coordinators { coordinator: coordinator }) err-not-found))
    )
    (asserts! (is-admin-or-owner) err-unauthorized)
    
    (map-set coordinators
      { coordinator: coordinator }
      (merge coordinator-data { is-verified: true })
    )
    
    (ok true)
  )
)

;; Register a clinical trial
(define-public (register-trial 
  (name (string-ascii 256))
  (target-enrollment uint)
  (min-age uint)
  (max-age uint)
  (required-condition (string-ascii 128))
  (duration-blocks uint)
  (phase uint))
  (let
    (
      (trial-id (+ (var-get trial-nonce) u1))
      (coordinator-data (unwrap! (map-get? coordinators { coordinator: tx-sender }) err-unauthorized))
    )
    (asserts! (get is-verified coordinator-data) err-unauthorized)
    (asserts! (> target-enrollment u0) err-invalid-input)
    (asserts! (< min-age max-age) err-invalid-input)
    
    (map-set trials
      { trial-id: trial-id }
      {
        coordinator: tx-sender,
        name: name,
        target-enrollment: target-enrollment,
        current-enrollment: u0,
        min-age: min-age,
        max-age: max-age,
        required-condition: required-condition,
        status: status-recruiting,
        duration-blocks: duration-blocks,
        start-block: block-height,
        phase: phase,
        created-at: block-height
      }
    )
    
    (map-set trial-metrics
      { trial-id: trial-id }
      {
        total-applications: u0,
        approved-applications: u0,
        rejected-applications: u0,
        screening-rate: u0,
        enrollment-rate: u0
      }
    )
    
    (map-set coordinators
      { coordinator: tx-sender }
      (merge coordinator-data { active-trials: (+ (get active-trials coordinator-data) u1) })
    )
    
    (var-set trial-nonce trial-id)
    (ok trial-id)
  )
)

;; Register patient profile
(define-public (register-patient 
  (age uint)
  (medical-condition (string-ascii 128))
  (on-medication bool)
  (data-hash (buff 32)))
  (let
    (
      (existing-patient (map-get? patients { patient: tx-sender }))
    )
    (asserts! (is-none existing-patient) err-already-exists)
    (asserts! (> age u0) err-invalid-input)
    
    (map-set patients
      { patient: tx-sender }
      {
        age: age,
        medical-condition: medical-condition,
        on-medication: on-medication,
        consent-given: false,
        active-trials: u0,
        completed-trials: u0,
        data-hash: data-hash,
        registered-at: block-height
      }
    )
    
    (ok true)
  )
)

;; Give consent for trial participation
(define-public (give-consent)
  (let
    (
      (patient-data (unwrap! (map-get? patients { patient: tx-sender }) err-not-found))
    )
    (map-set patients
      { patient: tx-sender }
      (merge patient-data { consent-given: true })
    )
    
    (ok true)
  )
)

;; Update patient profile
(define-public (update-patient-profile
  (age uint)
  (medical-condition (string-ascii 128))
  (on-medication bool)
  (data-hash (buff 32)))
  (let
    (
      (patient-data (unwrap! (map-get? patients { patient: tx-sender }) err-not-found))
    )
    (asserts! (> age u0) err-invalid-input)
    
    (map-set patients
      { patient: tx-sender }
      (merge patient-data {
        age: age,
        medical-condition: medical-condition,
        on-medication: on-medication,
        data-hash: data-hash
      })
    )
    
    (ok true)
  )
)

;; Apply to a trial
(define-public (apply-to-trial (trial-id uint))
  (let
    (
      (trial-data (unwrap! (map-get? trials { trial-id: trial-id }) err-not-found))
      (patient-data (unwrap! (map-get? patients { patient: tx-sender }) err-not-found))
      (metrics (unwrap! (map-get? trial-metrics { trial-id: trial-id }) err-not-found))
      (application-id (+ (var-get application-nonce) u1))
      (already-enrolled (is-patient-enrolled tx-sender trial-id))
    )
    (asserts! (not already-enrolled) err-already-enrolled)
    (asserts! (is-eq (get status trial-data) status-recruiting) err-invalid-status)
    (asserts! (< (get current-enrollment trial-data) (get target-enrollment trial-data)) err-trial-full)
    (asserts! (check-eligibility patient-data trial-data) err-not-eligible)
    
    (map-set applications
      { application-id: application-id }
      {
        trial-id: trial-id,
        patient: tx-sender,
        status: app-status-pending,
        submitted-at: block-height,
        reviewed-at: u0,
        reviewer: none,
        notes: ""
      }
    )
    
    (map-set trial-metrics
      { trial-id: trial-id }
      (merge metrics { total-applications: (+ (get total-applications metrics) u1) })
    )
    
    (var-set application-nonce application-id)
    (ok application-id)
  )
)

;; Review application (coordinator only)
(define-public (review-application (application-id uint) (approve bool) (notes (string-ascii 256)))
  (let
    (
      (app-data (unwrap! (map-get? applications { application-id: application-id }) err-not-found))
      (trial-data (unwrap! (map-get? trials { trial-id: (get trial-id app-data) }) err-not-found))
      (metrics (unwrap! (map-get? trial-metrics { trial-id: (get trial-id app-data) }) err-not-found))
      (new-status (if approve app-status-approved app-status-rejected))
    )
    (asserts! (is-eq tx-sender (get coordinator trial-data)) err-unauthorized)
    (asserts! (is-eq (get status app-data) app-status-pending) err-invalid-status)
    
    (map-set applications
      { application-id: application-id }
      (merge app-data {
        status: new-status,
        reviewed-at: block-height,
        reviewer: (some tx-sender),
        notes: notes
      })
    )
    
    (if approve
      (map-set trial-metrics
        { trial-id: (get trial-id app-data) }
        (merge metrics { approved-applications: (+ (get approved-applications metrics) u1) })
      )
      (map-set trial-metrics
        { trial-id: (get trial-id app-data) }
        (merge metrics { rejected-applications: (+ (get rejected-applications metrics) u1) })
      )
    )
    
    (ok true)
  )
)

;; Enroll patient after approval
(define-public (enroll-patient (application-id uint))
  (let
    (
      (app-data (unwrap! (map-get? applications { application-id: application-id }) err-not-found))
      (trial-data (unwrap! (map-get? trials { trial-id: (get trial-id app-data) }) err-not-found))
      (patient-data (unwrap! (map-get? patients { patient: (get patient app-data) }) err-not-found))
      (coordinator-data (unwrap! (map-get? coordinators { coordinator: (get coordinator trial-data) }) err-not-found))
      (enrollment-id (+ (default-to u0 (get value (map-get? enrollment-nonce { key: "global" }))) u1))
    )
    (asserts! (is-eq tx-sender (get coordinator trial-data)) err-unauthorized)
    (asserts! (is-eq (get status app-data) app-status-approved) err-invalid-status)
    (asserts! (< (get current-enrollment trial-data) (get target-enrollment trial-data)) err-trial-full)
    
    (map-set enrollments
      { enrollment-id: enrollment-id }
      {
        trial-id: (get trial-id app-data),
        patient: (get patient app-data),
        enrolled-at: block-height,
        consent-recorded: true,
        coordinator: tx-sender
      }
    )
    
    (map-set enrollment-nonce { key: "global" } { value: enrollment-id })
    
    (map-set patient-trial-enrollment
      { patient: (get patient app-data), trial-id: (get trial-id app-data) }
      { enrolled: true }
    )
    
    (map-set applications
      { application-id: application-id }
      (merge app-data { status: app-status-enrolled })
    )
    
    (map-set trials
      { trial-id: (get trial-id app-data) }
      (merge trial-data { current-enrollment: (+ (get current-enrollment trial-data) u1) })
    )
    
    (map-set patients
      { patient: (get patient app-data) }
      (merge patient-data { active-trials: (+ (get active-trials patient-data) u1) })
    )
    
    (map-set coordinators
      { coordinator: (get coordinator trial-data) }
      (merge coordinator-data { total-enrolled: (+ (get total-enrolled coordinator-data) u1) })
    )
    
    (ok enrollment-id)
  )
)

;; Create patient-trial match
(define-public (create-match (patient principal) (trial-id uint) (eligibility-score uint))
  (let
    (
      (trial-data (unwrap! (map-get? trials { trial-id: trial-id }) err-not-found))
      (patient-data (unwrap! (map-get? patients { patient: patient }) err-not-found))
      (match-id (+ (var-get match-nonce) u1))
    )
    (asserts! (or (is-eq tx-sender (get coordinator trial-data)) (is-admin-or-owner)) err-unauthorized)
    
    (map-set matches
      { match-id: match-id }
      {
        patient: patient,
        trial-id: trial-id,
        eligibility-score: eligibility-score,
        matched-at: block-height,
        notified: false
      }
    )
    
    (var-set match-nonce match-id)
    (ok match-id)
  )
)

;; Update trial status
(define-public (update-trial-status (trial-id uint) (new-status uint))
  (let
    (
      (trial-data (unwrap! (map-get? trials { trial-id: trial-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get coordinator trial-data)) err-unauthorized)
    (asserts! (<= new-status status-suspended) err-invalid-input)
    
    (map-set trials
      { trial-id: trial-id }
      (merge trial-data { status: new-status })
    )
    
    (ok true)
  )
)

;; Add administrator
(define-public (add-administrator (new-admin principal))
  (begin
    (asserts! (is-owner) err-owner-only)
    (map-set administrators { admin: new-admin } { is-active: true })
    (ok true)
  )
)

;; Remove administrator
(define-public (remove-administrator (admin principal))
  (begin
    (asserts! (is-owner) err-owner-only)
    (asserts! (not (is-eq admin contract-owner)) err-unauthorized)
    (map-set administrators { admin: admin } { is-active: false })
    (ok true)
  )
)


;; title: trial-recruiter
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

