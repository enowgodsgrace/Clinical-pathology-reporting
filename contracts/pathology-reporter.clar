;; title: pathology-reporter
;; version: 1.0.0
;; summary: Medical diagnostics pathology reporting smart contract
;; description: Generate pathology reports, notify ordering physicians, track result delivery,
;;              maintain specimen records, and ensure diagnostic accuracy

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-status (err u104))
(define-constant err-not-authorized-signer (err u105))
(define-constant err-already-signed (err u106))
(define-constant err-invalid-data (err u107))
(define-constant err-cannot-amend (err u108))

;; Status constants
(define-constant status-pending u1)
(define-constant status-in-progress u2)
(define-constant status-completed u3)
(define-constant status-signed u4)
(define-constant status-delivered u5)
(define-constant status-acknowledged u6)
(define-constant status-amended u7)

;; Priority levels
(define-constant priority-routine u1)
(define-constant priority-urgent u2)
(define-constant priority-critical u3)

;; Data Variables
(define-data-var total-reports uint u0)
(define-data-var total-specimens uint u0)
(define-data-var total-notifications uint u0)
(define-data-var total-pathologists uint u0)
(define-data-var total-physicians uint u0)

;; Data Maps

;; Pathologist registry
(define-map pathologists
  principal
  {
    name: (string-ascii 100),
    license-number: (string-ascii 50),
    specialization: (string-ascii 100),
    is-active: bool,
    registered-at: uint,
    reports-signed: uint
  }
)

;; Physician registry
(define-map physicians
  principal
  {
    name: (string-ascii 100),
    license-number: (string-ascii 50),
    specialty: (string-ascii 100),
    contact-method: (string-ascii 100),
    is-active: bool,
    registered-at: uint
  }
)

;; Specimen records
(define-map specimens
  uint
  {
    accession-number: (string-ascii 50),
    patient-id-hash: (buff 32),
    specimen-type: (string-ascii 100),
    collection-date: uint,
    received-date: uint,
    ordering-physician: principal,
    status: uint,
    priority: uint
  }
)

;; Pathology reports
(define-map pathology-reports
  uint
  {
    specimen-id: uint,
    report-date: uint,
    pathologist: principal,
    gross-description: (string-ascii 500),
    microscopic-findings: (string-ascii 500),
    diagnosis: (string-ascii 300),
    icd-code: (string-ascii 20),
    status: uint,
    is-critical: bool,
    signed-at: (optional uint),
    amendment-count: uint
  }
)

;; Physician notifications
(define-map notifications
  uint
  {
    report-id: uint,
    physician: principal,
    notification-date: uint,
    delivery-status: uint,
    acknowledged-at: (optional uint),
    is-critical: bool,
    notes: (string-ascii 200)
  }
)

;; Report amendments and addenda
(define-map report-amendments
  { report-id: uint, amendment-id: uint }
  {
    amended-by: principal,
    amendment-date: uint,
    amendment-type: (string-ascii 50),
    amendment-text: (string-ascii 500),
    reason: (string-ascii 200)
  }
)

;; Quality metrics tracking
(define-map quality-metrics
  uint
  {
    report-id: uint,
    turnaround-time: uint,
    peer-reviewed: bool,
    peer-reviewer: (optional principal),
    review-date: (optional uint),
    quality-score: (optional uint)
  }
)

;; Track counts
(define-map pathologist-report-count principal uint)
(define-map report-amendment-count uint uint)

;; Public Functions

;; Register a pathologist
(define-public (register-pathologist
  (name (string-ascii 100))
  (license-number (string-ascii 50))
  (specialization (string-ascii 100)))
  (let
    (
      (pathologist tx-sender)
    )
    (asserts! (is-none (map-get? pathologists pathologist)) err-already-exists)
    (asserts! (> (len name) u0) err-invalid-data)
    (asserts! (> (len license-number) u0) err-invalid-data)
    
    (map-set pathologists pathologist {
      name: name,
      license-number: license-number,
      specialization: specialization,
      is-active: true,
      registered-at: stacks-block-height,
      reports-signed: u0
    })
    
    (var-set total-pathologists (+ (var-get total-pathologists) u1))
    (ok true)
  )
)

;; Register a physician
(define-public (register-physician
  (name (string-ascii 100))
  (license-number (string-ascii 50))
  (specialty (string-ascii 100))
  (contact-method (string-ascii 100)))
  (let
    (
      (physician tx-sender)
    )
    (asserts! (is-none (map-get? physicians physician)) err-already-exists)
    (asserts! (> (len name) u0) err-invalid-data)
    
    (map-set physicians physician {
      name: name,
      license-number: license-number,
      specialty: specialty,
      contact-method: contact-method,
      is-active: true,
      registered-at: stacks-block-height
    })
    
    (var-set total-physicians (+ (var-get total-physicians) u1))
    (ok true)
  )
)

;; Create specimen record
(define-public (create-specimen
  (accession-number (string-ascii 50))
  (patient-id-hash (buff 32))
  (specimen-type (string-ascii 100))
  (collection-date uint)
  (ordering-physician principal)
  (priority uint))
  (let
    (
      (specimen-id (+ (var-get total-specimens) u1))
    )
    (asserts! (is-some (map-get? physicians ordering-physician)) err-not-found)
    (asserts! (> (len accession-number) u0) err-invalid-data)
    (asserts! (or (is-eq priority priority-routine) (or (is-eq priority priority-urgent) (is-eq priority priority-critical))) err-invalid-data)
    
    (map-set specimens specimen-id {
      accession-number: accession-number,
      patient-id-hash: patient-id-hash,
      specimen-type: specimen-type,
      collection-date: collection-date,
      received-date: stacks-block-height,
      ordering-physician: ordering-physician,
      status: status-pending,
      priority: priority
    })
    
    (var-set total-specimens specimen-id)
    (ok specimen-id)
  )
)

;; Create pathology report
(define-public (create-report
  (specimen-id uint)
  (gross-description (string-ascii 500))
  (microscopic-findings (string-ascii 500))
  (diagnosis (string-ascii 300))
  (icd-code (string-ascii 20))
  (is-critical bool))
  (let
    (
      (report-id (+ (var-get total-reports) u1))
      (pathologist tx-sender)
      (specimen (unwrap! (map-get? specimens specimen-id) err-not-found))
    )
    (asserts! (is-some (map-get? pathologists pathologist)) err-not-authorized-signer)
    (asserts! (get is-active (unwrap! (map-get? pathologists pathologist) err-not-authorized-signer)) err-not-authorized-signer)
    (asserts! (> (len diagnosis) u0) err-invalid-data)
    
    (map-set pathology-reports report-id {
      specimen-id: specimen-id,
      report-date: stacks-block-height,
      pathologist: pathologist,
      gross-description: gross-description,
      microscopic-findings: microscopic-findings,
      diagnosis: diagnosis,
      icd-code: icd-code,
      status: status-in-progress,
      is-critical: is-critical,
      signed-at: none,
      amendment-count: u0
    })
    
    ;; Update specimen status
    (map-set specimens specimen-id (merge specimen { status: status-in-progress }))
    
    (var-set total-reports report-id)
    (ok report-id)
  )
)

;; Sign pathology report
(define-public (sign-report (report-id uint))
  (let
    (
      (report (unwrap! (map-get? pathology-reports report-id) err-not-found))
      (pathologist tx-sender)
      (pathologist-data (unwrap! (map-get? pathologists pathologist) err-not-authorized-signer))
    )
    (asserts! (is-eq (get pathologist report) pathologist) err-unauthorized)
    (asserts! (is-eq (get status report) status-in-progress) err-invalid-status)
    (asserts! (is-none (get signed-at report)) err-already-signed)
    
    ;; Update report status
    (map-set pathology-reports report-id
      (merge report {
        status: status-signed,
        signed-at: (some stacks-block-height)
      })
    )
    
    ;; Update pathologist report count
    (map-set pathologists pathologist
      (merge pathologist-data {
        reports-signed: (+ (get reports-signed pathologist-data) u1)
      })
    )
    
    ;; Update specimen status
    (let
      (
        (specimen (unwrap! (map-get? specimens (get specimen-id report)) err-not-found))
      )
      (map-set specimens (get specimen-id report)
        (merge specimen { status: status-completed })
      )
    )
    
    (ok true)
  )
)

;; Notify ordering physician
(define-public (notify-physician
  (report-id uint)
  (notes (string-ascii 200)))
  (let
    (
      (report (unwrap! (map-get? pathology-reports report-id) err-not-found))
      (specimen (unwrap! (map-get? specimens (get specimen-id report)) err-not-found))
      (notification-id (+ (var-get total-notifications) u1))
    )
    (asserts! (is-eq (get status report) status-signed) err-invalid-status)
    (asserts! (is-some (map-get? physicians (get ordering-physician specimen))) err-not-found)
    
    (map-set notifications notification-id {
      report-id: report-id,
      physician: (get ordering-physician specimen),
      notification-date: stacks-block-height,
      delivery-status: status-delivered,
      acknowledged-at: none,
      is-critical: (get is-critical report),
      notes: notes
    })
    
    ;; Update report status
    (map-set pathology-reports report-id
      (merge report { status: status-delivered })
    )
    
    (var-set total-notifications notification-id)
    (ok notification-id)
  )
)

;; Physician acknowledges receipt
(define-public (acknowledge-report (notification-id uint))
  (let
    (
      (notification (unwrap! (map-get? notifications notification-id) err-not-found))
      (physician tx-sender)
    )
    (asserts! (is-eq (get physician notification) physician) err-unauthorized)
    (asserts! (is-none (get acknowledged-at notification)) err-already-exists)
    
    (map-set notifications notification-id
      (merge notification {
        acknowledged-at: (some stacks-block-height),
        delivery-status: status-acknowledged
      })
    )
    
    ;; Update report status
    (let
      (
        (report (unwrap! (map-get? pathology-reports (get report-id notification)) err-not-found))
      )
      (map-set pathology-reports (get report-id notification)
        (merge report { status: status-acknowledged })
      )
    )
    
    (ok true)
  )
)

;; Add amendment to report
(define-public (add-amendment
  (report-id uint)
  (amendment-type (string-ascii 50))
  (amendment-text (string-ascii 500))
  (reason (string-ascii 200)))
  (let
    (
      (report (unwrap! (map-get? pathology-reports report-id) err-not-found))
      (pathologist tx-sender)
      (amendment-count (default-to u0 (map-get? report-amendment-count report-id)))
      (new-amendment-id (+ amendment-count u1))
    )
    (asserts! (is-eq (get pathologist report) pathologist) err-unauthorized)
    (asserts! (>= (get status report) status-signed) err-cannot-amend)
    (asserts! (> (len amendment-text) u0) err-invalid-data)
    
    (map-set report-amendments { report-id: report-id, amendment-id: new-amendment-id } {
      amended-by: pathologist,
      amendment-date: stacks-block-height,
      amendment-type: amendment-type,
      amendment-text: amendment-text,
      reason: reason
    })
    
    ;; Update report amendment count
    (map-set pathology-reports report-id
      (merge report {
        amendment-count: (+ (get amendment-count report) u1),
        status: status-amended
      })
    )
    
    (map-set report-amendment-count report-id new-amendment-id)
    (ok new-amendment-id)
  )
)

;; Mark report as critical
(define-public (mark-as-critical (report-id uint))
  (let
    (
      (report (unwrap! (map-get? pathology-reports report-id) err-not-found))
      (pathologist tx-sender)
    )
    (asserts! (is-eq (get pathologist report) pathologist) err-unauthorized)
    
    (map-set pathology-reports report-id
      (merge report { is-critical: true })
    )
    (ok true)
  )
)

;; Update pathologist status (admin)
(define-public (update-pathologist-status (pathologist principal) (is-active bool))
  (let
    (
      (pathologist-data (unwrap! (map-get? pathologists pathologist) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set pathologists pathologist
      (merge pathologist-data { is-active: is-active })
    )
    (ok true)
  )
)

;; Read-Only Functions

;; Get pathologist information
(define-read-only (get-pathologist (pathologist principal))
  (ok (map-get? pathologists pathologist))
)

;; Get physician information
(define-read-only (get-physician (physician principal))
  (ok (map-get? physicians physician))
)

;; Get specimen information
(define-read-only (get-specimen (specimen-id uint))
  (ok (map-get? specimens specimen-id))
)

;; Get pathology report
(define-read-only (get-report (report-id uint))
  (ok (map-get? pathology-reports report-id))
)

;; Get notification details
(define-read-only (get-notification (notification-id uint))
  (ok (map-get? notifications notification-id))
)

;; Get report amendment
(define-read-only (get-amendment (report-id uint) (amendment-id uint))
  (ok (map-get? report-amendments { report-id: report-id, amendment-id: amendment-id }))
)

;; Check report status
(define-read-only (check-report-status (report-id uint))
  (let
    (
      (report (unwrap! (map-get? pathology-reports report-id) err-not-found))
    )
    (ok {
      status: (get status report),
      is-signed: (is-some (get signed-at report)),
      is-critical: (get is-critical report),
      amendment-count: (get amendment-count report)
    })
  )
)

;; Verify physician notification
(define-read-only (verify-notification-delivery (notification-id uint))
  (let
    (
      (notification (unwrap! (map-get? notifications notification-id) err-not-found))
    )
    (ok {
      is-delivered: (is-eq (get delivery-status notification) status-delivered),
      is-acknowledged: (is-some (get acknowledged-at notification)),
      is-critical: (get is-critical notification)
    })
  )
)

;; Get pathologist statistics
(define-read-only (get-pathologist-stats (pathologist principal))
  (let
    (
      (pathologist-data (unwrap! (map-get? pathologists pathologist) err-not-found))
    )
    (ok {
      reports-signed: (get reports-signed pathologist-data),
      is-active: (get is-active pathologist-data),
      specialization: (get specialization pathologist-data)
    })
  )
)

;; Get system statistics
(define-read-only (get-system-statistics)
  (ok {
    total-reports: (var-get total-reports),
    total-specimens: (var-get total-specimens),
    total-notifications: (var-get total-notifications),
    total-pathologists: (var-get total-pathologists),
    total-physicians: (var-get total-physicians)
  })
)

;; Check if report is critical
(define-read-only (is-critical-report (report-id uint))
  (let
    (
      (report (unwrap! (map-get? pathology-reports report-id) err-not-found))
    )
    (ok (get is-critical report))
  )
)

;; Check if report has amendments
(define-read-only (has-amendments (report-id uint))
  (let
    (
      (report (unwrap! (map-get? pathology-reports report-id) err-not-found))
    )
    (ok (> (get amendment-count report) u0))
  )
)

;; Get specimen turnaround time
(define-read-only (get-turnaround-time (specimen-id uint))
  (let
    (
      (specimen (unwrap! (map-get? specimens specimen-id) err-not-found))
    )
    (ok (- stacks-block-height (get received-date specimen)))
  )
)

